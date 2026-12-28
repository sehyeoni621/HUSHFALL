--!strict
-- 효과음 ID 한 곳에서 관리 (0 이면 재생 안 함)
-- Creator Store 에서 Roblox 공식·라이선스 효과음만 골라 ID 를 넣으세요. 영화·다른 게임 소리 금지
return {
	Heartbeat = 0,
	ChaseSting = 0,
	MonsterClick = 0, -- 공격 직전 '딸깍'
	MonsterSeam = 0, -- 1단계: 솔기 벌어지는 젖은 소리
	MonsterCrack = 0, -- 2단계: 뼈 꺾이는 소리
	MonsterRoar = 0, -- 3단계: 낮은 공명음
	MonsterStep = 0,
	Rain = 0,
	Drip = 0,
	GeneratorHum = 0,
	FusePickup = 0,
	FuseInsert = 0,
	GateOpen = 0,
	Bottle = 0,
	Flashlight = 0,
	CatchOpen = 9125470318, -- 잡아먹기 직전 으르렁 (Pro Sound Effects)
	Caught = 9113542694, -- 얼굴이 닫히는 소리 (Pro Sound Effects)
} :: { [string]: number }
