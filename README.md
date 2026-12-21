# HUSHFALL (가제)

소리로만 사냥하는 눈먼 괴물 **할로우모(Hollowmaw)** 를 피해 살아남는 로블록스 공포 게임.

## 처음 실행
1. `rokit install` → `wally install`
2. `rojo serve` 후 Studio Rojo 플러그인에서 Connect
3. Studio 게임 설정 → 보안 → Studio API 서비스 접근 켜기 (저장 테스트)
4. 플레이 테스트: 혼자서도 탈출 모드가 돌아가고, 술래잡기는 테스트 → 클라이언트 2명 이상

## 조작
| 키 | 모바일 | 동작 |
|---|---|---|
| C / Ctrl | Crouch | 웅크리기 (소음 8) |
| Shift (누르는 동안) | Run | 달리기 (소음 70) |
| F | Light | 손전등 (켤 때 '딸깍' 15) |
| Q | Bottle | 유인 병 던지기 (떨어진 곳에서 80) |

## 구조
- `src/server/Services`: World(맵 생성), Noise(소음·이동), Monster(AI), Tag(술래잡기), Round(판 진행), Data, Monetization
- `src/client/Controllers`: Hud, Input, Fx(공포 연출), MonsterAnim(괴물 애니메이션)
- `src/shared`: `MonsterModel.luau`, `Config/*` (수치는 전부 여기)

## 출시 전 할 일
- `Config/Sounds.luau` 효과음 ID 채우기 (Roblox 공식·라이선스 소리만)
- `Config/Monetization.luau` 상품 ID 채우기
- 콘텐츠 등급 설문: 공포 항목은 정직하게 (강한 공포·점프스케어 있음)
