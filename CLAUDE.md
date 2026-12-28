# HUSHFALL (로블록스 세 번째 게임, 가제)

## 목표
로블록스 게임을 개발·출시하고 게임패스 / 개발자 상품 / Premium Payouts 로 수익을 창출한다.

## 응답·작업 규칙
- 항상 한국어로 응답
- 요청한 범위만 수정, 불필요한 리팩토링 금지
- git commit 은 명시적으로 요청할 때만

## 기술 스택
- 언어: Luau (`--!strict` 권장)
- 동기화: Rojo 7 (`default.project.json`)
- 툴체인: Rokit (`rokit.toml`) — rojo, wally, selene, stylua
- 패키지: Wally (`wally.toml`, 설치 결과 `Packages/` 는 git 제외)
- 린트/포맷: selene, StyLua (CI 에서 검사)

## 폴더 구조
- `src/server` → ServerScriptService.Server (서버 전용, 데이터·결제 처리)
- `src/client` → StarterPlayerScripts.Client (UI·입력)
- `src/shared` → ReplicatedStorage.Shared (설정·공용 모듈)
- `docs/` 기획·수익화 문서

## 코딩 규칙
- 서비스는 `Services/XxxService.luau`, 클라 컨트롤러는 `Controllers/XxxController.luau`, `init()` 함수로 시작
- 클라이언트 입력은 절대 신뢰하지 말 것: 재화·지급 로직은 서버에서만
- 개발자 상품은 `ProcessReceipt` 에서 지급+저장 성공 후에만 `PurchaseGranted` 반환
- DataStore 호출은 pcall + 재시도
- 상품 ID 는 `src/shared/Config/Monetization.luau` 한 곳에서 관리

## 자주 쓰는 명령
- `rokit install` 툴 설치
- `rojo serve` Studio 와 실시간 동기화 (Studio 의 Rojo 플러그인에서 Connect)
- `rojo build -o build.rbxl` 플레이스 파일 빌드
- `wally install` 패키지 설치
- `stylua src` / `selene src` 포맷·린트

## 저장소 / 백업
- 코드: GitHub `sehyeoni621/hushfall`
- 에셋·기획·빌드 백업: Google Drive `Roblox` 폴더의 HUSHFALL 하위 폴더

## 게임 개요
- 디자인 시트: https://claude.ai/artifact/5h7YLPqjpfZoxcugGDnzW7 / 설계서: https://claude.ai/artifact/JzRHiWfnbeJQYF9Gu611Kb
- 소리로만 사냥하는 눈먼 괴물 할로우모(Hollowmaw)를 피해 탈출하는 1~8인 공포 게임
- 플레이어에게 보이는 글은 전부 `src/shared/Locale.luau` 에 한국어·영어를 함께 추가 (서버는 글 대신 항목 이름을 보냄, ProximityPrompt 는 ActionKey·ObjectKey 속성)
- 모드: 탈출(Escape, AI 괴물·퓨즈 모아 발전기 → 탈출문) / 술래잡기(Hollow Tag, 무작위 1명이 괴물)
- 맵 2종: 폐공장 Factory(보통), 폐농장 Farm(어려움). 배치는 `server/MapData`(자동 생성, 직접 고치지 말 것)이고 `MapBuilder`가 파트로 만든다. 난이도 수치는 `Config/Maps.luau`
- 괴물 모델은 코드로 생성 (`src/shared/MonsterModel.luau`, 파트+Motor6D), 애니메이션은 `MonsterAnimController`(절차적)
- 소음은 서버가 실제 이동 속도·바닥 재질로 계산 (`NoiseService`). 클라이언트 값은 믿지 않음
- IP 원칙: 특정 영화·드라마의 제목·괴물 생김새·설정을 쓰지 않음 (꽃잎처럼 벌어지는 머리, 귀 덮개 머리 금지)
