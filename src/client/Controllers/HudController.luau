--!strict
-- HUD: 판 상태·목표·타이머, 소음 게이지, 상점, 언어 전환, 잡혔을 때 화면, 알림
-- 모드·맵 투표 화면은 LobbyController
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Monetization = require(ReplicatedStorage.Shared.Config.Monetization)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Ui = require(script.Parent.Parent.Ui)
local LocaleController = require(script.Parent.LocaleController)

local HudController = {}

local t = LocaleController.t
local label, button, panel = Ui.label, Ui.button, Ui.panel
local MUTED, ACCENT = Ui.MUTED, Ui.ACCENT

local player = Players.LocalPlayer

local gui: ScreenGui
local statusLabel: TextLabel
local objectiveLabel: TextLabel
local noiseFill: Frame
local noiseLabel: TextLabel
local caughtPanel: Frame
local toastList: Frame
local shopPanel: Frame
local shopStats: TextLabel
local lightButtons: { [string]: TextButton } = {}
local roundState: { [string]: any } = {}
local playerState: { [string]: any } = {}
local noiseState = { loudness = 0, bottles = 0 }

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

local function objectiveText(state: { [string]: any }, role: string, timeLeft: number): string
	if role == "Lobby" then
		return t("hud.joinNext")
	elseif state.mode == "Tag" then
		if role == "Monster" then
			return t("hud.tagMonster", { count = state.alive or 0 })
		elseif role == "Survivor" then
			return t("hud.tagSurvivor", { time = clock(timeLeft) })
		end
		return t("hud.taken")
	elseif state.gateOpen then
		return t("hud.gateOpen")
	elseif state.objective then
		return t(state.objective)
	end
	return t(if state.map == "Farm" then "hud.parts" else "hud.fuses", {
		inserted = state.fusesInserted or 0,
		required = state.fusesRequired or 0,
		carried = state.carried or 0,
	})
end

local function refreshRound()
	local state = roundState
	local phase = state.phase or "Waiting"
	local role = state.role or "Lobby"
	local timeLeft = state.timeLeft or 0
	caughtPanel.Visible = role == "Out"
	if phase == "Intermission" then
		statusLabel.Text = "" -- 남은 시간은 모드 선택 화면이 보여준다
		objectiveLabel.Text = if UserInputService.KeyboardEnabled then t("hud.controls") else ""
	elseif phase == "Playing" then
		statusLabel.Text = t("hud.playing", {
			map = `@map.{state.map}.name`,
			difficulty = `@difficulty.{state.difficulty}`,
			time = clock(timeLeft),
		})
		objectiveLabel.Text = objectiveText(state, role, timeLeft)
	elseif phase == "Results" then
		statusLabel.Text = t("hud.results")
		objectiveLabel.Text = ""
	else
		statusLabel.Text = t("hud.waiting")
		objectiveLabel.Text = ""
	end
end

local function refreshNoise()
	local loudness = noiseState.loudness
	noiseFill.Size = UDim2.fromScale(math.clamp(loudness / Game.Noise.sprint, 0, 1), 1)
	local key = if loudness <= 0
		then "noise.silent"
		elseif loudness <= Game.Noise.crouch * 1.6 then "noise.quiet"
		elseif loudness <= Game.Noise.walk * 1.6 then "noise.audible"
		else "noise.loud"
	noiseLabel.Text = `{t(key)} · {t("noise.bottles", { count = noiseState.bottles })}`
	noiseLabel.TextColor3 = if key == "noise.loud" then ACCENT else MUTED
end

local function refreshShop()
	shopStats.Text = t("shop.stats", {
		coins = playerState.coins or 0,
		escapes = playerState.escapes or 0,
		bottles = playerState.bottles or 0,
		revives = playerState.revives or 0,
	})
	local owned = playerState.ownedPasses or {}
	for _, option in Monetization.LightColors do
		local item = lightButtons[option.key]
		if item then
			local unlocked = option.pass == nil or owned[option.pass] == true
			local selected = playerState.lightColor == option.key
			local name = t(`light.{option.key}`)
			item.Text = if unlocked then name else `{name}\n{t(`shop.{option.pass}.name`)}`
			item.BackgroundColor3 = if selected then Ui.CHOSEN else Ui.RAISED
			item.TextColor3 = if unlocked then option.color else MUTED
		end
	end
end

local function promptPass(key: string)
	local pass = Monetization.GamePasses[key]
	if pass and pass.id ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, pass.id)
	else
		HudController.toast(t("shop.notOnSale"), MUTED)
	end
end

local function promptProduct(key: string)
	local product = Monetization.DevProducts[key]
	if product and product.id ~= 0 then
		MarketplaceService:PromptProductPurchase(player, product.id)
	else
		HudController.toast(t("shop.notOnSale"), MUTED)
	end
end

-- 상점 한 줄: 왼쪽에 이름·설명, 오른쪽에 가격. 눌러서 구매 창을 연다
local function shopRow(parent: Instance, key: string, price: number, order: number, onActivated: () -> ())
	local row = button(parent, "", UDim2.new(1, 0, 0, 54))
	row.LayoutOrder = order
	local name = label(row, t(`shop.{key}.name`), 15)
	name.Font = Enum.Font.GothamBold
	name.Position = UDim2.fromOffset(12, 8)
	name.Size = UDim2.new(1, -110, 0, 18)
	name.TextXAlignment = Enum.TextXAlignment.Left
	local description = label(row, t(`shop.{key}.description`), 12, MUTED)
	description.Position = UDim2.fromOffset(12, 28)
	description.Size = UDim2.new(1, -110, 0, 16)
	description.TextXAlignment = Enum.TextXAlignment.Left
	local cost = label(row, `{price} R$`, 15, ACCENT)
	cost.Font = Enum.Font.GothamBold
	cost.AnchorPoint = Vector2.new(1, 0)
	cost.Position = UDim2.new(1, -12, 0, 0)
	cost.Size = UDim2.new(0, 80, 1, 0)
	cost.TextXAlignment = Enum.TextXAlignment.Right
	row.Activated:Connect(onActivated)
end

local function buildShop(wasOpen: boolean)
	local open = button(gui, t("shop.title"), UDim2.fromOffset(90, 36))
	open.AnchorPoint = Vector2.new(1, 0)
	open.Position = UDim2.new(1, -16, 0, 60)
	local languageButton = button(gui, LocaleController.otherName(), UDim2.fromOffset(90, 30))
	languageButton.TextSize = 13
	languageButton.AnchorPoint = Vector2.new(1, 0)
	languageButton.Position = UDim2.new(1, -16, 0, 102)
	languageButton.Activated:Connect(LocaleController.toggle)

	shopPanel = panel(gui, UDim2.new(1, -24, 1, -24), UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5))
	shopPanel.Visible = wasOpen
	shopPanel.BackgroundTransparency = 0.03
	shopPanel.ZIndex = 3
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(480, 560)
	limit.Parent = shopPanel
	open.Activated:Connect(function()
		shopPanel.Visible = not shopPanel.Visible
	end)

	local title = label(shopPanel, t("shop.title"), 22)
	title.Position = UDim2.fromOffset(16, 10)
	title.Size = UDim2.new(1, -120, 0, 30)
	title.Font = Enum.Font.GothamBold
	title.TextXAlignment = Enum.TextXAlignment.Left
	local close = button(shopPanel, t("vote.hide"), UDim2.fromOffset(72, 30))
	close.TextSize = 13
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -12, 0, 10)
	close.Activated:Connect(function()
		shopPanel.Visible = false
	end)

	-- 작은 휴대폰 화면에서는 넘치는 만큼 스크롤된다
	local content = Instance.new("ScrollingFrame")
	content.Position = UDim2.fromOffset(0, 46)
	content.Size = UDim2.new(1, 0, 1, -46)
	content.BackgroundTransparency = 1
	content.BorderSizePixel = 0
	content.ScrollBarThickness = 4
	content.CanvasSize = UDim2.new()
	content.AutomaticCanvasSize = Enum.AutomaticSize.Y
	content.Parent = shopPanel
	list(content, 6)

	shopStats = label(content, "", 13, MUTED)
	shopStats.Size = UDim2.new(1, 0, 0, 34)
	shopStats.LayoutOrder = 1
	shopStats.TextXAlignment = Enum.TextXAlignment.Left

	for key, pass in Monetization.GamePasses do
		shopRow(content, key, pass.price, 10 + pass.order, function()
			promptPass(key)
		end)
	end
	for key, product in Monetization.DevProducts do
		shopRow(content, key, product.price, 20 + product.order, function()
			promptProduct(key)
		end)
	end

	local lightsTitle = label(content, t("shop.lights"), 15, MUTED)
	lightsTitle.Size = UDim2.new(1, 0, 0, 24)
	lightsTitle.LayoutOrder = 30
	lightsTitle.TextXAlignment = Enum.TextXAlignment.Left
	local grid = Instance.new("Frame")
	grid.BackgroundTransparency = 1
	grid.Size = UDim2.new(1, 0, 0, 86)
	grid.LayoutOrder = 31
	grid.Parent = content
	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.2, -5, 0, 40)
	gridLayout.CellPadding = UDim2.fromOffset(6, 6)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = grid
	for index, option in Monetization.LightColors do
		local item = button(grid, "", UDim2.new())
		item.TextSize = 11
		item.LayoutOrder = index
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
	local title = label(caughtPanel, t("caught.title"), 22, ACCENT)
	title.Size = UDim2.new(1, 0, 0, 28)
	title.Font = Enum.Font.GothamBold
	local revive = button(caughtPanel, t("caught.revive"), UDim2.new(1, 0, 0, 44))
	revive.LayoutOrder = 1
	revive.Activated:Connect(function()
		promptProduct("Revive")
	end)
	local note = label(caughtPanel, t("caught.note"), 12, MUTED)
	note.Size = UDim2.new(1, 0, 0, 30)
	note.LayoutOrder = 2
end

-- 언어를 바꾸면 전부 지우고 다시 만든다
local function build()
	local shopWasOpen = if shopPanel then shopPanel.Visible else false
	gui:ClearAllChildren()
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
	-- 터치 화면은 왼쪽 아래가 이동 조작 자리라 가운데 아래에 둔다
	local touch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local noisePanel = panel(
		gui,
		UDim2.fromOffset(230, 52),
		if touch then UDim2.new(0.5, 0, 1, -8) else UDim2.new(0, 16, 1, -16),
		if touch then Vector2.new(0.5, 1) else Vector2.new(0, 1)
	)
	noiseLabel = label(noisePanel, "", 13, MUTED)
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

	buildShop(shopWasOpen)
	buildCaught()
	refreshRound()
	refreshNoise()
	refreshShop()
end

function HudController.init()
	gui = Instance.new("ScreenGui")
	gui.Name = "Hud"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.AutoLocalize = false -- 번역은 Locale 이 한다
	gui.Parent = player:WaitForChild("PlayerGui")
	build()
	LocaleController.onChanged(build)

	Remotes.event("Round").OnClientEvent:Connect(function(state)
		roundState = state
		refreshRound()
	end)
	Remotes.event("State").OnClientEvent:Connect(function(state)
		playerState = state
		refreshShop()
	end)
	Remotes.event("Noise").OnClientEvent:Connect(function(loudness: number, bottles: number)
		noiseState.loudness = loudness
		noiseState.bottles = bottles
		refreshNoise()
	end)
	player:GetAttributeChangedSignal("Role"):Connect(function()
		roundState.role = player:GetAttribute("Role")
		refreshRound()
	end)
	Remotes.event("RequestRound"):FireServer()
	Remotes.event("RequestState"):FireServer()
end

return HudController
