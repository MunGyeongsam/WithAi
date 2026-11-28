# 작업 계획 - TD-PLAN-003 M3 경제·판매·업그레이드 착수

> 상태: 완료
> 세션/작업일: 2026-11-28
> 담당: Copilot 세션
> 관련 마일스톤: [M3 economy transactions](M3-economy-transactions.md)
> 관련 M0 로드맵: [M0 implementation roadmap](M0-implementation-roadmap.md)
> 관련 GDD: [tower defense GDD](../design/001_2026-11-28_tower-defense-gdd.md)
> 관련 ADR: [deterministic simulation command architecture](../architecture/002-deterministic-simulation-command-architecture.md)
> 기준 세션: [022_2026-11-28_session.md](../../worklogs/022_2026-11-28_session.md)

## 단일 목표

M3 경제 거래의 상태 소유, Command/Transaction 경계, `EC-01`~`EC-08` 검증,
사용자 결정 항목, 첫 구현 파일 범위와 순서를 코드 변경 전에 문서로 고정한다.

이 작업은 Simulation 또는 Transaction을 구현하지 않는다.

## 현황과 갭

### 현재 상태

- M2가 22개 Lua 5.1/LuaJIT harness로 preview reject 원자성과 `RT-01`~`RT-08`을
  검증했다.
- `PlaceWallTransaction`과 `PlaceTowerTransaction`은 `totalSpent`를 갱신한다.
- `RemoveWallTransaction`은 맵·경로·join 원자성만 보장하며 골드를 환급하지 않는다.
- `Tower:upgrade`는 직접 타워를 변경하고 지출·실패 불변을 보장하지 않는다.
- `Tower:getSellValue`는 설치비와 레벨 기반 업그레이드 합계의 60% 예시값을
  계산하지만 실제 총 투자액과 Transaction 연결은 없다.
- ADR은 `SELL_TOWER`·`UPGRADE_TOWER` Command를 정의했고, Scene에는 아직 판매·
  업그레이드 handler나 UX가 없다.

### 핵심 갭

1. 실제 성공 거래만 총 투자액에 남기는 저장 구조가 없다.
2. 판매·upgrade·wall refund의 preview/commit/reject 파일과 EC harness가 없다.
3. 환급률·반올림 정책의 사용자 결정이 필요하다.

## 허용 범위와 제외

### 이번 작업에서 수정

- `docs/planning/M3-economy-transactions.md`
- `docs/planning/TD-PLAN-003-M3-economy-transactions-plan.md`
- `docs/planning/M0-implementation-roadmap.md`
- `docs/planning/SESSION-STATUS.md`
- `worklogs/023_2026-11-28_session.md`

### 수정 금지

- `src/`
- `tests/`
- 입력·HUD·렌더링·preview UX
- 밸런스 수치와 환급률 확정
- 레벨·웨이브·victory
- 다른 프로젝트와 저장소의 기존 변경

## Command/Transaction/Simulation 매핑

| GDD | 입력 경계 | Transaction | Simulation 관찰 |
|---|---|---|---|
| EC-01 | wall preview 취소; Command 미확정 | `PLACE_WALL.preview` | commit 전 fingerprint/revision 불변 |
| EC-02 | `REMOVE_WALL` | `RemoveWallTransaction` | map/path/join, refund, gold/totalEarned 동시 변경 |
| EC-03 | `PLACE_WALL` → `REMOVE_WALL` 반복 | 두 Transaction 시퀀스 | cycle마다 gold 감소, 환급·지출 누적량 단조 |
| EC-04 | `REMOVE_WALL` 또는 `SELL_TOWER` | 각 remove/sell preview | join 실패 시 전체 state 불변 |
| EC-05 | sell preview 취소 | `SellTowerTransaction.preview` | target/list/gold/map/attack refs 불변 |
| EC-06 | `SELL_TOWER` | 투자 ledger + sell preview/commit | 성공 설치·upgrade 투자액만 환급 기준 |
| EC-07 | duplicate `REMOVE_WALL`/`SELL_TOWER` | stale target lookup | stale ID·missing target, 이중 지급 없음 |
| EC-08 | phase별 모든 경제 Command | phase guard | terminal phase 전체 fingerprint 불변 |

## M3 구현 분해

### TD-M3-001 - 총 투자액과 UPGRADE_TOWER 거래

단일 목표: 성공한 타워 업그레이드의 비용·능력치·총 투자액을 하나의 Transaction
commit으로 처리한다.

최소 후보 파일:

- `src/03_game/tower.lua`: `totalInvestment` 초기화와 read-only upgrade preview
- 새 `src/03_game/simulation/upgradeTowerTransaction.lua`
- `src/03_game/scenes/gameplayScene.lua`: 최소 `UPGRADE_TOWER` handler 등록
- `tests/tower_harness.lua`
- `tests/scenes/gameplay_command_harness.lua`: handler 등록 회귀
- 새 `tests/model/upgrade_tower_transaction_harness.lua`
- `tests/run_all_harnesses.lua`

완료 기준:

- 기존 upgrade 비용 데이터를 변경하지 않고 최초 투자액을 설치비로 초기화한다.
- ID로 타워를 찾고 배열 인덱스를 공개 식별자로 쓰지 않는다.
- preview는 `Tower`의 읽기 전용 upgrade plan에서 level, cost, 변경 후 능력치,
  `goldAfter`, `totalInvestmentAfter`를 값으로 노출한다. preview는
  `Tower:upgrade`나 Economy 변경 메서드를 호출하지 않는다.
- `INSUFFICIENT_GOLD`, `MAX_LEVEL`, `TARGET_NOT_FOUND`, `INVALID_PHASE`가 상태
  fingerprint와 revision을 유지한다.
- commit은 gold, `totalSpent`, level/ability, `totalInvestment`, revision을
  같은 성공 단계에서 갱신한다.
- commit은 현재 `Tower:upgrade` 동작을 보존해 target과 cooldown을 변경하지
  않는다. 성공 전 모든 arithmetic overflow와 `Tower:canUpgrade` 조건을 재검사한다.
- 성공하지 않은 upgrade는 투자액에 포함되지 않는다.
- 서로 다른 Command ID로 연속 upgrade가 요청되면 각 요청을 독립 거래로 처리한다.
  같은 Command ID의 queue 중복은 Processor가 `INVALID_COMMAND`로 거절한다.
- Lua 5.1/LuaJIT runner와 기존 tower/command/gameplay harness가 통과한다.
- 입력·HUD·판매 UX는 변경하지 않는다.

### TD-M3-002 - 벽 환급 정책

단일 목표: `REMOVE_WALL`의 성공 commit에 정책 환급을 연결하고 반복 cycle의
누적 손실을 검증한다.

최소 후보 파일:

- 새 또는 기존 economy policy 경계
- `src/03_game/simulation/removeWallTransaction.lua`
- `tests/model/remove_wall_transaction_harness.lua`
- `tests/model/economy_cycle_harness.lua` 또는 기존 transaction fixture
- runner

이 작업 시작 전에는 wall refund rate와 rounding을 사용자 결정으로 확정한다.
환급 policy가 없으면 구현을 진행하지 않고 결정 항목을 보류로 남긴다.

### TD-M3-003 - SELL_TOWER 거래

단일 목표: 타워 판매를 맵 점유 해제, 경로 재계산, 모든 지상 적 join, 경제 환급,
타워 제거의 한 commit으로 구현한다.

최소 후보 파일:

- 새 `src/03_game/simulation/sellTowerTransaction.lua`
- `src/03_game/gameplay...` handler wiring이 필요한 최소 지점
- economy policy 경계
- 기존 tower/map/path reroute 도메인 seam
- 새 `tests/model/sell_tower_transaction_harness.lua`

판매 commit은 `tower.totalInvestment`을 읽고 정책 refund를 한 번만
계산한다. target이 없거나 join 실패하면 tower list와 map occupancy를 건드리지
않는다.

### TD-M3-004 - EC 통합과 종료

단일 목표: `EC-01`~`EC-08`, 중복 요청, terminal phase, event/FIFO,
fingerprint, 누적 cycle 손실을 하나의 통합 harness로 고정한다.

완료 기준:

- upgrade, wall refund, sell fixture의 fingerprint가 하나의 serializer로 비교
- 독립 fixture 두 번 실행의 state/result/event가 동일
- 거절 뒤 `revision`, `nextEntityId`, target 참조, cooldown이 불변
- runner 등록 후 전체 harness가 Lua 5.1과 LuaJIT에서 통과
- M3 종료 체크와 미결 정책 목록, 다음 M4 인계 갱신

## 거래와 정책 의존성

| 항목 | 정책 결정 | Transaction 의존성 | ID/중복 처리 |
|---|---|---|---|
| wall refund | refund rate, rounding | `REMOVE_WALL` 경로/join 성공 뒤 gold 지급 | 좌표 target은 commit 뒤 empty가 되어 중복 `REMOVE_WALL` 거절 |
| tower investment | 반올림 없이 성공 지출 합계 | place + upgrade commit이 같은 필드 갱신 | tower ID별 투자 이력 |
| tower upgrade | 현재 target/cooldown 유지 | cost → level/stat/ledger/gold 원자성 | tower ID, 서로 다른 요청은 독립 거래 |
| tower sell | refund rate, rounding | removal preview + path/join + ledger/refund | stable ID, 첫 성공 뒤 `TARGET_NOT_FOUND` |

`UPGRADE_TOWER`는 환급률과 독립적이므로 M3 첫 구현으로 선택한다. wall/tower
sell refund 구현은 필요한 policy decision이 기록된 뒤 시작한다.

## 총 투자액과 경제 기록

권고안:

- Tower 생성 시 `totalInvestment = installationCost`
- 성공 `UPGRADE_TOWER` commit 시 `totalInvestment += paidUpgradeCost`
- 성공 건설/upgrade 시 Economy `gold -= cost`, `totalSpent += cost`
- 성공 refund 시 Economy `gold += refund`, `totalEarned += refund`
- reject/cancel에서는 네 필드 모두 불변

`Tower:getSellValue`의 레벨 기반 추론은 M3 구현 중 Transaction 입력으로
사용하지 않는다. 직접 호출이 필요한 기존 characterization 계약은 유지하되,
policy 값이 확정되기 전 sell Transaction의 최종 출력을 대표하게 만들지 않는다.

## 첫 구현 세션 계약

다음 구현 세션의 단일 작업은 `TD-M3-001`이다.

### 시작 프롬프트가 보장해야 하는 내용

- 환급률·입력·HUD·밸런스·웨이브 변경 없이 `UPGRADE_TOWER`만 구현
- Tower `totalInvestment`, upgrade cost, CommandResult 원자성을 고정
- read-only preview, commit/reject, stale target, max level, terminal phase harness
- 서로 다른 Command ID의 연속 upgrade와 Processor 중복 Command ID 경계를 구분
- 기존 22개 runner 회귀와 신규 harness runner 등록
- Lua 5.1/LuaJIT, fingerprint, diagnostics, `git diff --check`

### 첫 세션의 최소 파일 범위

- `src/03_game/tower.lua`
- `src/03_game/simulation/upgradeTowerTransaction.lua`
- `src/03_game/scenes/gameplayScene.lua`
- `tests/tower_harness.lua`
- `tests/scenes/gameplay_command_harness.lua`
- `tests/model/upgrade_tower_transaction_harness.lua`
- `tests/run_all_harnesses.lua`

## 실패 fingerprint

M3 거절 검증은 M2 fingerprint에 다음 값을 추가한다.

- gold, lives, totalSpent, totalEarned
- 타워 ID, type, position, level, damage/range/fireRate/slow/splash
- target/cooldown과 `targetAir`
- `totalInvestment`
- tower list 순서와 map tower-cell occupancy
- result `accepted/code/revision/events`
- `nextEntityId`와 각 entity ID 유일성

취소는 Transaction preview를 commit하지 않은 것으로 기록하므로 결과 화면이나
Controller state가 Simulation fingerprint에 포함되지 않는다.

## 검증 게이트

| 단계 | 검증 | 기대 결과 |
|---|---|---|
| 착수 문서 | 링크·필수 섹션·`git diff --check` | 깨짐·공백 오류 없음 |
| TD-M3-001 | Lua: Run current test | preview/commit/reject, ID, fingerprint 통과 |
| 각 거래 | Lua 5.1 runner | 기존 M1/M2 회귀와 신규 사례 통과 |
| EC 통합 | Lua 5.1/LuaJIT runner | `EC-01`~`EC-08`과 결정성 통과 |
| 정적 | VS Code diagnostics, Lua 5.1 금지 구문 검색 | 오류 없음 |
| 문서 | SESSION-STATUS, worklog, M3 체크리스트 | 다음 M4 인계가 관찰 가능 |

전체 LÖVE 실행 판정: 불필요. M3 Transaction 자체는 headless로 관찰 가능하며
입력·렌더링·프레임 타이밍을 변경하지 않는다.

## 위험과 대응

| 위험 | 영향 | 대응 |
|---|---|---|
| `level`에서 투자액을 재계산 | 실패하거나 비정상 경로 비용이 판매에 포함됨 | Tower 인스턴스의 성공 지불 총액을 명시적으로 기록 |
| 환급률이 구현 기본값으로 굳음 | UX와 밸런스가 사용자 승인 없이 변함 | 정책 결정 전 refund commit 세션을 보류 |
| 판매 전에 골드 지급 | join/path 실패 뒤 부분 상태 발생 | refund는 preview 계산 후 sell commit 한곳에서 적용 |
| target/cooldown이 upgrade에서 암묵 변경 | fingerprint와 전투 회귀 불명확 | 현재 `Tower:upgrade` 동작을 유지한다는 계약을 harness로 고정 |
| 배열 index로 타워 식별 | 삭제 후 다른 타워를 판매·업그레이드 | stable `tower.id` 조회와 TARGET_NOT_FOUND |
| 거래 policy와 UI preview 이중 계산 | 표시액과 실제 환급이 달라짐 | M3는 Transaction preview를 단일 금액 근거로 문서화하고 UI는 M5에서 읽기만 함 |

## 완료 기준

- [x] M3 milestone에 목표·범위·상태 소유·거래 계약·EC 종료 게이트를 정의했다.
- [x] `EC-01`~`EC-08`을 Command/Transaction/Simulation 관찰 단위에 매핑했다.
- [x] `UPGRADE_TOWER`, `SELL_TOWER`, wall refund의 정책·ID·원자성 의존성을
  정리했다.
- [x] 총 투자액/누적 수입·지출의 권고 소유자와 결정 항목을 명시했다.
- [x] 첫 구현 `TD-M3-001`의 단일 목표와 최소 `src/`/`tests/` 파일 후보를
  제한했다.
- [x] Lua 5.1/LuaJIT, fingerprint, diagnostics, git diff 검증 계획을 정의했다.
- [x] 이번 착수 작업에서 `src/`와 `tests/`를 변경하지 않았다.
