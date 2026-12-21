--!strict
-- HUD: 판 상태·목표·타이머, 소음 게이지, 로비 투표, 상점, 잡혔을 때 화면, 알림
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Maps = require(ReplicatedStorage.Shared.Config.Maps)
local Monetization = require(ReplicatedStorage.Shared.Config.Monetization)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local HudController = {}

local player = Players.LocalPlayer
local INK = Color3.fromRGB(232, 228, 218)
local MUTED = Color3.fromRGB(160, 154, 144)
local PANEL = Color3.fromRGB(16, 14, 14)
local ACCENT = Color3.fromRGB(226, 131, 111)

local gui: ScreenGui
local statusLabel: TextLabel
local objectiveLabel: TextLabel
local noiseFill: Frame
local noiseLabel: TextLabel
local votePanel: Frame
local voteButtons: { [string]: TextButton } = {}
local caughtPanel: Frame
local toastList: Frame
local shopPanel: Frame
local shopStats: TextLabel
local lightButtons: { [string]: TextButton } = {}
local roundState: { [string]: any } = {}
local playerState: { [string]: any } = {}

local function label(parent: Instance, text: string, size: number, color: Color3?): TextLabel
	local item = Instance.new("TextLabel")
	item.BackgroundTransparency = 1
	item.Font = Enum.Font.GothamMedium
	item.TextSize = size
	item.TextColor3 = color or INK
	item.Text = text
	item.TextWrapped = true
	item.Parent = parent
	return item
end

local function button(parent: Instance, text: string, size: UDim2): TextButton
	local item = Instance.new("TextButton")
	item.Size = size
	item.BackgroundColor3 = Color3.fromRGB(34, 28, 27)
	item.AutoButtonColor = true
	item.Font = Enum.Font.GothamBold
	item.TextSize = 15
	item.TextColor3 = INK
	item.TextWrapped = true
	item.Text = text
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = item
	item.Parent = parent
	return item
end

local function panel(parent: Instance, size: UDim2, position: UDim2, anchor: Vector2): Frame
	local frame = Instance.new("Frame")
	frame.Size = size
	frame.Position = position
	frame.AnchorPoint = anchor
	frame.BackgroundColor3 = PANEL
	frame.BackgroundTransparency = 0.15
	frame.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(60, 44, 42)
	stroke.Parent = frame
	frame.Parent = parent
	return frame
end

local function list(parent: Instance, padding: number)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, padding)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = parent
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 12)
	pad.PaddingBottom = UDim.new(0, 12)
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.Parent = parent
end

local function clock(seconds: number): string
	return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

function HudController.toast(text: string, color: Color3?)
	local item = label(toastList, text, 16, color)
	item.Size = UDim2.new(1, 0, 0, 24)
	item.TextStrokeTransparency = 0.5
	task.delay(4, function()
		TweenService:Create(item, TweenInfo.new(0.6), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		task.wait(0.7)
		item:Destroy()
	end)
end

local function refreshVote()
	local vote = roundState.vote or {}
	for key, item in voteButtons do
		local field, value = string.match(key, "^(%w+):(%w+)$")
		local chosen = field and vote[field] == value
		item.BackgroundColor3 = if chosen then Color3.fromRGB(110, 38, 30) else Color3.fromRGB(34, 28, 27)
	end
end

local function refreshRound()
	local state = roundState
	local phase = state.phase or "Waiting"
	local role = state.role or "Lobby"
	local timeLeft = state.timeLeft or 0
	votePanel.Visible = phase == "Intermission" and role == "Lobby"
	caughtPanel.Visible = role == "Out"
	if phase == "Intermission" then
		statusLabel.Text = `Vote for the next night · {timeLeft}s`
		objectiveLabel.Text = "C crouch · Shift run · F light · Q throw bottle"
	elseif phase == "Playing" then
		statusLabel.Text = `{state.mapName or ""} · {state.difficulty or ""} · {clock(timeLeft)}`
		if state.mode == "Tag" then
			if role == "Monster" then
				objectiveLabel.Text = `You are the Hollowmaw. {state.alive or 0} left. Hunt by sound.`
			elseif role == "Survivor" then
				objectiveLabel.Text = `Stay silent. Survive {clock(timeLeft)}. It cannot see you.`
			else
				objectiveLabel.Text = "You were taken. Watching from the lobby."
			end
		else
			if state.gateOpen then
				objectiveLabel.Text = "The gate is OPEN. Get out."
			else
				objectiveLabel.Text =
					`Fuses {state.fusesInserted or 0}/{state.fusesRequired or 0} · carrying {state.carried or 0}`
			end
		end
	elseif phase == "Results" then
		statusLabel.Text = "Dawn..."
		objectiveLabel.Text = ""
	else
		statusLabel.Text = "Waiting for players"
		objectiveLabel.Text = ""
	end
	refreshVote()
end

local function refreshShop()
	shopStats.Text =
		`Coins {playerState.coins or 0} · Escapes {playerState.escapes or 0} · Bottles {playerState.bottles or 0} · Second Breath {playerState.revives or 0}`
	local owned = playerState.ownedPasses or {}
	for _, option in Monetization.LightColors do
		local item = lightButtons[option.key]
		if item then
			local unlocked = option.pass == nil or owned[option.pass] == true
			local selected = playerState.lightColor == option.key
			item.Text = if unlocked then option.key else `{option.key} ({option.pass})`
			item.BackgroundColor3 = if selected then Color3.fromRGB(110, 38, 30) else Color3.fromRGB(34, 28, 27)
			item.TextColor3 = if unlocked then option.color else MUTED
		end
	end
end

local function buildVotePanel()
	votePanel = panel(gui, UDim2.fromOffset(560, 300), UDim2.new(0.5, 0, 0.5, 0), Vector2.new(0.5, 0.5))
	votePanel.Visible = false
	list(votePanel, 8)
	local title = label(votePanel, "Choose the night", 22)
	title.Size = UDim2.new(1, 0, 0, 28)
	title.Font = Enum.Font.GothamBold

	local mapRow = Instance.new("Frame")
	mapRow.BackgroundTransparency = 1
	mapRow.Size = UDim2.new(1, 0, 0, 120)
	mapRow.LayoutOrder = 1
	mapRow.Parent = votePanel
	local mapLayout = Instance.new("UIGridLayout")
	mapLayout.CellSize = UDim2.new(0.5, -6, 1, 0)
	mapLayout.CellPadding = UDim2.fromOffset(12, 0)
	mapLayout.Parent = mapRow
	local maps: { Maps.MapConfig } = {}
	for _, config in Maps.List do
		table.insert(maps, config)
	end
	table.sort(maps, function(a: Maps.MapConfig, b: Maps.MapConfig)
		return a.order < b.order
	end)
	for _, config in maps do
		local item = button(mapRow, `{config.name}\n{config.difficulty}\n{config.description}`, UDim2.new())
		item.TextSize = 13
		item.Font = Enum.Font.GothamMedium
		item.Activated:Connect(function()
			Remotes.event("Vote"):FireServer("map", config.key)
		end)
		voteButtons[`map:{config.key}`] = item
	end

	local modeRow = Instance.new("Frame")
	modeRow.BackgroundTransparency = 1
	modeRow.Size = UDim2.new(1, 0, 0, 100)
	modeRow.LayoutOrder = 2
	modeRow.Parent = votePanel
	local modeLayout = Instance.new("UIGridLayout")
	modeLayout.CellSize = UDim2.new(0.5, -6, 1, 0)
	modeLayout.CellPadding = UDim2.fromOffset(12, 0)
	modeLayout.Parent = modeRow
	for _, key in { "Escape", "Tag" } do
		local mode = Maps.MODES[key]
		local extra = if key == "Tag" then `\n({Game.TAG_MIN_PLAYERS}+ players)` else ""
		local item = button(modeRow, `{mode.name}\n{mode.description}{extra}`, UDim2.new())
		item.TextSize = 13
		item.Font = Enum.Font.GothamMedium
		item.Activated:Connect(function()
			Remotes.event("Vote"):FireServer("mode", key)
		end)
		voteButtons[`mode:{key}`] = item
	end
end

local function promptPass(key: string)
	local pass = Monetization.GamePasses[key]
	if pass and pass.id ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, pass.id)
	else
		HudController.toast("Not on sale yet.", MUTED)
	end
end

local function promptProduct(key: string)
	local product = Monetization.DevProducts[key]
	if product and product.id ~= 0 then
		MarketplaceService:PromptProductPurchase(player, product.id)
	else
		HudController.toast("Not on sale yet.", MUTED)
	end
end

local function buildShop()
	local open = button(gui, "Shop", UDim2.fromOffset(90, 36))
	open.AnchorPoint = Vector2.new(1, 0)
	open.Position = UDim2.new(1, -16, 0, 60)

	shopPanel = panel(gui, UDim2.fromOffset(460, 470), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	shopPanel.Visible = false
	shopPanel.ZIndex = 3
	list(shopPanel, 6)
	open.Activated:Connect(function()
		shopPanel.Visible = not shopPanel.Visible
	end)

	local title = label(shopPanel, "Shop", 22)
	title.Size = UDim2.new(1, 0, 0, 28)
	title.Font = Enum.Font.GothamBold
	shopStats = label(shopPanel, "", 13, MUTED)
	shopStats.Size = UDim2.new(1, 0, 0, 34)
	shopStats.LayoutOrder = 1

	local order = 2
	local passes: { { key: string, pass: Monetization.GamePass } } = {}
	for key, pass in Monetization.GamePasses do
		table.insert(passes, { key = key, pass = pass })
	end
	table.sort(
		passes,
		function(a: { key: string, pass: Monetization.GamePass }, b: { key: string, pass: Monetization.GamePass })
			return a.pass.order < b.pass.order
		end
	)
	for _, entry in passes do
		local item = button(
			shopPanel,
			`{entry.pass.name} · {entry.pass.price} R$\n{entry.pass.description}`,
			UDim2.new(1, 0, 0, 44)
		)
		item.TextSize = 13
		item.LayoutOrder = order
		order += 1
		item.Activated:Connect(function()
			promptPass(entry.key)
		end)
	end
	for key, product in Monetization.DevProducts do
		local item =
			button(shopPanel, `{product.name} · {product.price} R$\n{product.description}`, UDim2.new(1, 0, 0, 44))
		item.TextSize = 13
		item.LayoutOrder = order + product.order
		item.Activated:Connect(function()
			promptProduct(key)
		end)
	end
	order += 10

	local lightsTitle = label(shopPanel, "Flashlight color", 15, MUTED)
	lightsTitle.Size = UDim2.new(1, 0, 0, 20)
	lightsTitle.LayoutOrder = order
	local grid = Instance.new("Frame")
	grid.BackgroundTransparency = 1
	grid.Size = UDim2.new(1, 0, 0, 104)
	grid.LayoutOrder = order + 1
	grid.Parent = shopPanel
	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.2, -6, 0, 30)
	gridLayout.CellPadding = UDim2.fromOffset(6, 6)
	gridLayout.Parent = grid
	for _, option in Monetization.LightColors do
		local item = button(grid, option.key, UDim2.new())
		item.TextSize = 11
		item.Activated:Connect(function()
			Remotes.event("SetLightColor"):FireServer(option.key)
		end)
		lightButtons[option.key] = item
	end
end

local function buildCaught()
	caughtPanel = panel(gui, UDim2.fromOffset(380, 150), UDim2.new(0.5, 0, 0.62, 0), Vector2.new(0.5, 0.5))
	caughtPanel.Visible = false
	list(caughtPanel, 8)
	local title = label(caughtPanel, "You were taken.", 22, ACCENT)
	title.Size = UDim2.new(1, 0, 0, 28)
	title.Font = Enum.Font.GothamBold
	local revive = button(caughtPanel, "Second Breath · wake up at the start", UDim2.new(1, 0, 0, 44))
	revive.LayoutOrder = 1
	revive.Activated:Connect(function()
		promptProduct("Revive")
	end)
	local note = label(caughtPanel, "Escape mode only. Owned Second Breaths are used automatically.", 12, MUTED)
	note.Size = UDim2.new(1, 0, 0, 30)
	note.LayoutOrder = 2
end

function HudController.init()
	gui = Instance.new("ScreenGui")
	gui.Name = "Hud"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.Parent = player:WaitForChild("PlayerGui")

	statusLabel = label(gui, "", 18)
	statusLabel.AnchorPoint = Vector2.new(0.5, 0)
	statusLabel.Position = UDim2.new(0.5, 0, 0, 8)
	statusLabel.Size = UDim2.fromOffset(600, 24)
	statusLabel.Font = Enum.Font.GothamBold
	statusLabel.TextStrokeTransparency = 0.6
	objectiveLabel = label(gui, "", 15, MUTED)
	objectiveLabel.AnchorPoint = Vector2.new(0.5, 0)
	objectiveLabel.Position = UDim2.new(0.5, 0, 0, 34)
	objectiveLabel.Size = UDim2.fromOffset(600, 22)
	objectiveLabel.TextStrokeTransparency = 0.6

	-- 소음 게이지
	local noisePanel = panel(gui, UDim2.fromOffset(230, 52), UDim2.new(0, 16, 1, -16), Vector2.new(0, 1))
	noiseLabel = label(noisePanel, "SILENT", 13, MUTED)
	noiseLabel.Position = UDim2.fromOffset(12, 6)
	noiseLabel.Size = UDim2.new(1, -24, 0, 16)
	noiseLabel.TextXAlignment = Enum.TextXAlignment.Left
	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(12, 28)
	track.Size = UDim2.new(1, -24, 0, 10)
	track.BackgroundColor3 = Color3.fromRGB(40, 34, 32)
	track.BorderSizePixel = 0
	track.Parent = noisePanel
	noiseFill = Instance.new("Frame")
	noiseFill.Size = UDim2.fromScale(0, 1)
	noiseFill.BackgroundColor3 = ACCENT
	noiseFill.BorderSizePixel = 0
	noiseFill.Parent = track

	toastList = Instance.new("Frame")
	toastList.BackgroundTransparency = 1
	toastList.AnchorPoint = Vector2.new(0.5, 0)
	toastList.Position = UDim2.new(0.5, 0, 0, 70)
	toastList.Size = UDim2.fromOffset(600, 200)
	toastList.Parent = gui
	local toastLayout = Instance.new("UIListLayout")
	toastLayout.Parent = toastList

	buildVotePanel()
	buildShop()
	buildCaught()

	Remotes.event("Round").OnClientEvent:Connect(function(state)
		roundState = state
		refreshRound()
	end)
	Remotes.event("State").OnClientEvent:Connect(function(state)
		playerState = state
		refreshShop()
	end)
	Remotes.event("Noise").OnClientEvent:Connect(function(loudness: number, bottles: number)
		local ratio = math.clamp(loudness / Game.Noise.sprint, 0, 1)
		noiseFill.Size = UDim2.fromScale(ratio, 1)
		local word = if loudness <= 0
			then "SILENT"
			elseif loudness <= Game.Noise.crouch * 1.6 then "QUIET"
			elseif loudness <= Game.Noise.walk * 1.6 then "AUDIBLE"
			else "LOUD"
		noiseLabel.Text = `{word} · bottles {bottles}`
		noiseLabel.TextColor3 = if word == "LOUD" then ACCENT else MUTED
	end)
	player:GetAttributeChangedSignal("Role"):Connect(function()
		roundState.role = player:GetAttribute("Role")
		refreshRound()
	end)
	Remotes.event("RequestRound"):FireServer()
	Remotes.event("RequestState"):FireServer()
end

return HudController
