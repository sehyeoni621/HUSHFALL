--!strict
-- 맵 2종. 구조는 WorldService 가 코드로 생성하고, 여기에는 난이도 수치만 둔다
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
}

local Maps = {}

Maps.List = {
	Mill = {
		key = "Mill",
		name = "Rustmill Works",
		difficulty = "Normal",
		description = "An abandoned steel mill. Wide halls, hiding crates, steady rain on the roof.",
		order = 1,
		fusesRequired = 3,
		fusesSpawned = 5,
		roundTime = 600,
		monsterSpeedMultiplier = 1,
		hearingMultiplier = 1,
		monsterCount = 1,
		ambient = Color3.fromRGB(28, 22, 22),
		fogEnd = 140,
		flickerChance = 0.08,
	},
	Ward = {
		key = "Ward",
		name = "Ward 9",
		difficulty = "Hard",
		description = "A flooded hospital basement. Narrow corridors, metal floors, almost no light.",
		order = 2,
		fusesRequired = 5,
		fusesSpawned = 6,
		roundTime = 540,
		monsterSpeedMultiplier = 1.15,
		hearingMultiplier = 1.35,
		monsterCount = 2,
		ambient = Color3.fromRGB(14, 10, 12),
		fogEnd = 70,
		flickerChance = 0.18,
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
