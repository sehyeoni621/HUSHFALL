--!strict
-- 탈출 모드의 AI 괴물. 상태: Wander(배회) → Listen(감지) → Search(수색) → Chase(추격) → AttackWarn/Attack
-- 소리를 듣고 쫓는다: 소리를 안 내고 가만히 있으면 부딪히기 전엔 모른다. 농장에서는 앞도 본다 (맵 설정 sightRange)
local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage.Shared.Config.Game)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local NoiseService = require(script.Parent.NoiseService)
local WorldService = require(script.Parent.WorldService)
local MapBuilder = require(script.Parent.Parent.MapBuilder)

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
	pauseAt: number, -- 배회 중 다음에 멈춰 설 때
	pauseUntil: number,
	speed: number,
	sawAt: number,
}

local MonsterService = {}

local TICK = 0.15
-- 목표가 벽 구석이면 몸이 커서 이만큼까지만 다가갈 수 있다 (구석까지의 대각선 거리)
local ARRIVE_RANGE = MonsterModel.BODY_RADIUS * 1.27
local BUMP_RANGE = 4.6 -- 소리와 상관없이 몸이 닿으면 잡힘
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
		elseif state == "AttackWarn" or state == "Attack" or state == "Eat" then 3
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
	monster.speed = speed * multiplier
	monster.humanoid.WalkSpeed = monster.speed
	if speed == 0 then
		monster.humanoid:MoveTo(monster.root.Position)
	end
	if state == "Chase" then
		-- 길 계산을 기다리지 않고 소리 난 쪽으로 바로 튀어 나간다
		if monster.target then
			monster.humanoid:MoveTo(monster.target)
		end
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

local function findPath(from: Vector3, goal: Vector3): { PathWaypoint }?
	local path = PathfindingService:CreatePath({
		AgentRadius = math.round(MonsterModel.BODY_RADIUS),
		AgentHeight = 9.5,
		AgentCanJump = false,
		WaypointSpacing = 6,
		Costs = { [MapBuilder.CORN_LABEL] = 1 / Game.Monster.cornSpeed },
	})
	local ok = pcall(function()
		path:ComputeAsync(from, goal)
	end)
	return if ok and path.Status == Enum.PathStatus.Success then path:GetWaypoints() else nil
end

-- 기계 속이나 좁은 틈처럼 몸이 못 들어가는 자리로 갈 때: 그 자리에서 가장 가까운 순찰 지점
local function nearestPatrol(goal: Vector3): Vector3?
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _, point in if currentMap then currentMap.patrol else {} do
		local distance = (point - goal).Magnitude
		if distance < bestDistance then
			best, bestDistance = point, distance
		end
	end
	return best
end

-- 길찾기: 목표가 바뀌었거나 오래됐으면 경로를 다시 계산하고, 한 칸씩 이동
local function moveToward(monster: Monster, goal: Vector3, repathEvery: number): boolean
	local now = os.clock()
	local goalChanged = not monster.pathGoal or ((monster.pathGoal :: Vector3) - goal).Magnitude > 6
	if goalChanged or now - monster.pathAt > repathEvery then
		monster.pathGoal = goal
		monster.pathAt = now
		local waypoints = findPath(monster.root.Position, goal)
		if not waypoints then
			local near = nearestPatrol(goal)
			waypoints = if near then findPath(monster.root.Position, near) else nil
		end
		monster.waypoints = waypoints or {}
		monster.waypointIndex = math.min(2, #monster.waypoints)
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
	if not waypoint then
		-- 길이 끝났거나 없으면 남은 거리는 곧장 다가간다
		monster.humanoid:MoveTo(goal)
	end
	local flatGoal = Vector3.new(goal.X, monster.root.Position.Y, goal.Z)
	return (flatGoal - monster.root.Position).Magnitude < ARRIVE_RANGE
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

-- 좁은 틈에 너무 오래 숨은 플레이어에게는 팔이 더 멀리 닿는다 (RoundService 가 Exposed 를 붙인다)
local function attackRange(player: Player): number
	return Game.Monster.attackRange + (if player:GetAttribute("Exposed") then Game.HideLimit.reach else 0)
end

-- 몸 한가운데가 옥수수 속이면 느려진다
local function inCorn(monster: Monster): boolean
	local map = currentMap
	if not map then
		return false
	end
	local position = monster.root.Position
	for _, hedge in map.corn do
		local offset = hedge.CFrame:PointToObjectSpace(position)
		if math.abs(offset.X) <= hedge.Size.X / 2 and math.abs(offset.Z) <= hedge.Size.Z / 2 then
			return true
		end
	end
	return false
end

local sightParams = RaycastParams.new()
sightParams.FilterType = Enum.RaycastFilterType.Include

-- 앞에 보이는 가장 가까운 생존자. 벽·건초·옥수수가 시야를 가린다
local function look(monster: Monster): Player?
	local map = currentMap
	if not map or map.config.sightRange <= 0 then
		return nil
	end
	sightParams.FilterDescendantsInstances = { map.geometry }
	local eye = monster.root.Position + Vector3.new(0, 3, 0)
	local forward = monster.root.CFrame.LookVector
	local best: Player? = nil
	local bestDistance = math.huge
	for _, player in survivors() do
		local root = rootOf(player)
		if not root then
			continue
		end
		local offset = root.Position - eye
		local distance = offset.Magnitude
		local range = map.config.sightRange * (if player:GetAttribute("Crouching") then Game.Monster.sightCrouch else 1)
		if distance > range or distance >= bestDistance then
			continue
		end
		if math.deg(forward:Angle(offset * Vector3.new(1, 0, 1))) > Game.Monster.sightAngle / 2 then
			continue
		end
		if not workspace:Raycast(eye, offset, sightParams) then
			best, bestDistance = player, distance
		end
	end
	return best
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
	local caught = false
	if
		root
		and player:GetAttribute("Role") == "Survivor"
		and (root.Position - monster.root.Position).Magnitude <= attackRange(player) + 3
	then
		if catchCallback then
			caught = true
			face(monster, root.Position)
			setState(monster, "Eat")
			catchCallback(player, monster.model)
		end
	end
	task.wait(if caught then Game.CatchScene.length else 0.6)
	monster.lastAttack = os.clock()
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
			if distance <= BUMP_RANGE + 2 or (hunting and distance <= attackRange(player)) then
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
	if state == "AttackWarn" or state == "Attack" or state == "Eat" then
		return
	end
	if tryCatch(monster) then
		return
	end
	if monster.speed > 0 then
		monster.humanoid.WalkSpeed = monster.speed * (if inCorn(monster) then Game.Monster.cornSpeed else 1)
	end
	if now - monster.sawAt > Game.Monster.sightEvery then
		local seen = look(monster)
		local root = if seen then rootOf(seen) else nil
		if root then
			monster.sawAt = now
			hear(monster, root.Position)
			return
		end
	end
	if state == "Idle" then
		if elapsed > 1.5 then
			setState(monster, "Wander")
		end
	elseif state == "Wander" then
		-- 가끔 우뚝 멈춰 섰다가 다시 걷는다
		if now >= monster.pauseAt then
			monster.pauseUntil = now + 0.6 + math.random() * 0.6
			monster.pauseAt = monster.pauseUntil + 3 + math.random() * 4
			monster.humanoid:MoveTo(monster.root.Position)
		end
		if now < monster.pauseUntil then
			return
		end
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
			pauseAt = os.clock() + 4,
			pauseUntil = 0,
			speed = 0,
			sawAt = 0,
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
