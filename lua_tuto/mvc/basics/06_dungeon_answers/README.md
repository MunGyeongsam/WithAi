# 예제 6 — 연습 과제 모범 답안

> 원본: [06_dungeon/](../06_dungeon/README.md) 의 "7. 연습 과제" 1~5번을 모두 적용한 버전이다.
> 원본 폴더는 그대로 두고, 이 폴더에만 답을 반영했다. 바뀐 부분은 코드에 `[과제 N]` 주석으로 표시했다.

```sh
lua lua_tuto/mvc/basics/06_dungeon_answers/main.lua         # 자동 시연 (상점 포함 방 8개 → 승리)
lua lua_tuto/mvc/basics/06_dungeon_answers/main.lua -i      # 직접 플레이
lua lua_tuto/mvc/basics/tests/dungeon_answers_test.lua      # 과제 1~4 테스트 (36개)
```

원본과 비교하려면 (macOS/Linux):

```sh
diff -ru lua_tuto/mvc/basics/06_dungeon lua_tuto/mvc/basics/06_dungeon_answers
```

---

## 한눈에 보기 — 과제별로 고친 파일

| 과제 | 새 파일 | 고친 파일 | 고치지 않은 파일 |
|------|---------|-----------|------------------|
| 1. 퀘스트 추가 | 없음 | `data/dungeon_data.lua` 1줄 | **코드 전부** |
| 2. 처치 목록 | `models/kill_list_model.lua`, `views/kill_list_view.lua` | `game_model.lua` 생성 1줄, `main.lua` 위젯·레이아웃 | Player, Quest, Log, Controller 전부 |
| 3. 업적 | `models/achievement_model.lua` | `game_model.lua` 생성 1줄, `log_view.lua` 문장 1개, 데이터 | GameModel 의 **행동 메서드 전부**, Controller 전부 |
| 4. 상점 | `controllers/shop_controller.lua`, `views/shop_view.lua` | `game_model.lua` (`explore` 분기 + `buy`/`leaveShop`), `player_model.lua` `spendGold`, `command_view.lua`, `log_view.lua`, `main.lua`, 데이터 | 다른 Controller 4개, 다른 View |
| 5. 테스트 먼저 | `tests/dungeon_answers_test.lua` | — | 원본 `tests/dungeon_test.lua` |

> 💡 과제 1 → 4 로 갈수록 고칠 파일이 늘어난다. "새 사건에 반응만 하는 기능"(퀘스트·처치 목록·업적)은 이벤트 버스 덕분에 추가로 끝나고, "새 규칙과 새 모드"(상점)는 GameModel 을 고쳐야 한다. 이 차이가 이 과제의 핵심이다.

---

## 과제 1 — "아이템 2번 사용" 퀘스트 (데이터만)

[data/dungeon_data.lua](data/dungeon_data.lua)

```lua
{ id = "user", text = "아이템 2번 사용", event = "item_used", needed = 2 },
```

- `GameModel:useItem` 이 이미 `item_used` 를 발행하고 있고, `QuestModel` 은 **어떤 이벤트든** `event` 이름으로 구독한다. 그래서 코드는 한 줄도 바뀌지 않는다.
- 확인: 자동 시연에서 물약 1번 + 철검 장착 1번 = 2번 → 퀘스트 완료. 철검 **장착**도 `item_used` 라는 점에 주의한다.

## 과제 2 — `KillListView` (데이터는 어디에?)

정답은 **이벤트를 구독하는 작은 Model** 이다.

[models/kill_list_model.lua](models/kill_list_model.lua)

```lua
function KillListModel.new(bus)
  local self = setmetatable({ kills = {} }, KillListModel)
  bus:on("enemy_killed", function(data)
    self:add(data.name)
  end)
  return self
end
```

[views/kill_list_view.lua](views/kill_list_view.lua) 는 `game.kills` 를 **읽기만** 한다.

```lua
function KillListView:lines(game)
  local kills = game.kills
  if kills:count() == 0 then
    return { "(아직 없음)" }
  end
  return { string.format("%s  (%d마리)", table.concat(kills.kills, ", "), kills:count()) }
end
```

조립은 두 곳이다.

- `GameModel.new` 에 `self.kills = KillListModel.new(self.bus)` 한 줄 (Quest, Log 와 같은 자리)
- `main.lua` 에 `kills = KillListView.new()` 위젯 등록, `explore`/`default` 레이아웃에 `"kills"` 추가

**흔한 오답**

| 오답 | 왜 틀렸나 |
|------|-----------|
| View 안에 `self.kills = {}` 를 두고 `lines` 에서 쌓는다 | View 가 상태를 가지면 화면을 두 번 그릴 때 중복 기록된다. 게임 데이터는 Model 에 |
| `LogModel.entries` 에서 `enemy_killed` 를 골라 쓴다 | 로그는 최근 5개만 남는다. 오래된 처치가 사라진다 |
| `GameModel:attack` 안에 `table.insert(self.kills, ...)` 추가 | 동작은 하지만 행동 메서드를 고쳤다. 이벤트 버스를 쓰는 이유를 놓쳤다 |

## 과제 3 — 업적 "골드 15 이상 모으기"

[models/achievement_model.lua](models/achievement_model.lua) 는 `QuestModel` 과 같은 구조다. 차이는 **횟수 대신 값을 누적**한다는 것뿐이다.

```lua
-- 데이터: { id = "rich", text = "골드 15 이상 모으기", event = "enemy_killed", field = "gold", goal = 15 }
bus:on(def.event, function(data)
  self:accumulate(achievement, data[def.field] or 0)
end)
```

```lua
function AchievementModel:accumulate(achievement, amount)
  if achievement.done then
    return
  end
  achievement.total = achievement.total + amount
  if achievement.total >= achievement.goal then
    achievement.done = true
    self.bus:emit("achievement_unlocked", { text = achievement.text })
  end
end
```

- "로그에 표시" 는 `achievement_unlocked` 를 발행하는 것으로 끝난다. `LogModel` 은 `onAny` 로 모든 이벤트를 기록하므로, [views/log_view.lua](views/log_view.lua) 에 문장 하나만 추가하면 된다.
- `GameModel` 의 `attack`, `addGold` 등 **기존 행동 메서드는 그대로**다. 고친 곳은 `new` 의 생성 한 줄뿐이다.
- 자동 시연: 슬라임 3 + 고블린 5 + 오크 10 = 18 → 오크 처치 때 달성.

**설계 선택: 왜 `player.gold` 를 읽지 않았나**

| 방식 | 장점 | 단점 |
|------|------|------|
| `enemy_killed.gold` 를 누적 (이 답안) | GameModel·PlayerModel 을 모른다. "모은" 골드라 상점에서 써도 취소되지 않는다 | 골드를 얻는 사건이 늘면 데이터에 업적을 하나 더 정의해야 한다 |
| 생성자에서 `player` 를 받아 `player.gold >= 15` 확인 | "현재 보유 골드" 업적에 맞다 | 작은 Model 끼리 직접 참조가 생긴다 |

둘 다 정답으로 인정한다. 단, 이유를 설명할 수 있어야 한다.

## 과제 4 — 상점 방과 `ShopController`

**데이터** — 출구 직전에 방 하나:

```lua
{ kind = "shop", price = 5, item = { name = "회복 물약", kind = "potion", power = 10 } },
```

**Model** — [models/game_model.lua](models/game_model.lua)

```lua
-- explore 에 분기 하나
elseif room.kind == "shop" then
  self.shop = { price = room.price, item = room.item }
  self.mode = "shop"
  self.bus:emit("shop_entered", { name = room.item.name, price = room.price })
```

```lua
function GameModel:buy()
  -- 1) 모드 확인  2) 골드 확인  3) 가방 공간 확인  4) 그다음에만 골드 차감
  ...
  local added, reason = self.inventory:add(shop.item)
  if not added then
    return false, reason
  end
  self.player:spendGold(shop.price)
  self.bus:emit("item_bought", { name = shop.item.name, price = shop.price })
  return true
end
```

- **확인 순서가 중요하다.** 골드를 먼저 빼고 가방이 가득 차 실패하면 골드만 사라진다. 테스트 `"가방 가득 → 거부, 골드를 빼지 않음"` 이 이것을 지킨다.
- 여러 개를 살 수 있도록 구매 후에도 `shop` 모드를 유지하고, `leaveShop` 으로 나간다.

**Controller** — [controllers/shop_controller.lua](controllers/shop_controller.lua)

```lua
function ShopController:handle(game, input)
  if input == "b" then
    return game:buy()
  elseif input == "l" then
    return game:leaveShop()
  end
  return false, "상점에서는 b / l 만 쓸 수 있습니다"
end
```

- Controller 는 "어떤 키가 무슨 행동인가" 만 안다. "골드가 충분한가" 는 Model 이 판단한다.
- `InputRouter` 는 **한 줄도 고치지 않았다.** `main.lua` 의 controllers 표에 `shop = ShopController.new()` 를 등록했을 뿐이다.

**View** — 가격을 보여줄 [views/shop_view.lua](views/shop_view.lua) (상점 밖에서는 `nil` 로 숨김), `command_view.lua` 안내 1줄, `log_view.lua` 문장 2개, `main.lua` 에 `shop` 레이아웃.

**흔한 오답**

| 오답 | 왜 틀렸나 |
|------|-----------|
| `ShopController` 에서 `game.player.gold = game.player.gold - 5` | Controller 가 규칙을 가졌다. 가격·잔액 판단은 Model 의 일 |
| `ExploreController` 에 `b` 키를 추가 | 상점이 아닌 방에서도 구매가 가능해진다. 모드별 Controller 를 쓰는 이유를 놓쳤다 |
| 골드부터 빼고 가방에 넣기 | 가방이 가득 차면 골드만 잃는다 |
| 가격 `5` 를 코드에 직접 쓰기 | 기획자가 가격을 바꾸려면 코드를 고쳐야 한다. 데이터에 둔다 |

## 과제 5 — 테스트 먼저

[tests/dungeon_answers_test.lua](../tests/dungeon_answers_test.lua) 의 구성:

| 구역 | 검사 내용 |
|------|-----------|
| [0] | 새 Model·Controller 에 `print`/`io.`/`love.` 없음 |
| [과제 1] | 데이터에 퀘스트 존재, 1번 사용 시 미완료 → 2번 사용 시 완료 |
| [과제 2] | GameModel 없이 이벤트만으로 기록, 도망은 제외, View 문자열 |
| [과제 3] | 경계값 (10 → 미달성, 15 → 달성), 넘친 뒤에도 이벤트 한 번만, 로그 기록 |
| [과제 4] | 모드 진입·구매·잔액 부족·가방 가득·나가기, Controller 키 해석 |
| [통합] | 실제 데이터 + 자동 시연 입력 → 승리, 퀘스트 4개 완료, 골드 8 |

"테스트 먼저" 순서는 이렇게 진행한다.

1. 테스트를 쓰고 실행한다 → `require` 실패 또는 FAIL (아직 구현 없음)
2. 테스트가 통과할 만큼만 구현한다
3. 원본 `tests/dungeon_test.lua` 도 다시 돌려 **기존 56개가 그대로 통과**하는지 확인한다

> 이 답안은 원본 테스트 56개도 모두 통과한다. 상점·업적을 추가해도 기존 규칙이 깨지지 않았다는 증거다.
