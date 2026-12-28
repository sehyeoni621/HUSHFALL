--!strict
-- 로비와 맵 2종을 코드로 생성 (Studio 에서 따로 만들 것 없음)
-- 맵은 글자 격자로 정의: 한 칸 = CELL 스터드
--   # 벽   . 바닥   S 플레이어 시작   M 괴물 시작   F 퓨즈 후보   G 발전기   E 탈출문
--   (E 는 맨 아랫줄 가장자리에 둘 것: 문 바로 위 칸이 바닥이어야 함)
--   L 천장 전등   C 나무 상자   B 병상   D 금속 바닥(소리 1.5배)   W 물웅덩이(소리 1.3배)
--   R 비 새는 구역(소리 절반)
local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maps = require(ReplicatedStorage.Shared.Config.Maps)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)

export type MapInfo = {
	key: string,
	config: Maps.MapConfig,
	folder: Folder,
	spawn: CFrame,
	monsterSpawns: { Vector3 },
	fuseSpots: { Vector3 },
	patrol: { Vector3 },
	generator: BasePart,
	gate: BasePart,
	exitZone: BasePart,
	floorY: number,
}

local WorldService = {}

local CELL = 12
-- 벽을 칸보다 얇게 만들어 복도와 문을 넓힌다: 한 칸 복도의 실제 폭 = CELL + WALL_INSET * 2
local WALL_INSET = 2.5
local OPENING = CELL + WALL_INSET * 2
local WALL_THICK = CELL - WALL_INSET * 2

local LAYOUTS = {
	Mill = {
		origin = Vector3.new(1000, 0, 0),
		height = 22,
		grid = [[
######################
#S...#.....F....#....#
#....#..C.......#.F..#
#.L..#....L..C..#..L.#
#...............M....#
##.###...######.##.###
#F...#...#RRRR#......#
#..C.....#RRRR#..C...#
#.L......#RLRR#...L..#
#....#...#RRRR#......#
##.######.....###.####
#.........L........M.#
#.F..C...####........#
#....L...#G..#..C.F.L#
#........#...........#
#############E########]],
		floorColor = Color3.fromRGB(46, 42, 40),
		floorMaterial = Enum.Material.Concrete,
		wallColor = Color3.fromRGB(58, 44, 40),
		wallMaterial = Enum.Material.Brick,
		lightColor = Color3.fromRGB(255, 120, 90),
	},
	Ward = {
		origin = Vector3.new(2000, 0, 0),
		height = 16,
		grid = [[
##########################
#S..#.....#DDDDD#....F#..#
#...#.F.L.#D#D#D#.L...#..#
#.L.......#DDLDD#.....D..#
#...#.....#D#D#D#.....#.F#
##D######D###D######D##D##
#DDDD#WWWW#.......#DDDDDD#
#D#FD#WLWW#.B.B.B.#D#M#DD#
#DDLD#WWWW#.......#DD.LDD#
#D#D###D###.B.L.B.#D#D#DF#
#DDDDDDDDDD.......DDDDDDD#
######D######D########D###
#F...L#.....#M..#G..#....#
#.....D..B..D...D...#..L.#
#..B..#..L..#.F.#...D....#
####################E#####]],
		floorColor = Color3.fromRGB(62, 66, 64),
		floorMaterial = Enum.Material.Slate,
		wallColor = Color3.fromRGB(74, 80, 76),
		wallMaterial = Enum.Material.Plaster,
		lightColor = Color3.fromRGB(150, 220, 200),
	},
} :: { [string]: any }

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

local function splitRows(grid: string): { string }
	local rows = {}
	for line in string.gmatch(grid, "[^\n]+") do
		table.insert(rows, line)
	end
	return rows
end

-- 같은 줄에서 이어지는 칸을 하나의 파트로 합쳐 파트 수를 줄임
local function forRuns(
	rows: { string },
	match: (string) -> boolean,
	callback: (y: number, x0: number, x1: number) -> ()
)
	for y, row in rows do
		local start: number? = nil
		for x = 1, #row + 1 do
			local char = string.sub(row, x, x)
			local hit = x <= #row and match(char)
			if hit and not start then
				start = x
			elseif not hit and start then
				callback(y, start, x - 1)
				start = nil
			end
		end
	end
end

local function cellCenter(origin: Vector3, x: number, y: number, height: number): Vector3
	return origin + Vector3.new((x - 1) * CELL + CELL / 2, height, (y - 1) * CELL + CELL / 2)
end

local function isWall(rows: { string }, x: number, y: number): boolean
	local row = rows[y]
	return row ~= nil and string.sub(row, x, x) == "#"
end

-- 옆 칸이 벽이면 그 벽에 딱 붙인다 (괴물이 못 들어가는 틈에 숨는 것 방지)
local function snapToWalls(rows: { string }, x: number, y: number, size: Vector3): Vector3
	local gap = CELL / 2 + WALL_INSET
	local dx = if isWall(rows, x - 1, y) then size.X / 2 - gap elseif isWall(rows, x + 1, y) then gap - size.X / 2 else 0
	local dz = if isWall(rows, x, y - 1) then size.Z / 2 - gap elseif isWall(rows, x, y + 1) then gap - size.Z / 2 else 0
	return Vector3.new(dx, 0, dz)
end

local function addRain(zone: BasePart)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(160, 170, 190))
	emitter.LightEmission = 0
	emitter.Size = NumberSequence.new(0.08)
	emitter.Transparency = NumberSequence.new(0.4)
	emitter.Lifetime = NumberRange.new(0.6, 0.9)
	emitter.Rate = 60
	emitter.Speed = NumberRange.new(30, 40)
	emitter.EmissionDirection = Enum.NormalId.Bottom
	emitter.Parent = zone
end

local function buildMap(key: string): MapInfo
	local layout = (LAYOUTS :: any)[key]
	local config = Maps.List[key]
	local origin: Vector3 = layout.origin
	local height: number = layout.height
	local rows = splitRows(layout.grid)
	local width = #rows[1]
	local depth = #rows

	local folder = Instance.new("Folder")
	folder.Name = key
	folder.Parent = workspace:FindFirstChild("Maps")

	local fullSize = Vector3.new(width * CELL, 0, depth * CELL)
	local center = origin + fullSize / 2
	block(
		"Floor",
		Vector3.new(fullSize.X, 2, fullSize.Z),
		CFrame.new(center.X, origin.Y - 1, center.Z),
		layout.floorColor,
		layout.floorMaterial,
		folder
	)
	local ceiling = block(
		"Ceiling",
		Vector3.new(fullSize.X, 2, fullSize.Z),
		CFrame.new(center.X, origin.Y + height + 1, center.Z),
		Color3.fromRGB(20, 18, 18),
		Enum.Material.Concrete,
		folder
	)
	ceiling.CastShadow = true

	-- 벽
	forRuns(rows, function(c)
		return c == "#"
	end, function(y, x0, x1)
		local a = cellCenter(origin, x0, y, height / 2)
		local b = cellCenter(origin, x1, y, height / 2)
		block(
			"Wall",
			Vector3.new((x1 - x0) * CELL + WALL_THICK, height, WALL_THICK),
			CFrame.new((a + b) / 2),
			layout.wallColor,
			layout.wallMaterial,
			folder
		)
	end)
	-- 위아래로 이어진 벽 사이의 틈을 메운다
	local links = {}
	for y = 1, depth - 1 do
		local line = {}
		for x = 1, width do
			local both = isWall(rows, x, y) and isWall(rows, x, y + 1)
			table.insert(line, if both then "#" else ".")
		end
		table.insert(links, table.concat(line))
	end
	forRuns(links, function(c)
		return c == "#"
	end, function(y, x0, x1)
		local a = cellCenter(origin, x0, y, height / 2)
		local b = cellCenter(origin, x1, y, height / 2)
		block(
			"Wall",
			Vector3.new((x1 - x0) * CELL + WALL_THICK, height, WALL_INSET * 2),
			CFrame.new((a + b) / 2 + Vector3.new(0, 0, CELL / 2)),
			layout.wallColor,
			layout.wallMaterial,
			folder
		)
	end)

	-- 특수 바닥 (소리 배율은 NoiseService 가 바닥 재질로 판단)
	forRuns(rows, function(c)
		return c == "D"
	end, function(y, x0, x1)
		local a = cellCenter(origin, x0, y, 0.1)
		local b = cellCenter(origin, x1, y, 0.1)
		block(
			"MetalFloor",
			Vector3.new((x1 - x0 + 1) * CELL, 0.2, CELL),
			CFrame.new((a + b) / 2),
			Color3.fromRGB(70, 74, 78),
			Enum.Material.DiamondPlate,
			folder
		)
	end)
	-- 벽을 얇게 깎아 드러난 가장자리에도 금속 바닥을 깐다 (조용히 걷는 샛길이 생기지 않게)
	for y = 1, depth do
		for x = 1, width do
			if not isWall(rows, x, y) then
				continue
			end
			for sx = -1, 1, 2 do
				for sy = -1, 1, 2 do
					local near = { { x + sx, y }, { x, y + sy }, { x + sx, y + sy } }
					for _, cell in near do
						if string.sub(rows[cell[2]] or "", cell[1], cell[1]) == "D" then
							block(
								"MetalFloor",
								Vector3.new(CELL / 2, 0.2, CELL / 2),
								CFrame.new(cellCenter(origin, x, y, 0.1) + Vector3.new(sx, 0, sy) * CELL / 4),
								Color3.fromRGB(70, 74, 78),
								Enum.Material.DiamondPlate,
								folder
							)
							break
						end
					end
				end
			end
		end
	end
	forRuns(rows, function(c)
		return c == "W"
	end, function(y, x0, x1)
		local a = cellCenter(origin, x0, y, 0.15)
		local b = cellCenter(origin, x1, y, 0.15)
		local water = block(
			"Puddle",
			Vector3.new((x1 - x0 + 1) * CELL, 0.3, CELL),
			CFrame.new((a + b) / 2),
			Color3.fromRGB(30, 46, 48),
			Enum.Material.Glass,
			folder
		)
		water.Transparency = 0.3
		water.Reflectance = 0.25
		water:SetAttribute("NoiseMultiplier", 1.3)
	end)
	forRuns(rows, function(c)
		return c == "R"
	end, function(y, x0, x1)
		local a = cellCenter(origin, x0, y, height / 2)
		local b = cellCenter(origin, x1, y, height / 2)
		local zone = block(
			"RainZone",
			Vector3.new((x1 - x0 + 1) * CELL, height, CELL),
			CFrame.new((a + b) / 2),
			Color3.new(),
			Enum.Material.SmoothPlastic,
			folder
		)
		zone.Transparency = 1
		zone.CanCollide = false
		zone.CanTouch = false
		CollectionService:AddTag(zone, "NoiseMask")
		addRain(zone)
	end)

	local info: MapInfo = {
		key = key,
		config = config,
		folder = folder,
		spawn = CFrame.new(origin),
		monsterSpawns = {},
		fuseSpots = {},
		patrol = {},
		generator = nil :: any,
		gate = nil :: any,
		exitZone = nil :: any,
		floorY = origin.Y,
	}

	for y, row in rows do
		for x = 1, width do
			local c = string.sub(row, x, x)
			if c == "#" then
				continue
			end
			local floorPos = cellCenter(origin, x, y, 0)
			if (x + y) % 2 == 0 then
				table.insert(info.patrol, floorPos)
			end
			if c == "S" then
				info.spawn = CFrame.new(floorPos + Vector3.new(0, 4, 0))
			elseif c == "M" then
				table.insert(info.monsterSpawns, floorPos)
			elseif c == "F" then
				table.insert(info.fuseSpots, floorPos)
			elseif c == "L" then
				local fixture = block(
					"Lamp",
					Vector3.new(3, 0.4, 1.2),
					CFrame.new(floorPos + Vector3.new(0, height - 0.3, 0)),
					Color3.fromRGB(30, 30, 30),
					Enum.Material.Metal,
					folder
				)
				local light = Instance.new("PointLight")
				light.Range = 28
				light.Brightness = 1.1
				light.Color = layout.lightColor
				light.Shadows = true
				light.Parent = fixture
				fixture:SetAttribute("FlickerChance", config.flickerChance)
				CollectionService:AddTag(fixture, "FlickerLight")
			elseif c == "C" then
				local crate = block(
					"Crate",
					Vector3.new(6, 6, 6),
					CFrame.new(floorPos + Vector3.new(0, 3, 0)) * CFrame.Angles(0, math.rad((x * 37) % 30), 0),
					Color3.fromRGB(86, 62, 42),
					Enum.Material.WoodPlanks,
					folder
				)
				crate.CastShadow = true
				local crate2 = crate:Clone()
				crate2.Size = Vector3.new(4, 4, 4)
				crate2.CFrame = crate.CFrame * CFrame.new(4.5, -1, 2)
				crate2.Parent = folder
			elseif c == "B" then
				-- 침대는 낮아서 괴물이 타고 넘는다 (침대와 벽 사이가 안전지대가 되지 않게)
				local bed = block(
					"Bed",
					Vector3.new(4, 2.2, 8),
					CFrame.new(floorPos + Vector3.new(0, 1.6, 0)),
					Color3.fromRGB(150, 150, 140),
					Enum.Material.Fabric,
					folder
				)
				bed.CollisionGroup = "Default"
				local frame = block(
					"BedFrame",
					Vector3.new(4.2, 0.4, 8.2),
					bed.CFrame * CFrame.new(0, -1.3, 0),
					Color3.fromRGB(60, 62, 64),
					Enum.Material.Metal,
					folder
				)
				frame.CollisionGroup = "Default"
			elseif c == "G" then
				local size = Vector3.new(7, 5, 4)
				local generator = block(
					"Generator",
					size,
					CFrame.new(floorPos + Vector3.new(0, 2.5, 0) + snapToWalls(rows, x, y, size)),
					Color3.fromRGB(60, 58, 40),
					Enum.Material.Metal,
					folder
				)
				generator:SetAttribute("NoiseMaskRadius", 18)
				CollectionService:AddTag(generator, "GeneratorHum")
				info.generator = generator
			elseif c == "E" then
				local gate = block(
					"ExitGate",
					Vector3.new(OPENING, height, 1.5),
					CFrame.new(floorPos + Vector3.new(0, height / 2, -WALL_THICK / 2 + 0.75)),
					Color3.fromRGB(40, 36, 34),
					Enum.Material.CorrodedMetal,
					folder
				)
				info.gate = gate
				-- 탈출문은 맵 가장자리 칸: 바깥쪽은 막아 둔다 (문으로만 들어올 수 있음)
				block(
					"ExitBackWall",
					Vector3.new(OPENING, height, 2),
					CFrame.new(floorPos + Vector3.new(0, height / 2, WALL_THICK / 2 - 1)),
					layout.wallColor,
					layout.wallMaterial,
					folder
				)
				local exitZone = block(
					"ExitZone",
					Vector3.new(OPENING - 2, 8, WALL_THICK - 3),
					CFrame.new(floorPos + Vector3.new(0, 4, 0)),
					Color3.fromRGB(255, 255, 255),
					Enum.Material.Neon,
					folder
				)
				exitZone.Transparency = 1
				exitZone.CanCollide = false
				local light = Instance.new("PointLight")
				light.Range = 18
				light.Brightness = 0
				light.Color = Color3.fromRGB(200, 230, 255)
				light.Parent = exitZone
				info.exitZone = exitZone
			end
		end
	end

	assert(info.generator and info.gate and info.exitZone, `맵 {key}: G/E 칸이 필요합니다`)
	return info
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
	Lighting.ClockTime = 0
	Lighting.Brightness = 0
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = 0
	Lighting.EnvironmentSpecularScale = 0.3
	Lighting.OutdoorAmbient = Color3.new(0, 0, 0)
	Lighting.FogColor = Color3.fromRGB(6, 4, 4)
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
	local mapsFolder = Instance.new("Folder")
	mapsFolder.Name = "Maps"
	mapsFolder.Parent = workspace
	buildLobby()
	for key in LAYOUTS do
		maps[key] = buildMap(key)
	end
	WorldService.applyLighting(nil)
end

return WorldService
