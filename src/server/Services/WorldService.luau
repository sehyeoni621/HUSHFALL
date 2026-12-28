--!strict
-- 로비와 맵 2종(폐공장·폐농장)을 코드로 생성 (Studio 에서 따로 만들 것 없음)
-- 배치는 MapData, 파트 생성은 MapBuilder, 여기서는 문·장치·조명처럼 판마다 바뀌는 것을 다룬다
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Maps = require(ReplicatedStorage.Shared.Config.Maps)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)
local MapBuilder = require(script.Parent.Parent.MapBuilder)
local MapData = script.Parent.Parent.MapData

-- 퓨즈·부품을 넣는 장치. 공장은 발전기 3대(하나씩), 농장은 권양기 1대(3개)
export type Station = { panel: BasePart, lamp: BasePart, slots: number, inserted: number, humRadius: number }
export type Door = { parts: { BasePart }, closed: { CFrame }, lift: number }

export type MapInfo = {
	key: string,
	config: Maps.MapConfig,
	folder: Folder,
	geometry: Folder,
	spawn: CFrame,
	monsterSpawns: { Vector3 },
	fuseSpots: { Vector3 },
	patrol: { Vector3 },
	patrolLate: { Vector3 }, -- 지하 문이 열린 뒤 더해지는 순찰 지점
	safeZones: { { Vector3 } },
	corn: { BasePart },
	stations: { Station },
	breaker: BasePart?, -- 있으면 장치를 다 켠 뒤 차단기까지 내려야 탈출문이 열린다
	breakerLamp: BasePart?,
	innerDoors: { Door }, -- 장치를 다 켜면 열리는 문
	exitDoors: { Door }, -- 탈출문
	exitZone: BasePart,
}

local WorldService = {}

local ORIGINS = {
	Factory = Vector3.new(1000, 40, 0),
	Farm = Vector3.new(3000, 0, 0),
} :: { [string]: Vector3 }

local LAMP_OFF = Color3.fromRGB(255, 40, 24)
local LAMP_ON = Color3.fromRGB(80, 255, 130)

local maps: { [string]: MapInfo } = {}
local lobbySpawn = CFrame.new(0, 4, 0)

local function block(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	parent: Instance
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CollisionGroup = MonsterModel.WORLD_GROUP -- 괴물 몸통이 막히는 것들
	part.Parent = parent
	return part
end

local function door(parts: { BasePart }, lift: number): Door
	local closed = {}
	for _, part in parts do
		table.insert(closed, part.CFrame)
	end
	return { parts = parts, closed = closed, lift = lift }
end

local function moveAll(origin: Vector3, points: { Vector3 }): { Vector3 }
	local moved = {}
	for _, point in points do
		table.insert(moved, origin + point)
	end
	return moved
end

local function buildMap(key: string): MapInfo
	local config = Maps.List[key]
	local origin = ORIGINS[key]
	local data = (require :: any)(MapData:FindFirstChild(key)) :: MapBuilder.MapData
	local built = MapBuilder.build(key, data, origin, config)
	local parts = built.parts

	local safeZones = {}
	for _, zone in data.safeZones do
		table.insert(safeZones, moveAll(origin, zone))
	end

	local stations: { Station } = {}
	local innerDoors: { Door } = {}
	local exitDoors: { Door } = {}
	if key == "Factory" then
		for i, panel in parts.GenPanel do
			table.insert(
				stations,
				{ panel = panel, lamp = parts.GenLamp[i], slots = 1, inserted = 0, humRadius = data.masks[1].radius }
			)
		end
		innerDoors = { door(parts.Shutter, 13.5), door(parts.ChuteGrill, 6.8) }
		exitDoors = { door(parts.FireDoor, 11.5), door(parts.ExitGate, 11.5) }
	else
		table.insert(stations, {
			panel = parts.WinchEngine[1],
			lamp = parts.WinchLamp[1],
			slots = config.fusesRequired,
			inserted = 0,
			humRadius = 18,
		})
		local gate = { parts.ExitGate[1] }
		for _, iron in parts.GateIron do
			table.insert(gate, iron)
		end
		exitDoors = { door(gate, 12.5) }
	end

	-- 탈출문 바로 바깥: 문이 열리기 전에는 문이 막고, 열린 뒤 이 안에 들어오면 탈출
	local gatePart = parts.ExitGate[1]
	local outward = if gatePart.Position.X - origin.X < 10 then -1 else 1
	local zoneSize = Vector3.new(8, 10, gatePart.Size.Z)
	local floorY = gatePart.Position.Y - gatePart.Size.Y / 2
	local center = Vector3.new(gatePart.Position.X + outward * 4.6, floorY, gatePart.Position.Z)
	local dark = Color3.fromRGB(8, 8, 8)
	block(
		"FloorExit",
		Vector3.new(12, 1, zoneSize.Z + 4),
		CFrame.new(center + Vector3.new(outward * 1.4, -0.5, 0)),
		dark,
		Enum.Material.Slate,
		built.geometry
	).CollisionGroup =
		"Default"
	block(
		"ExitBack",
		Vector3.new(1, 16, zoneSize.Z + 4),
		CFrame.new(center + Vector3.new(outward * 7, 8, 0)),
		dark,
		Enum.Material.Slate,
		built.geometry
	)
	for side = -1, 1, 2 do
		block(
			"ExitSide",
			Vector3.new(8, 16, 1),
			CFrame.new(center + Vector3.new(outward * 0.6, 8, side * (zoneSize.Z / 2 + 0.5))),
			dark,
			Enum.Material.Slate,
			built.geometry
		)
	end
	local exitZone = block(
		"ExitZone",
		zoneSize,
		CFrame.new(center + Vector3.new(0, 5, 0)),
		Color3.new(1, 1, 1),
		Enum.Material.SmoothPlastic,
		built.folder
	)
	exitZone.Transparency = 1
	exitZone.CanCollide = false
	exitZone.CanQuery = false
	local light = Instance.new("PointLight")
	light.Range = 24
	light.Brightness = 0
	light.Color = LAMP_ON
	light.Parent = exitZone

	built.folder.Parent = workspace:FindFirstChild("Maps")
	return {
		key = key,
		config = config,
		folder = built.folder,
		geometry = built.geometry,
		-- 문 쪽이 아니라 맵 안쪽을 보고 시작한다
		spawn = CFrame.lookAt(
			origin + data.spawn + Vector3.new(0, 4, 0),
			origin + data.monsterSpawns[1] + Vector3.new(0, 4, 0)
		),
		monsterSpawns = moveAll(origin, data.monsterSpawns),
		fuseSpots = moveAll(origin, data.fuseSpots),
		patrol = moveAll(origin, data.patrol),
		patrolLate = moveAll(origin, data.patrolLate),
		safeZones = safeZones,
		corn = parts.CornHedge or {},
		stations = stations,
		breaker = if parts.Breaker then parts.Breaker[1] else nil,
		breakerLamp = if parts.BreakerLamp then parts.BreakerLamp[1] else nil,
		innerDoors = innerDoors,
		exitDoors = exitDoors,
		exitZone = exitZone,
	}
end

local patrolCounts: { [string]: number } = {}

-- 문을 seconds 초 동안 위로 연다. 다 열린 뒤에 지나갈 수 있다
function WorldService.openDoor(target: Door, seconds: number)
	for i, part in target.parts do
		local open = target.closed[i] + Vector3.new(0, target.lift, 0)
		TweenService:Create(part, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { CFrame = open }):Play()
	end
end

function WorldService.setStation(station: Station, inserted: number)
	station.inserted = inserted
	local running = inserted >= station.slots
	station.lamp.Color = if running then LAMP_ON else LAMP_OFF
	if running then
		station.panel:SetAttribute("NoiseMaskRadius", station.humRadius)
		CollectionService:AddTag(station.panel, "GeneratorHum")
	else
		CollectionService:RemoveTag(station.panel, "GeneratorHum")
	end
end

function WorldService.setBreaker(map: MapInfo, on: boolean)
	if map.breakerLamp then
		map.breakerLamp.Color = if on then LAMP_ON else LAMP_OFF
	end
end

function WorldService.setExitLight(map: MapInfo, on: boolean)
	local light = map.exitZone:FindFirstChildOfClass("PointLight")
	if light then
		light.Brightness = if on then 2 else 0
	end
end

function WorldService.addLatePatrol(map: MapInfo)
	for _, point in map.patrolLate do
		table.insert(map.patrol, point)
	end
end

-- 판이 시작되거나 끝날 때 문·장치·순찰 지점을 처음 상태로
function WorldService.resetMap(map: MapInfo)
	for _, list in { map.innerDoors, map.exitDoors } do
		for _, item in list do
			for i, part in item.parts do
				-- 진행 중인 문 열림을 덮어써서 멈춘다
				TweenService:Create(part, TweenInfo.new(0), { CFrame = item.closed[i] }):Play()
			end
		end
	end
	for _, station in map.stations do
		WorldService.setStation(station, 0)
	end
	WorldService.setBreaker(map, false)
	WorldService.setExitLight(map, false)
	local count = patrolCounts[map.key]
	while #map.patrol > count do
		table.remove(map.patrol)
	end
end

local function buildLobby()
	local folder = Instance.new("Folder")
	folder.Name = "Lobby"
	folder.Parent = workspace
	block(
		"LobbyFloor",
		Vector3.new(70, 2, 70),
		CFrame.new(0, -1, 0),
		Color3.fromRGB(34, 30, 30),
		Enum.Material.Concrete,
		folder
	)
	for i = 0, 3 do
		local angle = math.rad(i * 90)
		block(
			"LobbyWall",
			Vector3.new(70, 24, 2),
			CFrame.Angles(0, angle, 0) * CFrame.new(0, 12, -36),
			Color3.fromRGB(46, 36, 34),
			Enum.Material.Brick,
			folder
		)
	end
	block(
		"LobbyCeiling",
		Vector3.new(74, 2, 74),
		CFrame.new(0, 25, 0),
		Color3.fromRGB(20, 18, 18),
		Enum.Material.Concrete,
		folder
	)
	local lamp = block(
		"LobbyLamp",
		Vector3.new(4, 0.5, 4),
		CFrame.new(0, 23.5, 0),
		Color3.fromRGB(30, 30, 30),
		Enum.Material.Metal,
		folder
	)
	local light = Instance.new("PointLight")
	light.Range = 60
	light.Brightness = 1.4
	light.Color = Color3.fromRGB(255, 190, 150)
	light.Parent = lamp

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "LobbySpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(10, 1, 10)
	spawn.CFrame = CFrame.new(0, 0.5, 0)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Duration = 0
	spawn.Neutral = true
	spawn.Parent = folder
	lobbySpawn = CFrame.new(0, 4, 0)
end

function WorldService.getMap(key: string): MapInfo
	return maps[key]
end

function WorldService.lobbySpawn(): CFrame
	return lobbySpawn
end

-- 판마다 맵 분위기 적용 (nil 이면 로비)
function WorldService.applyLighting(config: Maps.MapConfig?)
	local outdoor = config and config.outdoor
	Lighting.ClockTime = 0
	Lighting.GeographicLatitude = if outdoor then outdoor.latitude else 41.7
	Lighting.Brightness = if outdoor then outdoor.moonlight else 0
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = if outdoor then 0.25 else 0
	Lighting.EnvironmentSpecularScale = 0.3
	Lighting.OutdoorAmbient = if outdoor then outdoor.ambient else Color3.new(0, 0, 0)
	-- 밤에는 Atmosphere 가 새까맣게 보여서 Fog 로 먼 곳을 가린다
	Lighting.FogColor = if outdoor then outdoor.fogColor else Color3.fromRGB(6, 4, 4)
	Lighting.ExposureCompensation = if config then 1 else 0
	if config then
		Lighting.Ambient = config.ambient
		Lighting.FogStart = 10
		Lighting.FogEnd = config.fogEnd
	else
		Lighting.Ambient = Color3.fromRGB(60, 48, 46)
		Lighting.FogStart = 40
		Lighting.FogEnd = 200
	end
end

function WorldService.init()
	PhysicsService:RegisterCollisionGroup(MonsterModel.WORLD_GROUP)
	PhysicsService:RegisterCollisionGroup(MonsterModel.BODY_GROUP)
	PhysicsService:CollisionGroupSetCollidable(MonsterModel.BODY_GROUP, "Default", false)
	PhysicsService:CollisionGroupSetCollidable(MonsterModel.BODY_GROUP, MonsterModel.BODY_GROUP, false)
	-- 옥수수는 플레이어만 막는다: AI 괴물은 몸(ROOT)도 원기둥도 그대로 헤치고 지나간다
	PhysicsService:RegisterCollisionGroup(MapBuilder.CORN_GROUP)
	PhysicsService:RegisterCollisionGroup(MonsterModel.ROOT_GROUP)
	PhysicsService:CollisionGroupSetCollidable(MapBuilder.CORN_GROUP, MonsterModel.BODY_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(MapBuilder.CORN_GROUP, MonsterModel.ROOT_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(MonsterModel.BODY_GROUP, MonsterModel.ROOT_GROUP, false)
	local mapsFolder = Instance.new("Folder")
	mapsFolder.Name = "Maps"
	mapsFolder.Parent = workspace
	buildLobby()
	for key in Maps.List do
		maps[key] = buildMap(key)
		patrolCounts[key] = #maps[key].patrol
	end
	WorldService.applyLighting(nil)
end

return WorldService
