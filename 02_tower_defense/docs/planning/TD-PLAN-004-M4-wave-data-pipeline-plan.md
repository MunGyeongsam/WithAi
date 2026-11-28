# 작업 계획 - TD-PLAN-004 M4 웨이브 데이터 파이프라인 착수

> 상태: 완료
> 세션/작업일: 2026-11-29
> 담당: Copilot 세션
> 관련 마일스톤: [M4 wave data pipeline](M4-wave-data-pipeline.md)
> 관련 M0 로드맵: [M0 implementation roadmap](M0-implementation-roadmap.md)
> 관련 GDD: [tower defense GDD](../design/001_2026-11-28_tower-defense-gdd.md)
> 관련 ADR: [deterministic simulation command architecture](../architecture/002-deterministic-simulation-command-architecture.md)
> 기준 세션: [029_2026-11-29_session.md](../../worklogs/029_2026-11-29_session.md)

## 단일 목표

`TD-004` 완료 상태를 M4 공식 경계로 이어받아 다음 위협 데이터 계약, 웨이브
완료 판정, 통합 종료의 작업 순서와 파일 후보를 코드 변경 전에 고정한다.

이 작업은 Simulation, HUD 또는 밸런스 수치를 구현하지 않는다.

## 현황과 갭

### 현재 상태

- `TD-004`가 `Levels`의 레벨별 6/7/8웨이브와 `WaveManager` 레벨 선택을
  연결했다.
- 유형, 수량, 간격, 그룹 순서, 누적 delay, 첫 등장, 마지막 스폰 tick이
  headless로 검증된다.
- `GameplayScene`은 선택된 레벨 인덱스를 `WaveManager` 생성자에 전달한다.
- 마지막 웨이브의 `allWavesComplete`는 시작 시 `true`가 되며, Scene은 스폰
  종료와 적 전멸을 별도로 확인한다.
- HUD는 현재 웨이브 번호와 총 수만 읽으며 다음 위협 ViewData는 없다.
- 승리 판정과 terminal phase 거절은 여러 Scene/Transaction 지점에 분산되어
  있고 M4 통합 fingerprint는 없다.

### 핵심 갭

1. 다음에 시작할 웨이브의 종류·수량대·특성·출현 순서 계약이 없다.
2. 마지막 웨이브 시작과 실제 level completion 의미가 명시적으로 분리되지
   않았다.
3. ViewData 읽기 불변성과 최종 phase 판정을 하나의 M4 통합 harness로 묶지
   않았다.

## 허용 범위와 제외

### 이번 작업에서 수정

- `docs/planning/M4-wave-data-pipeline.md`
- `docs/planning/TD-PLAN-004-M4-wave-data-pipeline-plan.md`
- `docs/planning/M0-implementation-roadmap.md`
- `docs/planning/SESSION-STATUS.md`
- `worklogs/030_2026-11-29_session.md`

### 수정 금지

- `src/`와 `tests/`
- HUD·입력·렌더링·View 표현
- 수량·간격·적/타워 능력치·보상·경제 밸런스
- M3 Transaction과 경로 편집
- 다른 프로젝트와 기존 사용자 변경

## M4 구현 분해

### TD-M4-002 - 다음 위협 데이터 계약과 검증

단일 목표: 다음 웨이브를 M5가 직접 읽을 수 있는 값 기반 ViewData로 변환하고,
조회가 원본 데이터와 Runtime 상태를 변경하지 않음을 검증한다.

최소 후보 파일:

- `src/03_game/waveManager.lua`
- ViewData를 별도 파일로 분리할 근거가 확인되면 새 pure module
- `tests/wave_harness.lua`
- `tests/data/levels_harness.lua`
- `tests/run_all_harnesses.lua`

선행 조건:

- `TD-004` 완료
- TD-PLAN-004 승인

완료 기준:

- 다음 대상 인덱스, 총 수, final 여부, 원본 그룹 순서가 반환된다.
- 각 그룹에서 실제 type, count, interval, 결정적 count band와 대응 traits가
  관찰된다.
- 반환 배열과 nested traits를 변경해도 `Levels`, `waveData`, queue, timer,
  current wave에 영향이 없다.
- 마지막 웨이브 시작 뒤 다음 대상이 없을 때 `available = false` 같은 명시적
  상태로 표현한다.
- 조회 오류가 없는 레벨과 현재 완료 상태를 동일한 `nil` 결과로 숨기지 않는다.
- 잘못된 wave index 조회는 허용하지 않거나 명시적 오류로 거절한다.
- Lua 5.1/LuaJIT와 기존 `TD-004` harness가 통과한다.
- HUD와 입력을 변경하지 않는다.

### TD-M4-003 - 웨이브 완료와 terminal 판정

단일 목표: 마지막 웨이브 시작, 스폰 완료, 적 전멸, 생명 조건, gameover 우선순위를
headless로 관찰 가능한 하나의 판정 경계로 고정한다.

최소 후보 파일:

- `src/03_game/waveManager.lua`
- 완료 판정이 충분히 복잡하면 새 pure outcome helper
- `src/03_game/scenes/gameplayScene.lua`
- `tests/scenes/gameplay_scene_harness.lua`
- `tests/model/wave_outcome_harness.lua`
- `tests/run_all_harnesses.lua`

완료 기준:

- 마지막 웨이브 시작만으로 `victory`가 되지 않는다.
- 마지막 스폰 tick에서 queue가 비고 Runtime이 still spawning인 중간 상태를
  완료로 오인하지 않는다.
- spawn queue·Runtime·적이 모두 끝나야 마지막 완료 후보가 된다.
- 생명 0 이하에서는 `gameover`가 `victory`보다 우선한다.
- 마지막이 아닌 wave 종료는 `build`로 전이한다.
- `victory/gameover`에서 `START_WAVE`는 `INVALID_PHASE`이며 revision과 전체
  fingerprint가 유지된다.
- HUD·렌더링은 변경하지 않는다.

### TD-M4-004 - M4 통합과 종료 판정

단일 목표: `TD-004`, 다음 위협 조회, wave outcome, terminal phase 거절을 단일
fixture에서 검증하고 M4를 완료 또는 재작업한다.

최소 후보 파일:

- `tests/model/wave_pipeline_integration_harness.lua`
- `tests/run_all_harnesses.lua`
- `docs/planning/M4-wave-data-pipeline.md`
- `docs/planning/SESSION-STATUS.md`
- 해당 세션 worklog

완료 기준:

- 6/7/8 총 수, 첫 등장, 그룹 순서, delay와 ViewData 순서가 일치한다.
- ViewData 조회가 Runtime fingerprint와 revision을 유지한다.
- 완전하지 않은 마지막 웨이브는 결과 phase로 이동하지 않는다.
- 스폰·적·생명 조건이 모두 충족된 fixture만 victory가 된다.
- Lua 5.1/LuaJIT 전체 runner와 diagnostics가 통과한다.
- M5에 HUD가 읽을 데이터와 M6에 밸런스 후보로 남길 항목이 인계된다.

## 데이터와 판정 의존성

| 항목 | 입력 | 소유자 | 출력 |
|---|---|---|---|
| wave data | 레벨 인덱스 | `Levels` | 정적 6/7/8 그룹 배열 |
| spawn schedule | 현재 wave groups | `WaveManager` | `{type, delay}` queue |
| next threat | 다음 wave index | Wave 조회 경계 | 값 기반 ViewData |
| spawn completion | queue, spawning | Wave Runtime | spawning 가능 여부와 스폰 종료 |
| level completion | wave index, spawn state, enemies, lives | M4 outcome 판정 | build/gameover/victory 후보 |
| M5 display | ViewData | View adapter | 문자열·아이콘·위치 |

`group.type/count/interval` 원본은 하나다. ViewData는 원본을 포맷하지 않고 값을
파생하며, spawn schedule과 다음 위협 설명은 같은 group 배열을 입력으로 사용한다.

## 수량대 정책

`TD-M4-002`에서 수량대 enum과 경계를 문서와 fixture 한 곳에 고정한다.

권고 기준:

| 범위 | 후보 band |
|---|---|
| 1~3 | `small` |
| 4~6 | `medium` |
| 7 이상 | `large` |

이 경계는 화면 설명을 위한 분류이며 스폰 수나 밸런스를 바꾸지 않는다. 보스
1마리도 수량대는 `small`이지만 `traits`의 boss 특성이 별도로 남아야 한다.
기준이 첫 플레이 테스트에서 유용하지 않으면 M5가 아니라 band 정책 문서와
fixture를 함께 갱신한다.

## 완료 fingerprint

M4 관찰값은 최소한 다음을 포함한다.

- level index, current/total wave, 다음 ViewData의 available/index/final
- group type/count/count band/traits/interval 순서
- spawn queue의 type/delay와 timer, spawning, allWavesComplete
- phase, revision, lives, enemies 수/ID·dead·reachedEnd
- outcome 후보와 `START_WAVE` CommandResult

그룹·trait 배열은 인덱스 순서로 직렬화한다. hash나 table iteration 순서에
의존하지 않는다.

## 검증 게이트

| 단계 | 검증 | 기대 결과 |
|---|---|---|
| TD-PLAN-004 | 링크·필수 섹션·`git diff --check` | 문서 경계와 다음 작업이 관찰 가능 |
| TD-M4-002 | Lua: Run current test | ViewData 값·복사·no-read-state-change 통과 |
| TD-M4-003 | Lua 5.1/LuaJIT | outcome 조건·terminal phase 결정성 통과 |
| TD-M4-004 | full harness + diagnostics | M4 통합과 기존 M1~M3 회귀 통과 |
| M5 착수 | HUD adapter 범위 리뷰 | ViewData만 읽고 Model을 변경하지 않음 |

전체 LÖVE 실행 판정: `TD-M4-002`~`TD-M4-004`는 불필요하다. 입력, 터치,
HUD 표시, 렌더링, 프레임 보간을 변경할 때 M5에서 최소 실행한다.

## 위험과 대응

| 위험 | 영향 | 대응 |
|---|---|---|
| ViewData가 원본 nested table을 재사용 | 호출자가 로드맵 데이터 변경 | 깊은 값 복사와 mutation fixture |
| 화면 band 문구가 Model에 들어옴 | 다국어·레이아웃이 규칙에 침투 | band는 enum, 사람 문장은 M5에서 생성 |
| 완료 판정이 `allWavesComplete` 하나로 축소 | 마지막 웨이브 즉시 승리 | spawn/runtime/enemy/life를 모두 포함 |
| M4가 HUD 구현까지 확장 | 입력/렌더링 회귀 범위가 커짐 | M4의 반환 계약까지만 허용하고 M5 wiring을 다음 세션으로 분리 |
| 수량·간격 조정이 구조 작업과 혼합 | 실패 원인 분리 불가 | 후보값은 변경하지 않고 fingerprint로 고정 |

## 첫 구현 세션 계약

다음 구현 세션의 단일 작업은 `TD-M4-002`다.

### 시작 프롬프트가 보장할 내용

- 다음 위협 ViewData 하나만 구현하고 HUD를 변경하지 않음
- `Levels`와 Wave Runtime을 값 기반으로 읽고 원본 상태를 변경하지 않음
- type/count/count band/traits/group order/next-final availability를 검증
- caller mutation, 마지막 웨이브 다음 조회 없음, 잘못된 요청을 harness로 고정
- Lua 5.1/LuaJIT full runner, diagnostics, 금지 구문 검색, diff check 실행
- 030 worklog의 다음 프롬프트를 유일한 실행 원본으로 사용

## 완료 기준

- [x] M4 milestone에 목표·사용자 가치·범위·상태 소유·완료 계약을 정의했다.
- [x] `TD-004` 완료 사실과 남은 `TD-M4-002` 이후 단계를 연결했다.
- [x] 다음 위협 ViewData와 실제 웨이브 완료 판정의 경계를 구분했다.
- [x] 수량대 정책이 스폰 수치와 HUD 문구에서 분리되어 정의됐다.
- [x] M5 HUD 인계와 M6 밸런스 재검토 범위를 명시했다.
- [x] `src/`와 `tests/`를 변경하지 않았다.
- [x] 다음 기능 세션의 단일 목표와 검증 게이트를 고정했다.
