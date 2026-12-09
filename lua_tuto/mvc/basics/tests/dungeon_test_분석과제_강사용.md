# [강사용] 던전 테스트 읽기 — 정답 · 채점 기준

> 학생 배포 금지. 과제: [dungeon_test_분석과제.md](./dungeon_test_분석과제.md)
> 기준: `dungeon_test.lua` 실행 결과 **56 통과, 0 실패**

각 문항 10점. 근거 칸이 비어 있으면 −2점.

| # | 정답 | 인정 범위 / 부분 점수 |
|---|------|----------------------|
| 1 | **56** | 다른 숫자면 0점 |
| 2 | [0] 구조, [1] Model, [2] Model, [3] View, [4] Controller | 구역당 2점 |
| 3 | `print`, `io.`, `love.` | 하나당 3점, 3개 모두 맞으면 10점 |
| 4 | 기획 수치(데이터)가 바뀌어도 테스트가 깨지지 않게 하려고 | "계산하기 쉬운 숫자로 규칙만 확인", "원하는 상황(가방 가득 참 등)을 쉽게 만들려고" 도 인정 |
| 5 | 적(골렘, `TOUGH`)의 공격력 `attack = 4` | "적의 반격 피해" 만 쓰면 7점 |
| 6 | 회복은 최대 HP(10)까지만 된다 — `PlayerModel:heal` 의 `math.min(maxHp, …)`. 맞기 전 HP 가 6이라 4만 회복 | "최대치 제한" 만 있으면 8점 |
| 7 | 알림 메시지(`notices`)와 `render` 호출 횟수(`renders`) | 하나당 5점 |
| 8 | `false`, `EndController` | 각 5점 |
| 9 | `controllers/input_router.lua` (`InputRouter:handle`) | "InputRouter" / "라우터" 인정. 개별 Controller 라고 쓰면 0점 |
| 10 | 예시 아래 참고 | 실제로 테스트가 **있는** 것을 쓰면 0점 |

### 10번 인정 예시

- 도망치다가 죽는 경우 (`flee` 중 게임 오버)
- 더 갈 방이 없을 때 `explore` 실패 (`DungeonModel` 끝)
- `InventoryView`, `QuestView`, `CommandView` 출력
- 탐험 중 가방을 열었다 닫으면 explore 로 돌아오는지
- 탐험 중 물약 사용은 적의 턴이 없다는 규칙
- 실제 `data/dungeon_data.lua` 나 `main.lua` 자동 시연
- View 파일은 디커플링 스캔 대상이 아님

### AI 가 자주 틀리는 지점

- 2번: `[2]` 를 "Controller" 로 답함 (GameModel 통합 테스트는 Model 이다)
- 7번: "입력 값" 을 기록한다고 답함
- 8번: `EndController` 가 `true` 를 반환하므로 `true` 라고 답함 — `handle` 의 반환값은 `InputRouter` 가 `signal == "quit"` 을 보고 돌려주는 `false` 다
