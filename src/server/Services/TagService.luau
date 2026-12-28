--!strict
-- 술래잡기 모드(Hollow Tag): 무작위 플레이어 1명이 할로우모로 변신한다
-- 괴물 플레이어는 앞이 보이지 않고, 생존자가 낸 소리만 화면에 붉게 표시된다
-- 잡기 판정은 서버가 거리로만 한다 (클라이언트 요청 없음)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local NoiseService = require(script.Parent.NoiseService)

local TagService = {}

local monsterPlayer: Player? = nil
local active = false
local lastCatch = 0
local catchCallback: ((Player, Model?) -> ())? = nil
local pingRemote: RemoteEvent
local effectRemote: RemoteEvent
local morph: Model? = nil

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- 플레이어 캐릭터에 괴물 모델을 붙이고 원래 몸은 숨긴다
local function applyMorph(player: Player)
	local character = player.Character
	local root = rootOf(player)
	if not character or not root then
		return
	end
	for _, item in character:GetDescendants() do
		if (item:IsA("BasePart") and item ~= root) or item:IsA("Decal") then
			(item :: any).Transparency = 1
		end
	end
	local model = MonsterModel.build(false)
	local monsterRoot = model.PrimaryPart :: BasePart
	-- 플레이어 HumanoidRootPart(바닥에서 약 3스터드) 기준으로 괴물 발이 바닥에 닿게
	local offset = CFrame.new(0, MonsterModel.HIP_HEIGHT + MonsterModel.ROOT_SIZE.Y / 2 - 3, 0)
	model:PivotTo(root.CFrame * offset)
	local weld = Instance.new("Weld")
	weld.Part0 = root
	weld.Part1 = monsterRoot
	weld.C0 = offset
	weld.Parent = monsterRoot
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Massless = true
			part.CanCollide = part.Name == "Bumper" -- 벽에 막히는 원기둥만 남긴다
		end
	end
	model.Parent = character
	CollectionService:AddTag(model, MonsterModel.TAG)
	morph = model
end

local function setMorphState(state: string, mouth: number)
	local model = morph
	if model then
		model:SetAttribute("State", state)
		model:SetAttribute("Mouth", mouth)
	end
end

-- 좁은 틈에 너무 오래 숨으면 더 멀리서도 잡힌다 (RoundService 가 Exposed 를 붙인다)
local function catchRange(player: Player): number
	return Game.Tag.catchRange + (if player:GetAttribute("Exposed") then Game.HideLimit.reach else 0)
end

function TagService.monster(): Player?
	return monsterPlayer
end

-- players: 이번 판 참가자 전원. 반환: 괴물이 된 플레이어
function TagService.start(players: { Player }, onCatch: (Player, Model?) -> ()): Player
	active = true
	catchCallback = onCatch
	local chosen = players[math.random(1, #players)]
	monsterPlayer = chosen
	chosen:SetAttribute("Role", "Monster")
	applyMorph(chosen)
	setMorphState("Idle", 0)
	local humanoid = chosen.Character and chosen.Character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
	end
	-- 생존자가 숨을 시간이 지나면 풀려난다
	task.delay(Game.Tag.monsterBlindTime, function()
		if active and monsterPlayer == chosen and humanoid then
			humanoid.WalkSpeed = Game.Tag.monsterSpeed
			setMorphState("Wander", 0)
			effectRemote:FireAllClients("TagRelease", Vector3.zero)
		end
	end)

	task.spawn(function()
		while active and monsterPlayer == chosen do
			task.wait(0.15)
			local monsterRoot = rootOf(chosen)
			local character = chosen.Character
			local hum = if character then character:FindFirstChildOfClass("Humanoid") else nil
			if not monsterRoot or not hum then
				continue
			end
			local moving = monsterRoot.AssemblyLinearVelocity.Magnitude > 2
			local now = os.clock()
			if now - lastCatch > Game.CatchScene.length then
				setMorphState(if moving then "Chase" else "Wander", if moving then 2 else 0)
			end
			if now - lastCatch < Game.CatchScene.length + Game.Tag.catchCooldown or hum.WalkSpeed == 0 then
				continue
			end
			for _, player in Players:GetPlayers() do
				if player:GetAttribute("Role") ~= "Survivor" then
					continue
				end
				local root = rootOf(player)
				if root and (root.Position - monsterRoot.Position).Magnitude <= catchRange(player) then
					lastCatch = now
					-- 잡아먹는 동안은 희생자를 보고 멈춰 선다
					local target = Vector3.new(root.Position.X, monsterRoot.Position.Y, root.Position.Z)
					if (target - monsterRoot.Position).Magnitude > 0.5 then
						monsterRoot.CFrame = CFrame.lookAt(monsterRoot.Position, target)
					end
					hum.WalkSpeed = 0
					task.delay(Game.CatchScene.length, function()
						if active and monsterPlayer == chosen then
							hum.WalkSpeed = Game.Tag.monsterSpeed
						end
					end)
					setMorphState("Eat", 3)
					effectRemote:FireAllClients("AttackWarn", monsterRoot.Position)
					local callback = catchCallback
					if callback then
						callback(player, morph)
					end
					break
				end
			end
		end
	end)
	return chosen
end

function TagService.stop()
	active = false
	local model = morph
	if model then
		model:Destroy()
		morph = nil
	end
	local player = monsterPlayer
	monsterPlayer = nil
	catchCallback = nil
	if player and player.Parent then
		task.spawn(function()
			player:LoadCharacterAsync() -- 원래 아바타로 복구
		end)
	end
end

function TagService.init()
	pingRemote = Remotes.event("NoisePing")
	effectRemote = Remotes.event("Effect")
	NoiseService.onNoise(function(event)
		local player = monsterPlayer
		if not active or not player then
			return
		end
		local source = event.source
		if source and source:GetAttribute("Role") ~= "Survivor" then
			return
		end
		local root = rootOf(player)
		if root and (root.Position - event.position).Magnitude <= event.loudness * 1.6 then
			pingRemote:FireClient(player, event.position, event.loudness)
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		if player == monsterPlayer then
			monsterPlayer = nil
			active = false
			morph = nil
		end
	end)
end

return TagService
