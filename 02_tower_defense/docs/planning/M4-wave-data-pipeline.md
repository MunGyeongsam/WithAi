# 마일스톤 M4 - 레벨별 웨이브와 데이터 파이프라인

> 상태: 완료
> 선행 마일스톤: [M3 economy transactions](M3-economy-transactions.md)
> 관련 GDD: [tower defense GDD](../design/001_2026-11-28_tower-defense-gdd.md)
> 관련 ADR: [deterministic simulation command architecture](../architecture/002-deterministic-simulation-command-architecture.md)
> 실행 계획: [TD-PLAN-004](TD-PLAN-004-M4-wave-data-pipeline-plan.md)
> 후속 마일스톤: M5 - HUD·결과·게임플레이 UX

## 목표

레벨별 6/7/8웨이브 데이터를 실행 상태와 읽기 전용 다음 위협 ViewData로
연결하고, 마지막 웨이브의 스폰 종료·적 전멸·생존 생명이 함께 충족될 때만
승리를 판정하는 결정적 파이프라인을 완성한다.

M4는 `TD-004`로 레벨 데이터 선택과 결정적 스폰 검증을 구현하고,
`TD-M4-002`~`TD-M4-004`로 다음 위협 ViewData와 완료·terminal 판정을
하나의 통합 계약으로 검증했다.

## 사용자에게 제공하는 가치

- 레벨마다 다른 위협 학습 순서가 실제 스폰 결과와 일치한다.
- 다음 웨이브의 적 종류, 수량대, 특성, 출현 순서를 한 결정적 데이터로
  조회할 수 있다.
- 마지막 웨이브 시작만으로 승리하지 않고 스폰과 모든 생존 적 처리가 끝날
  때까지 정확히 기다린다.
- M5 HUD가 Simulation 인스턴스나 웨이브 원본 테이블을 직접 수정하지 않고
  읽기 전용 값만 표시한다.

## 범위

### 포함

- `Levels`의 레벨별 6/7/8웨이브 원본과 `WaveManager`의 레벨 선택
- 다음에 시작할 웨이브의 종류·수량·특성·그룹 순서 ViewData
- 현재/다음/마지막 웨이브 상태의 읽기 전용 관찰
- 마지막 웨이브의 스폰 종료, 적 전멸, 생명 보존을 포함한 완료 판정
- terminal phase에서 추가 웨이브 시작 거절과 상태 불변
- Lua 5.1/LuaJIT headless 통합 검증

### 제외

- HUD 배치, 아이콘, 문자열, 애니메이션, 입력 UX
- 멀티 입구 이동과 양쪽 스폰 구현
- 웨이브 수량·간격·적 능력치·보상·타워 수치 밸런스 변경
- M5 결과 화면, 실패 원인, 권고 UX
- 타워·벽 Transaction과 M3 경제 정책
- 무작위 스폰, replay, 저장, 메타 진행

M4 데이터의 수량과 간격은 학습 순서를 검증하는 후보값이다. M6 플레이
테스트와 시뮬레이션 증거가 있기 전에는 밸런스 정답으로 취급하지 않는다.

## 상태와 소유권

| 상태 | 단일 소유자 | M4 변경 규칙 |
|---|---|---|
| 레벨의 정적 waves | `Levels` | 원본 데이터이며 실행 중 변경하지 않는다. |
| 레벨 인덱스와 웨이브 수 | `WaveManager` | 생성 시 유효한 레벨을 선택한다. |
| current wave, queue, timer, spawning | `WaveManager` | `startNextWave`와 고정 스텝 `update`만 갱신한다. |
| 다음 위협 ViewData | Wave Data/Runtime 조회 경계 | 새 값 테이블로 반환하며 원본 참조를 노출하지 않는다. |
| 살아 있는 적 | `GameState.enemies` | Simulation tick과 전투/출구 처리만 갱신한다. |
| `build/wave` 실행 phase | `GameState`/Gameplay orchestration | 웨이브 시작·종료 조건에서만 전이한다. |
| `victory/gameover` 결과 | Gameplay outcome 판정 | 생명·스폰·적 수 조건이 동시에 충족될 때만 전이한다. |
| 화면 표현과 선택 UI | M5 View/Controller | M4 원본·Runtime을 직접 변경하지 않는다. |

### ViewData 계약 원칙

- 조회는 `WaveManager`, `Levels`, spawn queue, `GameState`를 변경하지 않는다.
- 반환값은 caller가 정렬·라벨링해도 원본 데이터에 영향을 주지 않는다.
- 그룹 순서는 원본 배열 순서를 유지하며 `type/count/interval` 정보가 같은
  의미로 노출된다.
- 특성은 `Enemy.DEFS`에서 파생하고 뷰 전용 문자열이나 아이콘 자산에 의존하지
  않는다.
- 수량대는 정확한 `count`와 별도로 관찰 가능한 정책 값으로 두어 M5가 수를
  숨기더라도 Model 데이터 의미를 잃지 않는다.

## 권고 ViewData 형태

TD-M4-002는 아래 범위의 값을 반환한다. 구현 표기는 Lua 테이블 필드명으로
확정하되 의미는 다음과 같이 제한한다.

| 필드 | 의미 |
|---|---|
| `waveIndex` | 다음 시작 대상 웨이브 번호 |
| `totalWaves` | 선택 레벨의 전체 웨이브 수 |
| `isFinal` | 다음 웨이브가 레벨 마지막인지 |
| `groups` | 원본 그룹 순서를 보존한 배열 |
| `group.type` | `normal`, `fast`, `tank`, `flyer`, `boss` 같은 스폰 유형 |
| `group.count` | 정확한 스폰 수 |
| `group.countBand` | M5가 사용할 수 있는 결정적 수량대 |
| `group.traits` | 지상/공중·고속·고체력·보스 같은 대응 특성 |
| `group.interval` | 같은 그룹의 스폰 간격 |

다음 대상이 없으면 ViewData는 `nil`을 반환하지 않고 `available = false`와
현재 완료 상태를 값으로 반환한다. 이렇게 해서 M5가 "마지막 웨이브 없음"과
잘못된 조회를 동일하게 취급하는 것을 막는다.

## 완료 판정 계약

승리 판정은 다음 조건을 하나의 observation에서 확인한다.

```text
currentWave == totalWaves
and final wave started
and spawn queue is empty
and spawning == false
and enemies count == 0
and lives > 0
```

추가 규칙:

1. 마지막 웨이브 시작 시점만으로 `victory`로 전이하지 않는다.
2. 스폰 queue가 비어도 현재 tick의 스폰 완료 확인을 거치기 전에는 완료로
   보지 않는다.
3. 생명이 0 이하이면 승리보다 `gameover`를 우선한다.
4. `victory` 또는 `gameover`에서 웨이브 추가 시작은 거절하고 전체 fingerprint를
   유지한다.
5. 마지막이 아닌 웨이브의 적 전멸과 스폰 종료는 `build`로 전이한다.

## 작업 묶음

1. `TD-004` (완료): 레벨별 6/7/8 데이터, 첫 등장, 그룹 순서, delay와 레벨
   전달 검증
2. `TD-M4-002`: 다음 위협 읽기 전용 데이터 계약과 검증
3. `TD-M4-003` (완료): 스폰 종료·적 전멸·생명 조건을 묶는 완료/terminal 판정
4. `TD-M4-004`: M4 통합 fingerprint, 전체 regression, 종료 문서 판정

## 검증 전략

- `TD-004`의 6/7/8 총 수, 첫 등장, 그룹 순서, delay fingerprint를 회귀 기준으로
  유지한다.
- 다음 위협 조회 전후에 레벨 데이터, queue, timer, current wave, phase를
  fingerprint로 비교해 읽기 전용성을 확인한다.
- 정상, 마지막 웨이브, 생명 0, 스폰 중, queue 잔존, 적 잔존, terminal phase의
  완료 판정을 각각 관찰한다.
- Lua 5.1과 LuaJIT에서 같은 fixture의 ViewData와 outcome fingerprint를 비교한다.
- 모든 새 harness를 `tests/run_all_harnesses.lua`에 등록한다.
- M4 Model 계약은 headless로 검증한다. HUD·터치·렌더링이 M5에서 바뀔 때만
  전체 LÖVE 실행을 사용한다.
- VS Code diagnostics, Lua 5.1 금지 구문 검색, `git diff --check`을 실행한다.

## 위험과 대응

| 위험 | 영향 | 대응 |
|---|---|---|
| ViewData가 원본 그룹 참조를 노출 | HUD adapter가 웨이브 데이터를 변경할 수 있음 | 값 복사와 조회 전후 fingerprint를 고정 |
| `allWavesComplete` 의미 오해 | 마지막 시작 시점에 조기 승리 | "마지막 시작"과 "실제 완료"를 분리한 필드/관찰 사용 |
| 수량대를 화면 문자열로 인코딩 | 다른 표시 방식에서 의미가 달라짐 | Model enum/정책과 M5 문자열 변환을 분리 |
| 특성 데이터와 적 정의 불일치 | 예고와 실제 적이 다름 | ViewData 생성 시 `Enemy.DEFS` 기반 특성을 동일 fixture로 검증 |
| 완료 판정이 Scene에 분산 | 입력·렌더링 테스트가 필요해짐 | M4에서 headless로 관찰 가능한 단일 판정 경계를 둔다. |
| 후보 수치가 사실상 고정 | M6 조정이 문서 위반으로 보임 | GDD의 후보 상태와 변경 가능 범위를 각 worklog에 명시 |

## 종료 기준

- [x] 레벨 1/2/3의 6/7/8웨이브와 deterministic spawn queue가 검증된다.
- [x] `WaveManager`가 선택된 `levelIndex`를 사용하고 잘못된 인덱스를 거절한다.
- [x] 다음 위협 ViewData가 종류·정확한 수량·수량대·특성·출현 순서를 읽기 전용
  값으로 반환한다.
- [x] 다음 웨이브 없음과 조회 오류가 구분된다.
- [x] 마지막 웨이브 시작, 스폰 종료, 적 전멸, 생명 보존이 하나의 완료 계약으로
  검증된다.
- [x] terminal phase에서 추가 웨이브 시작과 상태 변경이 거절된다.
- [x] Lua 5.1/LuaJIT 전체 runner와 diagnostics가 통과한다.
- [x] HUD, 입력, 렌더링, 적·타워·경제·웨이브 밸런스 수치가 변경되지 않는다.
