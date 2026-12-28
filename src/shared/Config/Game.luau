--!strict
-- 게임 전체 수치 (라운드·소음·괴물). 맵별 난이도 배율은 Config/Maps.luau
local Game = {}

Game.MIN_PLAYERS = 1 -- 혼자서도 탈출 모드 테스트 가능. 술래잡기는 TAG_MIN_PLAYERS 이상
Game.TAG_MIN_PLAYERS = 2
Game.INTERMISSION = 20 -- 로비 투표 시간(초)
Game.RESULT_TIME = 8 -- 결과 화면 시간(초)

-- 플레이어 이동 (스터드/초)
Game.WALK_SPEED = 10
Game.CROUCH_SPEED = 5
Game.SPRINT_SPEED = 18

-- 소음: 서버가 플레이어의 실제 이동 속도로 계산 (클라이언트가 보낸 값은 쓰지 않음)
-- loudness 1 = 1스터드 거리에서 들림. 괴물은 거리 <= loudness × 맵 hearing 배율이면 들음
Game.Noise = {
	crouch = 8,
	walk = 25,
	sprint = 70,
	land = 40, -- 점프 착지
	door = 60,
	pickup = 18,
	flashlight = 15, -- 손전등 켜고 끌 때 '딸깍'
	bottle = 80, -- 유인 병이 떨어진 자리
	machineStart = 140, -- 발전기·권양기가 켜지는 순간
	metalMultiplier = 1.5, -- 금속 바닥(Material.DiamondPlate)
}
Game.SILENT_STEPS_MULTIPLIER = 0.8 -- 게임패스 "Silent Steps" (발소리만, 상한 있음)
Game.MASK_MULTIPLIER = 0.5 -- 비·발전기 소리 구역(NoiseMask 태그) 안에서는 소음 절반

-- 탈출 임무 (초)
Game.Mission = {
	innerDoorTime = 3, -- 공장 지하 셔터가 올라가는 시간
	breakerHold = 4, -- 펌프실 차단기를 누르고 있어야 하는 시간
	exitDoorTime = 3,
	winchTime = 25, -- 농장 권양기가 탈출문을 여는 시간
}

-- 괴물이 못 들어오는 틈에 오래 숨는 것 방지
Game.HideLimit = {
	time = 12, -- 이만큼 머물면 들킨다
	every = 6, -- 그 뒤로 소리가 나는 간격
	loudness = 60,
	reach = 20, -- 들킨 동안 괴물 공격 거리에 더해지는 값
}

-- 유인 병
Game.START_BOTTLES = 1
Game.BOTTLE_MAX_RANGE = 70
Game.BOTTLE_COOLDOWN = 2

-- 괴물 AI (맵 배율 적용 전 기본값)
Game.Monster = {
	wanderSpeed = 8,
	searchSpeed = 12,
	chaseSpeed = 22,
	listenTime = 2, -- 감지하면 멈춰서 귀 기울이는 시간
	searchTime = 6, -- 마지막 소리 위치 주변을 살피는 시간
	attackRange = 9, -- 몸 한가운데서 잰 거리 (구석에 붙은 플레이어에게도 닿게)
	attackWarn = 0.4, -- 공격 직전 경고 동작
	attackCooldown = 2,
	loseInterest = 8, -- 추격 중 이만큼 소리가 없으면 수색으로
	cornSpeed = 0.6, -- 옥수수를 헤치고 갈 때 속도 배율
	-- 시각: 맵 설정의 sightRange 가 0 보다 클 때만 쓴다
	sightAngle = 90,
	sightCrouch = 0.6, -- 웅크리면 보이는 거리 배율
	sightEvery = 0.7, -- 눈에 띈 뒤 다시 확인하는 간격 (처음 띄었을 때 숨을 틈)
}

-- 술래잡기 모드
Game.Tag = {
	roundTime = 240, -- 생존자가 이 시간 버티면 승리
	monsterSpeed = 21,
	monsterBlindTime = 10, -- 시작 후 괴물이 못 움직이는 시간(생존자 숨을 시간)
	pingTime = 1.6, -- 괴물 플레이어 화면에 소리 표시가 남는 시간
	catchRange = 9,
	catchCooldown = 1.5, -- 잡아먹는 장면이 끝난 뒤부터
}

-- 잡아먹히는 장면 (서버가 잡힘을 정하고, 화면 연출은 클라이언트가 한다)
Game.CatchScene = {
	length = 3, -- 이 시간이 지나면 로비로 이동·부활
	snap = 2.05, -- 갈라진 얼굴이 닫히는 순간
}

-- 보상 (판이 끝날 때 서버에서 지급)
Game.Reward = {
	escape = 60,
	survive = 20, -- 탈출 실패했지만 끝까지 살아남음 / 술래잡기 생존
	fuse = 10,
	tagMonsterPerCatch = 15,
}

return Game
