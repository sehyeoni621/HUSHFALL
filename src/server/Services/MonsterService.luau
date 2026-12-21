--!strict
-- 탈출 모드의 AI 괴물. 상태: Wander(배회) → Listen(감지) → Search(수색) → Chase(추격) → AttackWarn/Attack
-- 소리만 듣는다: 소리를 안 내고 가만히 있는 플레이어는 바로 옆에 있어도 부딪히기 전엔 모른다
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local NoiseService = require(script.Parent.NoiseService)
local WorldService = require(script.Parent.WorldService)

type Monster = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	state: string,
	stateAt: number,
	target: Vector3?,
	lastHeard: number,
	lastAttack: number,
	waypoints: { PathWaypoint },
	waypointIndex: number,
	pathGoal: Vector3?,
	pathAt: number,
}

local MonsterService = {}

local TICK = 0.15
local BUMP_RANGE = 4 -- 소리와 상관없이 몸이 닿으면 잡힘
local monsters: { Monster } = {}
local active = false
local currentMap: WorldService.MapInfo? = nil
local catchCallback: ((Player, Model) -> ())? = nil
local effectRemote: RemoteEvent

local function setState(monster: Monster, state: string)
	if monster.state == state then
		return
	end
	monster.state = state
	monster.stateAt = os.clock()
	local mouth = if state == "Chase"
		then 2
		elseif state == "AttackWarn" or state == "Attack" then 3
		elseif state == "Listen" or state == "Search" then 1
		else 0
	monster.model:SetAttribute("State", state)
	monster.model:SetAttribute("Mouth", mouth)
	local map = currentMap
	local multiplier = if map then map.config.monsterSpeedMultiplier else 1
	local speeds = Game.Monster
	local speed = if state == "Chase"
		then speeds.chaseSpeed
		elseif state == "Search" then speeds.searchSpeed
		elseif state == "Wander" then speeds.wanderSpeed
		else 0
	monster.humanoid.WalkSpeed = speed * multiplier
	if speed == 0 then
		monster.humanoid:MoveTo(monster.root.Position)
	end
	if state == "Chase" then
		effectRemote:FireAllClients("Chase", monster.root.Position)
	end
end

local function face(monster: Monster, position: Vector3)
	local from = monster.root.Position
	local flat = Vector3.new(position.X, from.Y, position.Z)
	if (flat - from).Magnitude > 0.5 then
		monster.root.CFrame = CFrame.lookAt(from, flat)
	end
end

local function survivors(): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("Role") == "Survivor" then
			table.insert(list, player)
		end
	end
	return list
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- 길찾기: 목표가 바뀌었거나 오래됐으면 경로를 다시 계산하고, 한 칸씩 이동
local function moveToward(monster: Monster, goal: Vector3, repathEvery: number): boolean
	local now = os.clock()
	local goalChanged = not monster.pathGoal or ((monster.pathGoal :: Vector3) - goal).Magnitude > 6
	if goalChanged or now - monster.pathAt > repathEvery then
		monster.pathGoal = goal
		monster.pathAt = now
		local path = PathfindingService:CreatePath({
			AgentRadius = 3,
			AgentHeight = 11,
			AgentCanJump = false,
			WaypointSpacing = 6,
		})
		local ok = pcall(function()
			path:ComputeAsync(monster.root.Position, goal)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			monster.waypoints = path:GetWaypoints()
			monster.waypointIndex = math.min(2, #monster.waypoints)
		else
			monster.waypoints = {}
			monster.humanoid:MoveTo(goal)
		end
	end
	local waypoint = monster.waypoints[monster.waypointIndex]
	if waypoint then
		local flat = Vector3.new(waypoint.Position.X, monster.root.Position.Y, waypoint.Position.Z)
		if (flat - monster.root.Position).Magnitude < 4 then
			monster.waypointIndex += 1
			waypoint = monster.waypoints[monster.waypointIndex]
		end
		if waypoint then
			monster.humanoid:MoveTo(waypoint.Position)
		end
	end
	local flatGoal = Vector3.new(goal.X, monster.root.Position.Y, goal.Z)
	return (flatGoal - monster.root.Position).Magnitude < 7
end

local function hear(monster: Monster, position: Vector3)
	monster.lastHeard = os.clock()
	monster.target = position
	local state = monster.state
	if state == "Wander" or state == "Search" or state == "Idle" then
		setState(monster, "Listen")
		face(monster, position)
		effectRemote:FireAllClients("Listen", monster.root.Position)
	elseif state == "Listen" then
		-- 귀 기울이는 중에 또 들리면 바로 추격
		setState(monster, "Chase")
	end
end

local function attack(monster: Monster, player: Player)
	monster.lastAttack = os.clock()
	setState(monster, "AttackWarn")
	local victimRoot = rootOf(player)
	if victimRoot then
		face(monster, victimRoot.Position)
	end
	effectRemote:FireAllClients("AttackWarn", monster.root.Position)
	task.wait(Game.Monster.attackWarn)
	if not active or monster.model.Parent == nil then
		return
	end
	setState(monster, "Attack")
	local root = rootOf(player)
	if
		root
		and player:GetAttribute("Role") == "Survivor"
		and (root.Position - monster.root.Position).Magnitude <= Game.Monster.attackRange + 3
	then
		if catchCallback then
			catchCallback(player, monster.model)
		end
	end
	task.wait(0.6)
	if active and monster.model.Parent then
		setState(monster, "Search")
	end
end

local function tryCatch(monster: Monster): boolean
	if os.clock() - monster.lastAttack < Game.Monster.attackCooldown then
		return false
	end
	local hunting = monster.state == "Chase" or monster.state == "Search"
	for _, player in survivors() do
		local root = rootOf(player)
		if root and math.abs(root.Position.Y - monster.root.Position.Y) < 12 then
			local distance = (root.Position - monster.root.Position).Magnitude
			if distance <= BUMP_RANGE + 2 or (hunting and distance <= Game.Monster.attackRange) then
				task.spawn(attack, monster, player)
				return true
			end
		end
	end
	return false
end

local function randomPatrol(monster: Monster): Vector3?
	local map = currentMap
	if not map or #map.patrol == 0 then
		return nil
	end
	for _ = 1, 8 do
		local point = map.patrol[math.random(1, #map.patrol)]
		local distance = (point - monster.root.Position).Magnitude
		if distance > 24 and distance < 150 then
			return point
		end
	end
	return map.patrol[math.random(1, #map.patrol)]
end

local function think(monster: Monster)
	local now = os.clock()
	local elapsed = now - monster.stateAt
	local state = monster.state
	if state == "AttackWarn" or state == "Attack" then
		return
	end
	if tryCatch(monster) then
		return
	end
	if state == "Idle" then
		if elapsed > 1.5 then
			setState(monster, "Wander")
		end
	elseif state == "Wander" then
		if not monster.target or moveToward(monster, monster.target, 4) or elapsed > 25 then
			monster.target = randomPatrol(monster)
			monster.stateAt = now
		end
	elseif state == "Listen" then
		if elapsed > Game.Monster.listenTime then
			setState(monster, "Search")
		end
	elseif state == "Search" then
		local target = monster.target
		if target and moveToward(monster, target, 2) then
			-- 도착: 잠시 주변을 살핀다
			monster.humanoid:MoveTo(monster.root.Position)
			if elapsed > Game.Monster.searchTime then
				monster.target = nil
				setState(monster, "Wander")
			end
		elseif elapsed > 20 then
			monster.target = nil
			setState(monster, "Wander")
		end
	elseif state == "Chase" then
		local target = monster.target
		if target then
			moveToward(monster, target, 0.6)
		end
		if now - monster.lastHeard > Game.Monster.loseInterest then
			setState(monster, "Search")
		end
	end
end

function MonsterService.spawn(map: WorldService.MapInfo, count: number, onCatch: (Player, Model) -> ())
	MonsterService.clear()
	active = true
	currentMap = map
	catchCallback = onCatch
	for i = 1, count do
		local spawnPos = map.monsterSpawns[((i - 1) % #map.monsterSpawns) + 1]
		local model = MonsterModel.build(true)
		local root = model.PrimaryPart :: BasePart
		model:PivotTo(CFrame.new(spawnPos + Vector3.new(0, MonsterModel.HIP_HEIGHT + MonsterModel.ROOT_SIZE.Y / 2, 0)))
		model.Parent = map.folder
		CollectionService:AddTag(model, MonsterModel.TAG)
		pcall(function()
			root:SetNetworkOwner(nil)
		end)
		local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid
		local monster: Monster = {
			model = model,
			humanoid = humanoid,
			root = root,
			state = "",
			stateAt = os.clock(),
			target = nil,
			lastHeard = 0,
			lastAttack = 0,
			waypoints = {},
			waypointIndex = 1,
			pathGoal = nil,
			pathAt = 0,
		}
		setState(monster, "Idle")
		table.insert(monsters, monster)
		task.spawn(function()
			while active and model.Parent do
				local ok, err = pcall(think, monster)
				if not ok then
					warn(`[MonsterService] {err}`)
				end
				task.wait(TICK)
			end
		end)
	end
end

function MonsterService.clear()
	active = false
	for _, monster in monsters do
		monster.model:Destroy()
	end
	table.clear(monsters)
	currentMap = nil
	catchCallback = nil
end

function MonsterService.init()
	effectRemote = Remotes.event("Effect")
	NoiseService.onNoise(function(event)
		if not active then
			return
		end
		local source = event.source
		if source and source:GetAttribute("Role") ~= "Survivor" then
			return
		end
		local hearing = if currentMap then currentMap.config.hearingMultiplier else 1
		for _, monster in monsters do
			if
				monster.model.Parent
				and (monster.root.Position - event.position).Magnitude <= event.loudness * hearing
			then
				hear(monster, event.position)
			end
		end
	end)
end

return MonsterService
