# 마일스톤 M3 - 경제·판매·업그레이드 거래

> 상태: 계획 확정
> 선행 마일스톤: [M2 path edit atomicity](M2-path-edit-atomicity.md)
> 관련 GDD: [001 tower defense GDD](../design/001_2026-11-28_tower-defense-gdd.md)
> 관련 ADR: [deterministic simulation command architecture](../architecture/002-deterministic-simulation-command-architecture.md)
> 실행 계획: [TD-PLAN-003](TD-PLAN-003-M3-economy-transactions-plan.md)
> 후속 마일스톤: M4 - 레벨별 웨이브와 데이터 파이프라인

## 목표

벽 제거 환급, 타워 판매, 타워 업그레이드를 M2의 `preview -> commit/reject`
계약에 연결한다. 성공한 설치·업그레이드 비용만 투자액으로 추적하고, 취소·거절·
중복 요청은 골드와 Simulation 상태를 바꾸지 않는다.

## 사용자에게 제공하는 가치

- 잘못 배치한 벽이나 타워의 회수 비용이 거래 확정 전 명확히 계산된다.
- 실패한 경로 편집이나 합류 검증이 환급을 먼저 지급하지 않는다.
- 업그레이드 실패 뒤 타워의 현재 능력치와 골드가 유지된다.
- 판매 환급은 동일 타워에 실제로 지불한 성공 거래를 기준으로 계산된다.

## 범위

### 포함

- `UPGRADE_TOWER`, `SELL_TOWER` Transaction과 구조화된 결과
- 기존 `REMOVE_WALL`에 정책 기반 환급 적용
- 성공한 설치·업그레이드만 누적한 타워 총 투자액
- 타워 ID 기반 대상 조회, 중복 판매·업그레이드 거절
- `build`·`wave` phase 허용과 결과 화면 상태 거절
- GDD `EC-01`~`EC-08` 통합 fingerprint 검증
- Lua 5.1/LuaJIT headless 회귀

### 제외

- 환급률, 벽·타워 가격, 업그레이드 비용 같은 밸런스 수치의 변경
- 판매/업그레이드 선택, 미리보기, 확인, 취소 UX
- HUD·입력·렌더링·결과 화면 변경
- 6/7/8웨이브와 Wave 10 victory 변경
- commit-time 예외 rollback
- 저장, 메타 진행, 네트워크, 리플레이

현재 Tower의 60% 판매 계산은 테스트 가능한 후보 사실이며 최종 정책값이 아니다.
벽 환급 거래는 `economyPolicy.lua`의 설정값을 사용하며, Transaction에는
환급률이나 반올림 방식을 하드코딩하지 않는다.
`UPGRADE_TOWER`는 환급 정책과 독립적이므로 이 결정 전에 착수할 수 있다.

## 상태와 소유권

| 상태 | 단일 소유자 | M3 변경 규칙 |
|---|---|---|
| 현재 골드, `totalSpent`, `totalEarned` | Economy | 성공 commit에서만 변경 |
| 타워 설치·업그레이드 투자액 | Tower instance | 설치 시 초기화하고 성공한 업그레이드 commit에서만 증가 |
| 타워 레벨·능력치 | Tower instance | `UPGRADE_TOWER` commit에서만 변경 |
| 타워 존재·맵 점유 | GameState/Tower/Map | `SELL_TOWER` commit에서 원자적으로 제거 |
| 벽 존재·투자 원가 | Map Domain + `PlaceWallTransaction.WALL_COST` | 현재 공통 설치비를 환급 원가로 사용 |
| Command 대상 | stable entity ID | 배열 인덱스를 외부 식별자로 사용하지 않음 |
| 거래 결과 | CommandResult | 성공 코드·거절 원인과 event 순서를 보존 |

### 권고 소유권

- 타워 `totalInvestment`: Tower 인스턴스가 보관한다. 판매 후보가 실제 성공한
  지불 이력을 직접 얻을 수 있고, `level`로 비용 성공 여부를 추정하지 않는다.
- `totalSpent`/`totalEarned`: Economy가 보관한다. 구매·업그레이드 지출은
  `spend`, 환급은 `earn` 성공 경로에서만 반영한다.
- 벽 설치 비용: 현재 비용이 공통 상수라면 환급 계산은 `WALL_COST`에서 읽는다.
  이후 위치별 설치 원가나 영구 할인 가능성이 생기면 별도 wall ledger가 필요하다.
- 환급률: Transaction에 하드코딩하지 않는다. wall refund 또는 tower sell 구현
  전에 `economyPolicy` 같은 읽기 전용 policy 경계를 도입한다.

## 거래 계약

### UPGRADE_TOWER

1. `phase`가 `build` 또는 `wave`인지 확인한다.
2. payload의 tower ID를 검증하고 ID로 단일 타워를 찾는다.
3. 다음 업그레이드 비용을 읽고, 최대 레벨이면 거절한다.
4. 골드를 검증한다.
5. preview는 비용, 다음 레벨, 변경 후 능력치, `goldAfter`,
   `totalInvestmentAfter`, target·cooldown 유지 결과를 값으로 반환하고 실제
   상태를 변경하지 않는다.
6. commit 전에 모든 계산 결과와 upgrade 적용 가능성을 검사한 뒤 골드,
   `totalSpent`, 타워 능력치, `totalInvestment`, revision을 같은 성공 단계에서
   갱신한다.
7. 실패한 업그레이드 비용은 투자액에 더하지 않는다.
8. 서로 다른 Command ID의 연속 upgrade 요청은 각각 독립 거래다. 남은 골드와
   레벨 한계가 허용하면 둘 다 성공할 수 있고, 같은 요청 ID의 Processor 중복
   거절은 기존 CommandProcessor 계약으로 검증한다.

### SELL_TOWER

1. `build` 또는 `wave` phase에서 tower ID로 대상을 찾는다.
2. 타워 총 투자액과 정책 환급액을 preview에서 계산한다.
3. 타워가 점유한 맵 셀을 비우는 후보 grid로 새 경로와 모든 지상 적 합류를
   계산한다.
4. 대상 없음, stale ID, 경로 실패, join 실패, 금지 phase 중 하나면 전체 거절한다.
5. commit은 tower 목록, map grid/path, join plan, 골드/`totalEarned`, revision을
   한 거래로 갱신한다.
6. 같은 타워 ID의 다음 판매는 `TARGET_NOT_FOUND`로 거절하며 환급하지 않는다.

### REMOVE_WALL refund

1. M2의 경로·합류 preview 성공을 유지한다.
2. 정책 환급액과 환급 후 골드를 preview에 추가한다.
3. target, path, join이 모두 유효할 때만 commit에서 벽 제거와 환급을 함께
   적용한다.
4. 같은 좌표의 중복 제거는 대상 없음으로 거절한다.
5. 반복 설치·제거는 `0 < refund < installationCost` 정책을 검증하면 같은
   비용으로 재설치할 때 원래 골드보다 증가하지 않는다.

## 거절 우선순위

같은 상황의 여러 오류는 다음 순서로 결정적인 첫 코드를 반환한다.

1. phase
2. payload/envelope shape
3. target ID 또는 타입
4. target 존재
5. 현재 상태의 가능한 레벨/거래
6. 골드
7. 후보 맵과 경로
8. 적 점유와 join
9. 경제 arithmetic 표현 가능성

M3에서 사용할 우선 코드는 `INVALID_PHASE`, `INVALID_COMMAND`,
`TARGET_NOT_FOUND`, `MAX_LEVEL`, `INSUFFICIENT_GOLD`, `PATH_BLOCKED`,
`NO_SAFE_JOIN`이다. 추가 코드가 필요하면 하나의 통합 계획 갱신에서 동시에
Transaction과 harness를 변경한다.

## EC 관찰 계약

| ID | Command/Simulation 관찰 | 성공 또는 거절 계약 |
|---|---|---|
| EC-01 | 유효 wall preview 뒤 취소 | Command가 commit되지 않았으므로 map/path/economy/enemy fingerprint, revision, 누적 기록 불변 |
| EC-02 | `PLACE_WALL` commit 후 `REMOVE_WALL` commit | 환급액은 정책에 따라 설치 투자액보다 작고 map/path/gold/totalEarned가 한 commit마다 갱신 |
| EC-03 | 같은 위치 반복 place/remove | 각 완결 cycle 뒤 gold가 증가하지 않고 누적 손실은 cycle마다 증가 |
| EC-04 | unsafe join이 있는 `REMOVE_WALL` 또는 `SELL_TOWER` | `NO_SAFE_JOIN`, map/path/tower/economy/enemy 전체 fingerprint 불변 |
| EC-05 | 선택한 타워의 sell preview 뒤 취소 | tower list/ID/target/map occupancy/gold/totalInvestment 불변 |
| EC-06 | 성공한 upgrade를 가진 타워의 sell commit | 설치비와 성공한 upgrade 비용만 투자액에 포함하고, 정책 환급 한 번만 지급 |
| EC-07 | 동일 target의 두 번째 remove 또는 sell 요청 | 첫 commit만 성공하고 두 번째는 중복 환급 없이 `TARGET_NOT_FOUND` |
| EC-08 | `gameover` 또는 `victory` 상태의 edit/sell/upgrade | `INVALID_PHASE`, 전체 fingerprint와 phase 결과 불변 |

fingerprint는 phase, tick, revision, map grid/path, gold/lives/totalSpent/
totalEarned, tower ID/type/position/level/ability/totalInvestment/cooldown/target,
enemy 이동·join 상태, wave 공개 상태, nextEntityId, CommandResult code/revision/
event 순서를 포함한다.

## 미결 사용자 결정

| 결정 | 현재 사실 | 다음 구현에 필요한 선택 | 차단 범위 |
|---|---|---|---|
| wall refund policy | 60%, `round`, `economyPolicy.lua`에 설정 | TD-M3-002에서 확정 | 없음 |
| tower refund policy | Tower의 기존 예시 계산은 60%·`floor`지만 최종 정책 아님 | `towerRefundRate`와 반올림 확정 또는 wall policy 재사용 여부 | SELL_TOWER refund commit |
| 벽 원가 소유 | 현재 모든 벽 설치비가 공통 `WALL_COST`임 | 위치별 원가가 필요해질 때만 wall ledger | 현재 없음 |

위 결정이 없어도 `UPGRADE_TOWER`의 구조적 원자성과 총 투자액 기록은 기존 비용
데이터로 착수할 수 있다. 현재 `Tower:upgrade`와 전투 연속성을 유지하기 위해
업그레이드 commit은 target과 cooldown을 변경하지 않는다. wall 환급률은 60%,
반올림은 `round`로 사용자 확정했고, tower 환급률과 반올림은 `SELL_TOWER`
전에 별도 정책 결정이 필요하다.

## 작업 묶음

1. `TD-M3-001`: 총 투자액 소유와 `UPGRADE_TOWER` Transaction
2. `TD-M3-002`: `REMOVE_WALL` 환급 정책 연결과 반복 cycle 검증
3. `TD-M3-003`: `SELL_TOWER` 경로·join·타워 제거·환급 Transaction
4. `TD-M3-004`: `EC-01`~`EC-08` 통합 harness와 M3 종료 판정

## 검증 전략

- 각 Transaction은 preview 불변, commit 성공, 주요 reject를 headless로 검증한다.
- `REMOVE_WALL`·`SELL_TOWER`는 기존 M2 join/cell/path fingerprint를 재사용한다.
- 동일 fixture와 Command 순서를 Lua 5.1/LuaJIT에서 두 번 실행해 결과·event·
  fingerprint를 비교한다.
- Runner에 새 harness를 반드시 등록한다.
- M3 종료에는 전체 LÖVE 실행을 하지 않는다. 입력 preview/확정 UX를 바꿀 때만
  별도 세션에서 최소 실행한다.
- VS Code diagnostics와 `git diff --check`을 실행한다.

## 종료 기준

- [x] 성공한 upgrade가 비용과 투자액을 정확히 누적한다.
- [x] wall refund의 실패·취소·중복 요청이 경제와 전체 Simulation fingerprint를
  유지한다.
- [x] wall refund가 정책 환급액을 preview에서 계산하고 commit에서 대상 제거와
  같은 거래로 적용한다.
- [ ] tower sell이 정책 환급액을 preview에서 계산하고 commit에서 대상 제거와
  같은 거래로 적용한다.
- [ ] `SELL_TOWER`가 모든 지상 적 join 성공 뒤에만 타워와 점유를 제거한다.
- [ ] `EC-01`~`EC-08`이 단일 통합 harness에 관찰된다.
- [ ] Lua 5.1/LuaJIT 전체 runner와 diagnostics가 통과한다.
- [ ] 입력·HUD·렌더링·밸런스 값·웨이브 데이터가 변경되지 않는다.
