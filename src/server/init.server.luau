--!strict
-- 서버 진입점: 순서 중요 (맵 → 결제 → 소음 → 괴물·술래잡기 → 판 진행 → 데이터 로드는 마지막)
local DataService = require(script.Services.DataService)
local MonetizationService = require(script.Services.MonetizationService)
local MonsterService = require(script.Services.MonsterService)
local NoiseService = require(script.Services.NoiseService)
local RoundService = require(script.Services.RoundService)
local TagService = require(script.Services.TagService)
local WorldService = require(script.Services.WorldService)

WorldService.init()
MonetizationService.init()
NoiseService.init()
MonsterService.init()
TagService.init()
RoundService.init()
DataService.init() -- 플레이어 로드는 Remote·콜백이 다 준비된 뒤에

print("[Server] HUSHFALL 초기화 완료")
