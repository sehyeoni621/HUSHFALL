--!strict
-- 맵 2종. 구조는 server/MapData 에 있고, 여기에는 난이도 수치만 둔다
export type Outdoor = {
	moonlight: number,
	latitude: number, -- 달의 방향
	ambient: Color3,
	fogColor: Color3,
}

export type MapConfig = {
	key: string,
	name: string,
	difficulty: string,
	description: string,
	order: number,
	fusesRequired: number, -- 탈출 모드: 발전기에 넣어야 할 퓨즈 수
	fusesSpawned: number,
	roundTime: number, -- 탈출 제한 시간(초)
	monsterSpeedMultiplier: number,
	hearingMultiplier: number, -- 괴물이 소리를 듣는 거리 배율
	monsterCount: number,
	ambient: Color3, -- 실내 조명
	fogEnd: number,
	flickerChance: number, -- 초당 전등이 깜빡일 확률
	sightRange: number, -- 괴물이 앞을 보는 거리 (0 이면 소리만 듣는다)
	outdoor: Outdoor?, -- 야외 맵의 달빛과 안개
}

local Maps = {}

Maps.List = {
	Factory = {
		key = "Factory",
		name = "Abandoned Factory",
		difficulty = "Normal",
		description = "Roaring generators, tight warehouse aisles and a tunnel out.",
		order = 1,
		fusesRequired = 3, -- 발전기 3대에 하나씩
		fusesSpawned = 5,
		roundTime = 720,
		monsterSpeedMultiplier = 1,
		hearingMultiplier = 1,
		monsterCount = 1,
		ambient = Color3.fromRGB(46, 38, 42),
		fogEnd = 170,
		flickerChance = 0.1,
		sightRange = 0,
	},
	Farm = {
		key = "Farm",
		name = "Abandoned Farm",
		difficulty = "Hard",
		description = "Tall corn and an old barn. Wide open, but you can't see far.",
		order = 2,
		fusesRequired = 3, -- 권양기 1대에 3개
		fusesSpawned = 5,
		roundTime = 720,
		monsterSpeedMultiplier = 1,
		hearingMultiplier = 1.2,
		monsterCount = 1,
		ambient = Color3.fromRGB(44, 46, 60),
		fogEnd = 230,
		flickerChance = 0.1,
		sightRange = 50,
		outdoor = {
			moonlight = 3,
			latitude = 40,
			ambient = Color3.fromRGB(70, 80, 112),
			fogColor = Color3.fromRGB(30, 34, 52),
		},
	},
} :: { [string]: MapConfig }

Maps.MODES = {
	Escape = {
		name = "Escape",
		description = "Work together. Find fuses, power the gate, get out. Make no sound.",
	},
	Tag = {
		name = "Hollow Tag",
		description = "One random player becomes the Hollowmaw. It is blind and hunts by sound.",
	},
} :: { [string]: { name: string, description: string } }

return Maps
