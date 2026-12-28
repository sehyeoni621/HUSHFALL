--!strict
-- 공포 연출: 깜빡이는 전등, 괴물이 가까울 때 심장 소리·붉은 비네트, 잡혔을 때 암전,
-- 술래잡기 괴물 화면(앞이 안 보이고 소리만 붉게 표시), 효과음
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Sounds = require(ReplicatedStorage.Shared.Config.Sounds)
local LocaleController = require(script.Parent.LocaleController)

local FxController = {}

local player = Players.LocalPlayer
local gui: ScreenGui
local vignette: Frame
local blackout: Frame
local blind: Frame
local correction: ColorCorrectionEffect
local heartbeat: Sound?
local flickering: { [BasePart]: number } = {}

function FxController.playSound(name: string, position: Vector3?, volume: number?): Sound?
	local id = Sounds[name]
	if not id or id == 0 then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.SoundId = `rbxassetid://{id}`
	sound.Volume = volume or 0.8
	if position then
		local anchor = Instance.new("Part")
		anchor.Anchored = true
		anchor.CanCollide = false
		anchor.CanQuery = false
		anchor.Transparency = 1
		anchor.Size = Vector3.one
		anchor.Position = position
		anchor.Parent = workspace
		sound.RollOffMaxDistance = 160
		sound.Parent = anchor
		sound.Ended:Connect(function()
			anchor:Destroy()
		end)
	else
		sound.Parent = SoundService
		sound.Ended:Connect(function()
			sound:Destroy()
		end)
	end
	sound:Play()
	return sound
end

local playSound = FxController.playSound

local function nearestMonster(): (number, string?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return math.huge, nil
	end
	local best, bestState = math.huge, nil
	for _, model in CollectionService:GetTagged(MonsterModel.TAG) do
		local primary = if model:IsA("Model") then model.PrimaryPart else nil
		if primary and not model:IsDescendantOf(character :: Model) then
			local distance = (primary.Position - root.Position).Magnitude
			if distance < best then
				best = distance
				bestState = model:GetAttribute("State") :: string?
			end
		end
	end
	return best, bestState
end

local function flash(color: Color3, hold: number)
	blackout.BackgroundColor3 = color
	blackout.BackgroundTransparency = 0
	task.delay(hold, function()
		TweenService:Create(blackout, TweenInfo.new(1.2), { BackgroundTransparency = 1 }):Play()
	end)
end

-- 괴물 플레이어 화면에 소리 위치를 붉은 원으로 (벽 너머로도 보임)
local function ping(position: Vector3, loudness: number)
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.Position = position
	anchor.Parent = workspace
	local board = Instance.new("BillboardGui")
	board.AlwaysOnTop = true
	board.LightInfluence = 0
	local size = math.clamp(loudness / 6, 3, 14)
	board.Size = UDim2.fromScale(size, size)
	board.Parent = anchor
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(0.3, 0.3)
	ring.BackgroundTransparency = 1
	ring.Parent = board
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 60, 45)
	stroke.Thickness = 3
	stroke.Parent = ring
	local info = TweenInfo.new(Game.Tag.pingTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(ring, info, { Size = UDim2.fromScale(1, 1) }):Play()
	TweenService:Create(stroke, info, { Transparency = 1 }):Play()
	task.delay(Game.Tag.pingTime, function()
		anchor:Destroy()
	end)
end

-- 화면을 까맣게 (잡아먹히는 장면의 끝). hold 초 뒤에 천천히 밝아진다
function FxController.cutToBlack(hold: number)
	flash(Color3.new(0, 0, 0), hold)
end

local function applyRole()
	local role = player:GetAttribute("Role")
	local camera = workspace.CurrentCamera
	if role == "Survivor" then
		player.CameraMode = Enum.CameraMode.LockFirstPerson
		correction.Saturation = -0.45
		correction.Contrast = 0.15
		correction.TintColor = Color3.fromRGB(255, 235, 230)
		blind.Visible = false
	elseif role == "Monster" then
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMaxZoomDistance = 18
		correction.Saturation = -1
		correction.Contrast = 0.4
		correction.TintColor = Color3.fromRGB(255, 150, 140)
		blind.Visible = true
	else
		player.CameraMode = Enum.CameraMode.Classic
		player.CameraMaxZoomDistance = 30
		correction.Saturation = -0.2
		correction.Contrast = 0.05
		correction.TintColor = Color3.fromRGB(255, 245, 240)
		blind.Visible = false
	end
	if camera then
		camera.FieldOfView = if role == "Survivor" then 78 else 70
	end
end

local function onEffect(kind: string, position: Vector3, victim: Player?, monster: Model?)
	if kind == "Caught" then
		-- 괴물에게 잡힌 장면은 CatchSceneController 가 보여 준다. 여기는 괴물 없이 탈락한 경우만
		if victim == player and not monster then
			flash(Color3.fromRGB(40, 0, 0), 1.6)
		end
	elseif kind == "Chase" then
		local distance = nearestMonster()
		if distance < 90 then
			playSound("ChaseSting", nil, 0.7)
			playSound("MonsterCrack", position)
		end
	elseif kind == "Listen" then
		playSound("MonsterSeam", position)
	elseif kind == "AttackWarn" then
		playSound("MonsterClick", position, 1)
		playSound("MonsterRoar", position)
	elseif kind == "Bottle" then
		playSound("Bottle", position)
	elseif kind == "FusePickup" then
		playSound("FusePickup")
	elseif kind == "FuseInsert" then
		playSound("FuseInsert", position)
	elseif kind == "GateOpen" then
		playSound("GateOpen", position, 1)
	elseif kind == "TagRelease" then
		flash(Color3.fromRGB(20, 0, 0), 0.4)
	end
end

function FxController.init()
	gui = Instance.new("ScreenGui")
	gui.Name = "Fx"
	gui.IgnoreGuiInset = true
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = player:WaitForChild("PlayerGui")

	-- 붉은 비네트: 가장자리만 어둡고 붉게
	vignette = Instance.new("Frame")
	vignette.Size = UDim2.fromScale(1, 1)
	vignette.BackgroundColor3 = Color3.fromRGB(90, 0, 0)
	vignette.BackgroundTransparency = 1
	vignette.BorderSizePixel = 0
	vignette.Parent = gui
	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.25, 0.9),
		NumberSequenceKeypoint.new(0.75, 0.9),
		NumberSequenceKeypoint.new(1, 0),
	})
	gradient.Parent = vignette

	blind = Instance.new("Frame")
	blind.Name = "Blind"
	blind.Size = UDim2.fromScale(1, 1)
	blind.BackgroundColor3 = Color3.new(0, 0, 0)
	blind.BackgroundTransparency = 0.08
	blind.BorderSizePixel = 0
	blind.Visible = false
	blind.Parent = gui
	local hint = Instance.new("TextLabel")
	hint.AnchorPoint = Vector2.new(0.5, 1)
	hint.Position = UDim2.new(0.5, 0, 1, -110)
	hint.Size = UDim2.fromOffset(520, 30)
	hint.BackgroundTransparency = 1
	hint.Font = Enum.Font.GothamMedium
	hint.TextSize = 16
	hint.TextColor3 = Color3.fromRGB(230, 120, 110)
	hint.Text = LocaleController.t("hud.monsterHint")
	LocaleController.onChanged(function()
		hint.Text = LocaleController.t("hud.monsterHint")
	end)
	hint.Parent = blind

	blackout = Instance.new("Frame")
	blackout.Size = UDim2.fromScale(1, 1)
	blackout.BackgroundColor3 = Color3.new(0, 0, 0)
	blackout.BackgroundTransparency = 1
	blackout.BorderSizePixel = 0
	blackout.ZIndex = 10
	blackout.Parent = gui

	correction = Instance.new("ColorCorrectionEffect")
	correction.Name = "HushfallGrade"
	correction.Parent = Lighting
	local blur = Instance.new("BloomEffect")
	blur.Intensity = 0.4
	blur.Threshold = 0.9
	blur.Parent = Lighting

	applyRole()
	player:GetAttributeChangedSignal("Role"):Connect(applyRole)

	Remotes.event("Effect").OnClientEvent:Connect(onEffect)
	Remotes.event("NoisePing").OnClientEvent:Connect(ping)

	if Sounds.Heartbeat ~= 0 then
		local sound = Instance.new("Sound")
		sound.SoundId = `rbxassetid://{Sounds.Heartbeat}`
		sound.Looped = true
		sound.Volume = 0
		sound.Parent = SoundService
		sound:Play()
		heartbeat = sound
	end

	local shake = 0
	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		-- 전등 깜빡임
		for _, lamp in CollectionService:GetTagged("FlickerLight") do
			if not lamp:IsA("BasePart") then
				continue
			end
			local light = lamp:FindFirstChildOfClass("PointLight")
			if not light then
				continue
			end
			local offUntil = flickering[lamp]
			if offUntil then
				if now >= offUntil then
					flickering[lamp] = nil
					light.Enabled = true
				end
			else
				local chance = (lamp:GetAttribute("FlickerChance") :: number?) or 0
				local distance, _ = nearestMonster()
				if distance < 50 then
					chance *= 6 -- 괴물이 가까우면 더 자주 깜빡임
				end
				if math.random() < chance * dt then
					light.Enabled = false
					flickering[lamp] = now + 0.05 + math.random() * 0.35
				end
			end
		end

		-- 괴물과의 거리 → 비네트·심장 소리·흔들림
		local role = player:GetAttribute("Role")
		local distance, state = nearestMonster()
		local fear = if role == "Survivor" then math.clamp(1 - distance / 60, 0, 1) else 0
		vignette.BackgroundTransparency = 1 - fear * 0.75
		if heartbeat then
			heartbeat.Volume = fear * 1.2
			heartbeat.PlaybackSpeed = 0.8 + fear * 0.7
		end
		local camera = workspace.CurrentCamera
		if camera and role == "Survivor" and state == "Chase" and distance < 40 then
			shake = math.min(shake + dt * 2, 0.6)
		else
			shake = math.max(shake - dt * 2, 0)
		end
		if camera and shake > 0 then
			local amount = shake * (1 - distance / 40) * 0.02
			camera.CFrame *= CFrame.Angles(
				(math.random() - 0.5) * amount,
				(math.random() - 0.5) * amount,
				(math.random() - 0.5) * amount
			)
		end
	end)
end

return FxController
