--!strict
-- 이동 속도와 소음. 소음은 서버가 플레이어의 실제 이동 속도·바닥으로 계산한다
-- 클라이언트는 "웅크리기/달리기/손전등/병 던지기" 요청만 보내고, 값은 서버가 정한다
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local Monetization = require(ReplicatedStorage.Shared.Config.Monetization)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local DataService = require(script.Parent.DataService)
local MonetizationService = require(script.Parent.MonetizationService)

export type NoiseEvent = {
	position: Vector3,
	loudness: number,
	source: Player?,
	kind: string,
	unmasked: boolean?, -- 문·기계 소리: 발전기 소음에 묻히지 않는다
}

local NoiseService = {}

local TICK = 0.25
local listeners: { (NoiseEvent) -> () } = {}
local tracked: { [Player]: boolean } = {}
local roundBottles: { [Player]: number } = {}
local lastThrow: { [Player]: number } = {}
local noiseRemote: RemoteEvent

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function getRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function isMasked(position: Vector3): boolean
	for _, zone in CollectionService:GetTagged("NoiseMask") do
		if zone:IsA("BasePart") then
			local localPos = zone.CFrame:PointToObjectSpace(position)
			local half = zone.Size / 2
			if math.abs(localPos.X) <= half.X and math.abs(localPos.Y) <= half.Y and math.abs(localPos.Z) <= half.Z then
				return true
			end
		end
	end
	return false
end

local function floorMultiplier(root: BasePart): number
	local character = root.Parent
	rayParams.FilterDescendantsInstances = if character then { character } else {}
	local result = workspace:Raycast(root.Position, Vector3.new(0, -8, 0), rayParams)
	if not result then
		return 1
	end
	local custom = result.Instance:GetAttribute("NoiseMultiplier")
	if typeof(custom) == "number" then
		return custom
	end
	if result.Material == Enum.Material.DiamondPlate or result.Material == Enum.Material.Metal then
		return Game.Noise.metalMultiplier
	end
	return 1
end

local function mask(event: NoiseEvent)
	if event.unmasked then
		return
	end
	if isMasked(event.position) then
		event.loudness *= Game.MASK_MULTIPLIER
	end
	for _, generator in CollectionService:GetTagged("GeneratorHum") do
		if generator:IsA("BasePart") then
			local radius = generator:GetAttribute("NoiseMaskRadius")
			if typeof(radius) == "number" and (generator.Position - event.position).Magnitude <= radius then
				event.loudness *= Game.MASK_MULTIPLIER
				break
			end
		end
	end
end

function NoiseService.emit(event: NoiseEvent)
	mask(event)
	for _, listener in listeners do
		task.spawn(listener, event)
	end
end

function NoiseService.onNoise(callback: (NoiseEvent) -> ())
	table.insert(listeners, callback)
end

-- 이번 판에 소음을 내는 플레이어 (생존자만). false 면 추적 중지
function NoiseService.setTracked(player: Player, on: boolean)
	tracked[player] = if on then true else nil
	if on then
		roundBottles[player] = Game.START_BOTTLES
		player:SetAttribute("Crouching", false)
		player:SetAttribute("Sprinting", false)
	else
		roundBottles[player] = nil
	end
	NoiseService.applySpeed(player)
end

function NoiseService.bottlesLeft(player: Player): number
	local data = DataService.get(player)
	return (roundBottles[player] or 0) + (if data then data.bottles else 0)
end

function NoiseService.applySpeed(player: Player)
	local humanoid = getHumanoid(player)
	if not humanoid then
		return
	end
	if player:GetAttribute("Role") == "Monster" then
		return -- 술래잡기 괴물 속도는 TagService 가 정함
	end
	if player:GetAttribute("Crouching") then
		humanoid.WalkSpeed = Game.CROUCH_SPEED
	elseif player:GetAttribute("Sprinting") then
		humanoid.WalkSpeed = Game.SPRINT_SPEED
	else
		humanoid.WalkSpeed = Game.WALK_SPEED
	end
	humanoid.JumpPower = if tracked[player] then 30 else 50
end

local function footstepLoudness(player: Player, root: BasePart): (number, string)
	local velocity = root.AssemblyLinearVelocity
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	if speed < 1 then
		return 0, "still"
	end
	local loudness, kind
	if speed <= Game.CROUCH_SPEED + 1 then
		loudness, kind = Game.Noise.crouch, "crouch"
	elseif speed <= Game.WALK_SPEED + 2 then
		loudness, kind = Game.Noise.walk, "walk"
	else
		loudness, kind = Game.Noise.sprint, "sprint"
	end
	loudness *= floorMultiplier(root)
	if MonetizationService.ownsPassKey(player, "SilentSteps") then
		loudness *= Game.SILENT_STEPS_MULTIPLIER
	end
	return loudness, kind
end

local function throwBottle(player: Player, target: Vector3)
	if not tracked[player] then
		return
	end
	local root = getRoot(player)
	if not root then
		return
	end
	local now = os.clock()
	if now - (lastThrow[player] or 0) < Game.BOTTLE_COOLDOWN then
		return
	end
	-- 판마다 주는 병을 먼저 쓰고, 그다음 구매한 병
	if (roundBottles[player] or 0) > 0 then
		roundBottles[player] -= 1
	else
		local data = DataService.get(player)
		if not data or data.bottles <= 0 then
			return
		end
		data.bottles -= 1
		DataService.markChanged(player)
	end
	lastThrow[player] = now

	local from = root.Position + Vector3.new(0, 1.5, 0)
	local offset = target - from
	if offset.Magnitude > Game.BOTTLE_MAX_RANGE then
		target = from + offset.Unit * Game.BOTTLE_MAX_RANGE
	end
	local bottle = Instance.new("Part")
	bottle.Name = "Bottle"
	bottle.Size = Vector3.new(0.5, 1.2, 0.5)
	bottle.Color = Color3.fromRGB(60, 110, 70)
	bottle.Material = Enum.Material.Glass
	bottle.Transparency = 0.3
	bottle.Anchored = true
	bottle.CanCollide = false
	bottle.CFrame = CFrame.new(from)
	bottle.Parent = workspace
	local flight = math.clamp((target - from).Magnitude / 45, 0.25, 1.4)
	task.spawn(function()
		local start = os.clock()
		while os.clock() - start < flight do
			local t = (os.clock() - start) / flight
			local pos = from:Lerp(target, t) + Vector3.new(0, math.sin(t * math.pi) * 6, 0)
			bottle.CFrame = CFrame.new(pos) * CFrame.Angles(t * 12, t * 7, 0)
			RunService.Heartbeat:Wait()
		end
		bottle:Destroy()
		NoiseService.emit({ position = target, loudness = Game.Noise.bottle, source = nil, kind = "bottle" })
		Remotes.event("Effect"):FireAllClients("Bottle", target)
	end)
	noiseRemote:FireClient(player, 0, NoiseService.bottlesLeft(player))
end

local function toggleFlashlight(player: Player)
	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return
	end
	local light = head:FindFirstChild("Flashlight")
	if light and light:IsA("SpotLight") then
		light.Enabled = not light.Enabled
	else
		local spot = Instance.new("SpotLight")
		spot.Name = "Flashlight"
		spot.Range = 40
		spot.Angle = 40
		spot.Brightness = 2.2
		spot.Shadows = true
		spot.Face = Enum.NormalId.Front
		spot.Parent = head
		light = spot
	end
	local data = DataService.get(player)
	for _, option in Monetization.LightColors do
		if data and option.key == data.lightColor then
			(light :: SpotLight).Color = option.color
		end
	end
	if tracked[player] then
		NoiseService.emit({
			position = head.Position,
			loudness = Game.Noise.flashlight,
			source = player,
			kind = "click",
		})
	end
end

function NoiseService.init()
	noiseRemote = Remotes.event("Noise")

	Remotes.event("Move").OnServerEvent:Connect(function(player, kind, on)
		if typeof(on) ~= "boolean" then
			return
		end
		if kind == "Crouch" then
			player:SetAttribute("Crouching", on)
			if on then
				player:SetAttribute("Sprinting", false)
			end
		elseif kind == "Sprint" then
			player:SetAttribute("Sprinting", on and not player:GetAttribute("Crouching"))
		else
			return
		end
		NoiseService.applySpeed(player)
	end)

	Remotes.event("Throw").OnServerEvent:Connect(function(player, target)
		if typeof(target) == "Vector3" then
			throwBottle(player, target)
		end
	end)

	Remotes.event("Flashlight").OnServerEvent:Connect(toggleFlashlight)

	Remotes.event("SetLightColor").OnServerEvent:Connect(function(player, key)
		local data = DataService.get(player)
		if not data or typeof(key) ~= "string" then
			return
		end
		for _, option in Monetization.LightColors do
			if option.key == key and (not option.pass or MonetizationService.ownsPassKey(player, option.pass)) then
				data.lightColor = key
				DataService.markChanged(player)
			end
		end
	end)

	local function onCharacter(player: Player, character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid or not humanoid:IsA("Humanoid") then
			return
		end
		NoiseService.applySpeed(player)
		humanoid.StateChanged:Connect(function(_, new)
			if new == Enum.HumanoidStateType.Landed and tracked[player] then
				local root = getRoot(player)
				if root then
					NoiseService.emit({
						position = root.Position,
						loudness = Game.Noise.land * floorMultiplier(root),
						source = player,
						kind = "land",
					})
				end
			end
		end)
	end
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacter(player, character)
		end)
		if player.Character then
			task.spawn(onCharacter, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		tracked[player] = nil
		roundBottles[player] = nil
		lastThrow[player] = nil
	end)

	-- 발소리: 0.25초마다 실제 속도로 계산
	task.spawn(function()
		while true do
			task.wait(TICK)
			for player in tracked do
				local root = getRoot(player)
				if not root or player:GetAttribute("Role") ~= "Survivor" then
					continue
				end
				local loudness, kind = footstepLoudness(player, root)
				if loudness > 0 then
					NoiseService.emit({ position = root.Position, loudness = loudness, source = player, kind = kind })
				end
				noiseRemote:FireClient(player, loudness, NoiseService.bottlesLeft(player))
			end
		end
	end)
end

return NoiseService
