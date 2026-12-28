--!strict
-- 모드 선택 화면: 투표 시간에 로비에서 뜬다. 게임 모드와 장소를 한 화면에서 고르고
-- 둘 다 고르면 위쪽 작은 막대로 접힌다. 표 집계는 서버(RoundService)가 한다
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Maps = require(ReplicatedStorage.Shared.Config.Maps)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Ui = require(script.Parent.Parent.Ui)
local LocaleController = require(script.Parent.LocaleController)

local LobbyController = {}

local t = LocaleController.t
local player = Players.LocalPlayer

local MODE_KEYS = { "Escape", "Tag" }
local MODE_COLORS: { [string]: Color3 } = {
	Escape = Color3.fromRGB(142, 182, 198), -- 문밖 달빛
	Tag = Color3.fromRGB(214, 72, 52), -- 괴물이 보는 소리 색
}
local MAP_COLOR = Color3.fromRGB(196, 176, 146)
local DIFFICULTY_LEVEL: { [string]: number } = { Easy = 1, Normal = 2, Hard = 3 }
local CARD = Color3.fromRGB(20, 17, 17)
local CARD_CHOSEN = Color3.fromRGB(34, 26, 25)
local WAVE_BARS = 44
local MAX_FACES = 5
local FOLD_DELAY = 1.2 -- 둘 다 고른 뒤 접히기까지(초)

type Card = {
	field: string,
	value: string,
	button: TextButton,
	stroke: UIStroke,
	color: Color3,
	badge: TextLabel,
	count: TextLabel,
	faces: Frame,
	facesShown: string,
	wave: { Frame },
}

local gui: ScreenGui
local screen: Frame
local pill: Frame
local pillText: TextLabel
local pillButton: TextButton
local timerLabel: TextLabel
local hintLabel: TextLabel
local cards: { Card } = {}
local compact = false
local viewport = Vector2.zero

local roundState: { [string]: any } = {}
local picks: { [string]: string } = {}
local open = false
local foldedOnce = false -- 이번 투표에서 자동으로 한 번 접혔는지
local wasVoting = false

local function sortedMaps(): { Maps.MapConfig }
	local maps: { Maps.MapConfig } = {}
	for _, config in Maps.List do
		table.insert(maps, config)
	end
	table.sort(maps, function(a: Maps.MapConfig, b: Maps.MapConfig)
		return a.order < b.order
	end)
	return maps
end

local function playersNeeded(field: string, value: string): number
	if field == "mode" and value == "Tag" then
		return math.max(0, Game.TAG_MIN_PLAYERS - #Players:GetPlayers())
	end
	return 0
end

-- 모드별 소리 모양: 탈출은 낮고 고르게, 술래잡기는 크게 튀는 소리
local function waveHeight(mode: string, index: number, time: number): number
	local x = index / WAVE_BARS
	if mode == "Tag" then
		local burst = math.exp(-((x - 0.62) * 7) ^ 2) + 0.55 * math.exp(-((x - 0.28) * 11) ^ 2)
		return math.clamp(0.06 + burst * (0.55 + 0.45 * math.abs(math.sin(index * 2.3 + time * 7))), 0.05, 1)
	end
	return 0.07 + 0.1 * math.abs(math.sin(index * 0.9 + time * 1.6)) * math.sin(x * math.pi)
end

local function drawWave(card: Card, time: number)
	for index, bar in card.wave do
		bar.Size = UDim2.new(1 / WAVE_BARS, -3, waveHeight(card.value, index, time), 0)
	end
end

local function setOpen(value: boolean)
	if open == value then
		return
	end
	open = value
	-- 채팅·순위표가 카드를 가리지 않게 화면이 열려 있는 동안만 숨긴다
	for _, core in { Enum.CoreGuiType.PlayerList, Enum.CoreGuiType.Chat } do
		pcall(function()
			StarterGui:SetCoreGuiEnabled(core, not value)
		end)
	end
	if value and UserInputService:GetLastInputType() == Enum.UserInputType.Gamepad1 and cards[1] then
		GuiService.SelectedObject = cards[1].button
	elseif not value then
		GuiService.SelectedObject = nil
	end
end

local refresh: () -> ()

local function pick(field: string, value: string)
	if playersNeeded(field, value) > 0 then
		return
	end
	picks[field] = value
	Remotes.event("Vote"):FireServer(field, value)
	refresh()
	if picks.mode and picks.map and not foldedOnce then
		foldedOnce = true
		task.delay(FOLD_DELAY, function()
			setOpen(false)
			refresh()
		end)
	end
end

local function refreshCard(card: Card)
	local chosen = picks[card.field] == card.value
	local needed = playersNeeded(card.field, card.value)
	card.button.BackgroundColor3 = if chosen then CARD_CHOSEN else CARD
	card.button.AutoButtonColor = needed == 0
	card.stroke.Color = if chosen then card.color else Ui.LINE
	card.stroke.Thickness = if chosen then 3 else 1
	card.badge.Text = if needed > 0
		then t("vote.needPlayers", { count = needed })
		elseif chosen then t("vote.mine")
		else t("vote.pick")
	card.badge.BackgroundColor3 = if chosen then card.color else Ui.RAISED
	card.badge.TextColor3 = if chosen then Ui.PANEL elseif needed > 0 then Ui.MUTED else Ui.INK
	for _, bar in card.wave do
		bar.BackgroundTransparency = if needed > 0 then 0.75 elseif chosen then 0 else 0.45
	end

	local voters: { number } = (roundState.voters or {})[`{card.field}:{card.value}`] or {}
	card.count.Text = if #voters == 0
		then ""
		elseif #voters == 1 then t("vote.countOne")
		else t("vote.count", { count = #voters })
	local signature = table.concat(voters, ",")
	if signature == card.facesShown then
		return
	end
	card.facesShown = signature
	card.faces:ClearAllChildren()
	local size = if compact then 20 else 28
	for index = 1, math.min(#voters, MAX_FACES) do
		local face = Instance.new("ImageLabel")
		face.AnchorPoint = Vector2.new(1, 0)
		face.Position = UDim2.new(1, -(index - 1) * (size - 6), 0, 0)
		face.Size = UDim2.fromOffset(size, size)
		face.BackgroundColor3 = Ui.RAISED
		face.Image = `rbxthumb://type=AvatarHeadShot&id={voters[index]}&w=48&h=48`
		Ui.corner(face, size)
		face.Parent = card.faces
	end
end

function refresh()
	local voting = roundState.phase == "Intermission" and (roundState.role or "Lobby") == "Lobby"
	if voting and not wasVoting then
		table.clear(picks)
		-- 투표 도중 언어·화면을 바꿔도 서버에 있는 내 표를 그대로 보여준다
		for field, value in roundState.vote or {} do
			picks[field] = value
		end
		foldedOnce = false
		setOpen(true)
	elseif not voting then
		setOpen(false)
	end
	wasVoting = voting

	screen.Visible = voting and open
	pill.Visible = voting and not open
	if not voting then
		return
	end
	local seconds = roundState.timeLeft or 0
	timerLabel.Text = t("vote.seconds", { seconds = seconds })
	timerLabel.TextColor3 = if seconds <= 5 then Ui.ACCENT else Ui.INK
	hintLabel.Text = if picks.mode and picks.map then t("vote.done") else t("vote.hint")
	pillText.Text = t("vote.summary", {
		mode = if picks.mode then `@mode.{picks.mode}.name` else "@vote.notPicked",
		map = if picks.map then `@map.{picks.map}.name` else "@vote.notPicked",
		seconds = seconds,
	})
	pillButton.Text = if picks.mode and picks.map then t("vote.change") else t("vote.choose")
	for _, card in cards do
		refreshCard(card)
	end
end

local function text(
	parent: Instance,
	value: string,
	size: number,
	position: UDim2,
	box: UDim2,
	color: Color3?
): TextLabel
	local item = Ui.label(parent, value, size, color)
	item.Position = position
	item.Size = box
	item.TextXAlignment = Enum.TextXAlignment.Left
	item.TextYAlignment = Enum.TextYAlignment.Top
	return item
end

local function buildCard(
	parent: Instance,
	field: string,
	value: string,
	color: Color3,
	position: UDim2,
	size: UDim2
): Card
	local pad = if compact then 12 else 22
	local button = Ui.button(parent, "", size)
	button.Name = `{field}_{value}`
	button.Position = position
	button.BackgroundColor3 = CARD
	button.ClipsDescendants = true
	local stroke = Ui.stroke(button, Ui.LINE)

	local badge = Ui.label(button, "", if compact then 11 else 14)
	badge.Font = Enum.Font.GothamBold
	badge.AnchorPoint = Vector2.new(1, 1)
	badge.Position = UDim2.new(1, -pad, 1, -pad)
	badge.Size = if compact then UDim2.fromOffset(92, 24) else UDim2.fromOffset(132, 34)
	badge.BackgroundTransparency = 0
	badge.ZIndex = 3
	Ui.corner(badge, 6)

	local faces = Ui.frame(button, UDim2.new(1, -pad, 0, pad), UDim2.fromOffset(140, 28))
	faces.AnchorPoint = Vector2.new(1, 0)
	faces.ZIndex = 3
	local count = text(
		button,
		"",
		if compact then 11 else 13,
		UDim2.new(1, -pad, 0, pad + (if compact then 22 else 34)),
		UDim2.fromOffset(120, 16),
		Ui.MUTED
	)
	count.AnchorPoint = Vector2.new(1, 0)
	count.TextXAlignment = Enum.TextXAlignment.Right
	count.ZIndex = 3

	local card: Card = {
		field = field,
		value = value,
		button = button,
		stroke = stroke,
		color = color,
		badge = badge,
		count = count,
		faces = faces,
		facesShown = "",
		wave = {},
	}
	button.Activated:Connect(function()
		pick(field, value)
	end)
	table.insert(cards, card)
	return card
end

local function buildModeCard(parent: Instance, mode: string, position: UDim2, size: UDim2)
	local color = MODE_COLORS[mode]
	local card = buildCard(parent, "mode", mode, color, position, size)
	local pad = if compact then 12 else 22

	local waveHeightPixels = if compact then 44 else 104
	local wave = Ui.frame(
		card.button,
		UDim2.fromOffset(pad, if compact then 8 else 16),
		UDim2.new(1, -pad * 2 - (if compact then 90 else 130), 0, waveHeightPixels)
	)
	for index = 1, WAVE_BARS do
		local bar = Ui.frame(wave, UDim2.fromScale((index - 0.5) / WAVE_BARS, 0.5), UDim2.new(), color)
		bar.AnchorPoint = Vector2.new(0.5, 0.5)
		Ui.corner(bar, 2)
		card.wave[index] = bar
	end
	drawWave(card, 0)

	local nameY = if compact then 56 else 132
	local name = text(
		card.button,
		t(`mode.{mode}.name`),
		if compact then 21 else 34,
		UDim2.fromOffset(pad, nameY),
		UDim2.new(1, -pad * 2, 0, if compact then 26 else 42)
	)
	name.Font = Enum.Font.GothamBold
	text(
		card.button,
		t(`mode.{mode}.goal`),
		if compact then 12 else 17,
		UDim2.fromOffset(pad, nameY + (if compact then 28 else 46)),
		UDim2.new(1, -pad * 2, 0, if compact then 30 else 44)
	)
	local facts = `{t(`mode.{mode}.fact1`)} · {t(`mode.{mode}.fact2`)} · {t(`mode.{mode}.fact3`)}`
	local factLabel = text(
		card.button,
		facts,
		if compact then 11 else 14,
		UDim2.new(0, pad, 1, -pad),
		UDim2.new(1, -pad * 2 - (if compact then 98 else 144), 0, if compact then 24 else 34),
		color
	)
	factLabel.AnchorPoint = Vector2.new(0, 1)
	factLabel.TextYAlignment = Enum.TextYAlignment.Center
end

local function buildMapCard(parent: Instance, config: Maps.MapConfig, position: UDim2, size: UDim2)
	local card = buildCard(parent, "map", config.key, MAP_COLOR, position, size)
	local pad = if compact then 12 else 22
	local name = text(
		card.button,
		t(`map.{config.key}.name`),
		if compact then 16 else 22,
		UDim2.fromOffset(pad, if compact then 9 else 16),
		UDim2.new(1, -pad * 2 - (if compact then 70 else 130), 0, if compact then 20 else 28)
	)
	name.Font = Enum.Font.GothamBold
	text(
		card.button,
		t(`map.{config.key}.description`),
		if compact then 11 else 14,
		UDim2.fromOffset(pad, if compact then 30 else 48),
		UDim2.new(1, -pad * 2 - (if compact then 70 else 130), 0, if compact then 28 else 40),
		Ui.MUTED
	)

	-- 난이도: 막대 3칸 + 글자
	local level = DIFFICULTY_LEVEL[config.difficulty] or 2
	local rowHeight = if compact then 24 else 34
	local row = Ui.frame(card.button, UDim2.new(0, pad, 1, -pad), UDim2.new(1, -pad * 2, 0, rowHeight))
	row.AnchorPoint = Vector2.new(0, 1)
	for index = 1, 3 do
		local step = Ui.frame(
			row,
			UDim2.new(0, (index - 1) * 9, 0.5, 6),
			UDim2.fromOffset(6, 4 + index * 3),
			if index <= level then MAP_COLOR else Ui.LINE
		)
		step.AnchorPoint = Vector2.new(0, 1)
	end
	local info = text(
		row,
		`{t(`difficulty.{config.difficulty}`)} · {t("map.monsters", { count = config.monsterCount })}`,
		if compact then 11 else 14,
		UDim2.fromOffset(34, 0),
		UDim2.new(1, -34 - (if compact then 98 else 144), 1, 0),
		MAP_COLOR
	)
	info.TextYAlignment = Enum.TextYAlignment.Center
end

-- 화면 크기에 맞춰 PC용(1160×650) 또는 휴대폰용(640~820×348) 배치를 만들고 비율로 맞춘다
local function build()
	gui:ClearAllChildren()
	table.clear(cards)
	compact = viewport.Y < 600 or viewport.X < 900
	local minWidth = if compact then 640 else 1080
	local height = if compact then 348 else 650
	local margin = if compact then 8 else 24
	local scale =
		math.clamp(math.min((viewport.Y - margin * 2) / height, (viewport.X - margin * 2) / minWidth), 0.4, 1.8)
	local width = math.clamp((viewport.X - margin * 2) / scale, minWidth, if compact then 820 else 1160)

	screen = Ui.frame(gui, UDim2.new(), UDim2.fromScale(1, 1), Color3.fromRGB(8, 6, 6))
	screen.Name = "ModeSelect"
	screen.BackgroundTransparency = 0.06
	screen.Active = true -- 뒤쪽 조작 버튼이 눌리지 않게
	local canvas = Ui.frame(screen, UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(width, height))
	canvas.AnchorPoint = Vector2.new(0.5, 0.5)
	local uiScale = Instance.new("UIScale")
	uiScale.Scale = scale
	uiScale.Parent = canvas

	-- 머리글: 제목은 가운데 (왼쪽 위는 Roblox 메뉴 버튼 자리라 비워 둔다)
	local headerHeight = if compact then 34 else 52
	local title = Ui.label(canvas, t("vote.title"), if compact then 19 else 32)
	title.Font = Enum.Font.GothamBold
	title.AnchorPoint = Vector2.new(0.5, 0)
	title.Position = UDim2.fromScale(0.5, 0)
	title.Size = UDim2.fromOffset(if compact then 240 else 460, headerHeight)
	timerLabel = Ui.label(canvas, "", if compact then 22 else 34)
	timerLabel.Font = Enum.Font.GothamBold
	timerLabel.AnchorPoint = Vector2.new(1, 0)
	timerLabel.Position = UDim2.new(1, if compact then -142 else -212, 0, 0)
	timerLabel.Size = UDim2.fromOffset(if compact then 60 else 110, headerHeight)
	timerLabel.TextXAlignment = Enum.TextXAlignment.Right
	local buttonSize = UDim2.fromOffset(if compact then 62 else 92, if compact then 28 else 38)
	local close = Ui.button(canvas, t("vote.hide"), buttonSize)
	close.AnchorPoint = Vector2.new(1, 0.5)
	close.Position = UDim2.new(1, 0, 0, headerHeight / 2)
	local languageButton = Ui.button(canvas, LocaleController.otherName(), buttonSize)
	languageButton.AnchorPoint = Vector2.new(1, 0.5)
	languageButton.Position = UDim2.new(1, if compact then -70 else -102, 0, headerHeight / 2)
	languageButton.Activated:Connect(LocaleController.toggle)
	for _, item in { close, languageButton } do
		item.TextSize = if compact then 12 else 15
	end
	close.Activated:Connect(function()
		foldedOnce = true
		setOpen(false)
		refresh()
	end)

	local gap = if compact then 8 else 16
	local y = headerHeight + (if compact then 6 else 10)
	local function section(key: string)
		if not compact then
			text(canvas, t(key), 15, UDim2.fromOffset(0, y), UDim2.new(1, 0, 0, 20), Ui.MUTED)
			y += 26
		end
	end

	section("vote.modes")
	local modeHeight = if compact then 158 else 294
	for index, mode in MODE_KEYS do
		local count = #MODE_KEYS
		buildModeCard(
			canvas,
			mode,
			UDim2.new((index - 1) / count, if index == 1 then 0 else gap / 2, 0, y),
			UDim2.new(1 / count, -gap / 2, 0, modeHeight)
		)
	end
	y += modeHeight + gap

	section("vote.maps")
	local mapHeight = if compact then 104 else 152
	local maps = sortedMaps()
	local mapWidth = (width - gap * (#maps - 1)) / #maps
	for index, config in maps do
		buildMapCard(
			canvas,
			config,
			UDim2.fromOffset((index - 1) * (mapWidth + gap), y),
			UDim2.fromOffset(mapWidth, mapHeight)
		)
	end
	y += mapHeight + (if compact then 6 else 14)
	hintLabel = text(canvas, "", if compact then 12 else 15, UDim2.fromOffset(0, y), UDim2.new(1, 0, 0, 20), Ui.MUTED)
	hintLabel.TextXAlignment = Enum.TextXAlignment.Center

	-- 접힌 상태의 작은 막대
	pill = Ui.panel(gui, UDim2.fromOffset(380, 44), UDim2.new(0.5, 0, 0, 40), Vector2.new(0.5, 0))
	pill.Name = "ModeSummary"
	pillText = text(pill, "", 14, UDim2.fromOffset(14, 0), UDim2.new(1, -112, 1, 0))
	pillText.TextYAlignment = Enum.TextYAlignment.Center
	pillButton = Ui.button(pill, "", UDim2.fromOffset(80, 32))
	pillButton.TextSize = 13
	pillButton.AnchorPoint = Vector2.new(1, 0.5)
	pillButton.Position = UDim2.new(1, -6, 0.5, 0)
	pillButton.Activated:Connect(function()
		setOpen(true)
		refresh()
	end)
	refresh()
end

function LobbyController.init()
	gui = Instance.new("ScreenGui")
	gui.Name = "ModeSelect"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20 -- HUD(10) 위
	gui.AutoLocalize = false -- 번역은 Locale 이 한다
	gui.Parent = player:WaitForChild("PlayerGui")

	viewport = gui.AbsoluteSize
	build()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		viewport = gui.AbsoluteSize
		build()
	end)
	LocaleController.onChanged(build)

	Remotes.event("Round").OnClientEvent:Connect(function(state)
		roundState = state
		refresh()
	end)
	player:GetAttributeChangedSignal("Role"):Connect(function()
		roundState.role = player:GetAttribute("Role")
		refresh()
	end)
	Remotes.event("RequestRound"):FireServer()

	-- 고른 모드의 소리 모양만 움직인다
	task.spawn(function()
		while true do
			task.wait(0.08)
			if open and not GuiService.ReducedMotionEnabled then
				for _, card in cards do
					if card.field == "mode" and picks.mode == card.value then
						drawWave(card, os.clock())
					end
				end
			end
		end
	end)
end

return LobbyController
