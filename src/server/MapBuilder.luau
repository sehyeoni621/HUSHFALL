--!strict
-- MapData 의 배치 데이터로 맵을 만든다. 좌표는 스터드, x 동쪽 · z 남쪽 · y 위
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Maps = require(ReplicatedStorage.Shared.Config.Maps)
local MonsterModel = require(ReplicatedStorage.Shared.MonsterModel)

-- 배치 데이터의 밝기는 설계도 기준이라 게임 안에서 보이도록 키운다
local LIGHT_SCALE = 3

export type LightData = { position: Vector3, color: Color3, brightness: number, range: number, flicker: boolean }
export type MapData = {
	parts: string,
	lights: { LightData },
	spawn: Vector3,
	monsterSpawns: { Vector3 },
	fuseSpots: { Vector3 },
	patrol: { Vector3 },
	patrolLate: { Vector3 },
	safeZones: { { Vector3 } },
	masks: { { position: Vector3, radius: number } },
}

export type Built = {
	folder: Folder,
	geometry: Folder,
	parts: { [string]: { BasePart } }, -- 이름 → 파트들
}

local MapBuilder = {}

MapBuilder.CORN_GROUP = "Corn"
MapBuilder.CORN_LABEL = "Corn"

-- 괴물 몸통 원기둥은 바닥보다 1스터드쯤 위에 떠 있어서, 비탈길에서는 바닥·경사로에 걸린다.
-- 딛고 서는 것들은 원기둥에 막히지 않는 Default 그룹에 둔다 (괴물의 발과 플레이어는 그대로 딛는다)
local WALKABLE = { "Floor", "Ground", "Ramp", "Tread", "Mezz", "Loft", "BarnFloor", "HouseFloor", "MudPath", "Grate" }
local NOT_WALKABLE = { MezzPost = true }
-- 작은 장식은 그림자를 끈다 (휴대폰 성능)
local SHADOW_VOLUME = 12

local SHAPES = {
	b = Enum.PartType.Block,
	c = Enum.PartType.Cylinder,
	s = Enum.PartType.Ball,
}

local function isWalkable(name: string): boolean
	if NOT_WALKABLE[name] then
		return false
	end
	for _, prefix in WALKABLE do
		if string.sub(name, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

-- 부딪히지도 가리지도 않는 옥수수 장식 조각
local function cornPiece(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance)
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = Enum.Material.Grass
	part.Parent = parent
end

local CORN_STEP = 1.9 -- 줄기 간격
local GREEN = Color3.fromRGB(66, 88, 40)
local DRY = Color3.fromRGB(128, 112, 62)

-- 옥수수 벽: 보이지 않는 충돌 상자 하나 + 줄기와 늘어진 잎
local function dressCorn(hedge: BasePart, random: Random, parent: Instance)
	hedge.Transparency = 1
	hedge.CastShadow = false
	local modifier = Instance.new("PathfindingModifier")
	modifier.Label = MapBuilder.CORN_LABEL
	modifier.PassThrough = true
	modifier.Parent = hedge

	local size = hedge.Size
	local alongX = size.X > size.Z
	local length = if alongX then size.X else size.Z
	local thick = if alongX then size.Z else size.X
	-- 속이 비쳐 보이지 않게 하는 어두운 심
	cornPiece(
		"CornCore",
		if alongX
			then Vector3.new(length - 1, size.Y - 3, thick * 0.4)
			else Vector3.new(thick * 0.4, size.Y - 3, length - 1),
		hedge.CFrame * CFrame.new(0, -1.5, 0),
		Color3.fromRGB(28, 38, 18),
		parent
	)
	for i = 0, math.floor(length / CORN_STEP) do
		local along = -length / 2 + 0.4 + i * CORN_STEP
		if along > length / 2 - 0.3 then
			break
		end
		local side = if i % 2 == 0 then 1 else -1
		local across = side * random:NextNumber(0.24, 0.34) * thick
		local height = random:NextNumber(0.88, 1.12) * size.Y
		local color = GREEN:Lerp(DRY, random:NextNumber(0, 0.8))
		local offset = if alongX then Vector3.new(along, 0, across) else Vector3.new(across, 0, along)
		local base = hedge.CFrame
			* CFrame.new(offset + Vector3.new(0, -size.Y / 2, 0))
			* CFrame.Angles(math.rad(random:NextNumber(-4, 4)), 0, math.rad(random:NextNumber(-4, 4)))
		cornPiece("CornStalk", Vector3.new(0.35, height, 0.35), base * CFrame.new(0, height / 2, 0), color, parent)
		-- 잎은 길 쪽으로 늘어진다
		local outward = if alongX then (if side > 0 then 180 else 0) else (if side > 0 then -90 else 90)
		for level = 1, 3 do
			local long = random:NextNumber(3, 4.4)
			local leaf = base
				* CFrame.new(0, height * (0.16 + 0.25 * level) + random:NextNumber(-0.6, 0.6), 0)
				* CFrame.Angles(0, math.rad(outward + random:NextNumber(-75, 75)), 0)
				* CFrame.Angles(math.rad(random:NextNumber(-62, -30)), 0, 0)
				* CFrame.new(0, 0, -long / 2)
			cornPiece("CornLeaf", Vector3.new(random:NextNumber(0.7, 1.1), 0.1, long), leaf, color, parent)
		end
	end
end

function MapBuilder.build(key: string, data: MapData, origin: Vector3, config: Maps.MapConfig): Built
	local folder = Instance.new("Folder")
	folder.Name = key
	local geometry = Instance.new("Folder")
	geometry.Name = "Geometry"
	geometry.Parent = folder
	local decor = Instance.new("Folder")
	decor.Name = "Decor"
	decor.Parent = folder

	local random = Random.new(7)
	local byName: { [string]: { BasePart } } = {}
	for line in string.gmatch(data.parts, "[^\n]+") do
		local f = string.split(line, ",")
		local function n(index: number): number
			return tonumber(f[index]) or 0
		end
		local name = f[1]
		local part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.Shape = SHAPES[f[13]]
		part.Size = Vector3.new(n(2), n(3), n(4))
		part.CFrame = CFrame.new(origin + Vector3.new(n(5), n(6), n(7)))
			* CFrame.Angles(math.rad(n(8)), math.rad(n(9)), math.rad(n(10)))
		part.Color = Color3.fromHex(f[11])
		part.Material = (Enum.Material :: any)[f[12]]
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		local solid = f[14] == "1"
		part.CanCollide = solid
		part.CanTouch = false
		part.CanQuery = solid
		part.CastShadow = part.Size.X * part.Size.Y * part.Size.Z > SHADOW_VOLUME
			and part.Material ~= Enum.Material.Neon
		if f[15] == "Corn" then
			part.CollisionGroup = MapBuilder.CORN_GROUP
			dressCorn(part, random, decor)
		elseif not isWalkable(name) then
			part.CollisionGroup = MonsterModel.WORLD_GROUP
		end
		part.Parent = if solid then geometry else decor
		byName[name] = byName[name] or {}
		table.insert(byName[name], part)
	end

	for _, item in data.lights do
		local holder = Instance.new("Part")
		holder.Name = "LightPoint"
		holder.Anchored = true
		holder.CanCollide = false
		holder.CanTouch = false
		holder.CanQuery = false
		holder.Transparency = 1
		holder.Size = Vector3.one
		holder.Position = origin + item.position
		local light = Instance.new("PointLight")
		light.Color = item.color
		light.Brightness = item.brightness * LIGHT_SCALE
		light.Range = item.range
		light.Shadows = item.range >= 30
		light.Parent = holder
		if item.flicker then
			holder:SetAttribute("FlickerChance", config.flickerChance)
			CollectionService:AddTag(holder, "FlickerLight")
		end
		holder.Parent = decor
	end

	for _, mask in data.masks do
		-- 발전기 소음은 켜진 뒤에만 나므로 WorldService 가 따로 단다
		if key == "Factory" then
			break
		end
		local zone = Instance.new("Part")
		zone.Name = "NoiseMaskZone"
		zone.Anchored = true
		zone.CanCollide = false
		zone.CanTouch = false
		zone.CanQuery = false
		zone.Transparency = 1
		zone.Size = Vector3.new(mask.radius * 2, 40, mask.radius * 2)
		zone.Position = origin + mask.position + Vector3.new(0, 20, 0)
		zone.Parent = decor
		CollectionService:AddTag(zone, "NoiseMask")
	end
	return { folder = folder, geometry = geometry, parts = byName }
end

return MapBuilder
