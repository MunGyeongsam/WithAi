-- dungeon_answers_test.lua  [과제 5]
-- 예제 6 연습 과제 1~4 모범 답안의 헤드리스 테스트. "테스트 먼저" 순서로 쓴 것이다.
-- 실행: lua lua_tuto/mvc/basics/tests/dungeon_answers_test.lua   (luajit 도 가능)

local here = (arg and arg[0] or ""):match("(.*[/\\])") or "./"
local root = here .. "../06_dungeon_answers/"
package.path = root .. "?.lua;" .. package.path

local EventBus = require("models.event_bus")
local KillListModel = require("models.kill_list_model")
local AchievementModel = require("models.achievement_model")
local GameModel = require("models.game_model")
local data = require("data.dungeon_data")

local KillListView = require("views.kill_list_view")
local ShopView = require("views.shop_view")
local LogView = require("views.log_view")
local CommandView = require("views.command_view")

local InputRouter = require("controllers.input_router")
local ExploreController = require("controllers.explore_controller")
local ShopController = require("controllers.shop_controller")

local passed, failed = 0, 0
local function check(name, cond)
  if cond then
    passed = passed + 1
    print("  ok   - " .. name)
  else
    failed = failed + 1
    print("  FAIL - " .. name)
  end
end

local function contains(lines, text)
  for _, line in ipairs(lines or {}) do
    if line:find(text, 1, true) then
      return true
    end
  end
  return false
end

local function newGame(rooms, extra)
  extra = extra or {}
  return GameModel.new({
    player = { name = "테스터", maxHp = 10, attack = 5 },
    inventoryCapacity = extra.capacity or 2,
    logLimit = 5,
    rooms = rooms,
    quests = extra.quests or {},
    achievements = extra.achievements,
  })
end

local function enemy(name, gold)
  return { kind = "enemy", enemy = { name = name, hp = 5, attack = 1, gold = gold or 0 } }
end
local POTION = { kind = "item", item = { name = "물약", kind = "potion", power = 5 } }
local SHOP = { kind = "shop", price = 5, item = { name = "물약", kind = "potion", power = 5 } }
local EXIT = { kind = "exit" }

-- ── 0. 디커플링: 새로 만든 Model/Controller 도 출력 코드 없음 ───────────────
print("[0] 디커플링")
for _, path in ipairs({
  "models/kill_list_model.lua", "models/achievement_model.lua",
  "models/game_model.lua", "models/player_model.lua", "controllers/shop_controller.lua",
}) do
  local file = assert(io.open(root .. path, "r"), "파일 없음: " .. path)
  local clean = true
  for line in file:lines() do
    local code = line:gsub("%-%-.*$", "")
    if code:find("print%s*%(") or code:find("io%.") or code:find("love%.") then
      clean = false
    end
  end
  file:close()
  check(path, clean)
end

-- ── 과제 1: 데이터만으로 퀘스트 추가 ────────────────────────────────────────
print("[과제 1] 아이템 2번 사용 퀘스트")
do
  local found
  for _, q in ipairs(data.quests) do
    if q.event == "item_used" then
      found = q
    end
  end
  check("데이터에 item_used 퀘스트가 있다", found ~= nil and found.needed == 2)

  local g = newGame({ POTION, POTION }, {
    capacity = 4,
    quests = { { id = "user", text = "아이템 2번 사용", event = "item_used", needed = 2 } },
  })
  g:explore()
  g:explore()
  g:openInventory()
  g:useItem(1)
  check("1번 사용 → 아직 미완료", g.quests.quests[1].progress == 1 and not g.quests.quests[1].done)
  g:openInventory()
  g:useItem(1)
  check("2번 사용 → 완료", g.quests.quests[1].done)
end

-- ── 과제 2: 처치 목록 ───────────────────────────────────────────────────────
print("[과제 2] KillListModel / KillListView")
do
  local bus = EventBus.new()
  local kills = KillListModel.new(bus)
  bus:emit("enemy_killed", { name = "쥐", gold = 1 })
  bus:emit("fled", { name = "박쥐" })
  check("GameModel 없이 이벤트만으로 기록, 도망은 제외", kills:count() == 1 and kills.kills[1] == "쥐")

  local g = newGame({ enemy("쥐"), enemy("늑대"), EXIT })
  check("View: 처치 전 '(아직 없음)'", contains(KillListView.new():lines(g), "아직 없음"))
  g:explore()
  g:attack()
  g:explore()
  g:attack()
  check("처치 순서대로 기록", g.kills.kills[1] == "쥐" and g.kills.kills[2] == "늑대")
  check("View: 이름과 마리 수", contains(KillListView.new():lines(g), "쥐, 늑대  (2마리)"))
end

-- ── 과제 3: 업적 ────────────────────────────────────────────────────────────
print("[과제 3] AchievementModel")
do
  local defs = { { id = "rich", text = "골드 15", event = "enemy_killed", field = "gold", goal = 15 } }
  local bus = EventBus.new()
  local model = AchievementModel.new(bus, defs)
  local unlocked = 0
  bus:on("achievement_unlocked", function()
    unlocked = unlocked + 1
  end)
  bus:emit("enemy_killed", { gold = 10 })
  check("14 이하에서는 미달성", not model.achievements[1].done)
  bus:emit("enemy_killed", { gold = 5 })
  bus:emit("enemy_killed", { gold = 5 })
  check("15 도달 시 달성, 이벤트는 한 번만", model.achievements[1].done and unlocked == 1)

  local g = newGame({ enemy("쥐", 10), enemy("늑대", 5), EXIT }, { achievements = defs })
  g:explore()
  g:attack()
  g:explore()
  g:attack()
  local last = g.log.entries[#g.log.entries]
  check("게임 안에서 달성 → 로그에 원본 이벤트", last.type == "achievement_unlocked")
  check("LogView: 업적 문장", contains(LogView.new():lines(g), "업적 달성: 골드 15"))
  check("achievements 데이터가 없어도 게임 생성 가능", newGame({ EXIT }).achievements ~= nil)
end

-- ── 과제 4: 상점 ────────────────────────────────────────────────────────────
print("[과제 4] 상점")
do
  local g = newGame({ enemy("쥐", 12), SHOP, EXIT })
  check("상점 밖에서 구매 불가", g:buy() == false)
  check("ShopView: 상점 밖에서는 숨김", ShopView.new():lines(g) == nil)
  g:explore()
  g:attack()
  g:explore()
  check("상점 방 → shop 모드", g.mode == "shop" and g.shop.price == 5)
  check("ShopView: 가격과 보유 골드", contains(ShopView.new():lines(g), "5 골드") and contains(ShopView.new():lines(g), "보유 골드 12"))
  check("CommandView: 상점 안내", contains(CommandView.new():lines(g), "b: 구매"))

  check("구매 성공: 골드 -5, 가방 +1", g:buy() and g.player.gold == 7 and #g.inventory.items == 1)
  check("두 번째 구매", g:buy() and g.player.gold == 2 and #g.inventory.items == 2)
  local ok, err = g:buy()
  check("골드 부족 → 거부, 골드 그대로", ok == false and err:find("골드", 1, true) and g.player.gold == 2)
  check("상점에서 탐험 불가", g:explore() == false)
  check("나가기 → explore, 상점 정보 제거", g:leaveShop() and g.mode == "explore" and g.shop == nil)
  g:explore()
  check("출구 도달", g.mode == "victory")
end

do
  local g = newGame({ enemy("쥐", 20), POTION, POTION, SHOP })
  g:explore()
  g:attack()
  g:explore()
  g:explore()
  g:explore()
  local ok, err = g:buy()
  check("가방 가득 → 거부, 골드를 빼지 않음", ok == false and err:find("가방", 1, true) and g.player.gold == 20)
end

do
  local notices = {}
  local fakeView = {
    showNotice = function(_, msg)
      notices[#notices + 1] = msg
    end,
    render = function() end,
  }
  local g = newGame({ enemy("쥐", 5), SHOP, EXIT })
  g:explore()
  g:attack()
  local router = InputRouter.new(g, fakeView, { explore = ExploreController.new(), shop = ShopController.new() })
  router:handle("n")
  router:handle("a")
  check("ShopController: 모르는 키 → 알림", notices[#notices]:find("b / l", 1, true) ~= nil)
  router:handle("b")
  check("ShopController: b → 구매", g.player.gold == 0 and #g.inventory.items == 1)
  router:handle("l")
  check("ShopController: l → 나가기", g.mode == "explore")
end

-- ── 실제 데이터: 자동 시연과 같은 입력으로 끝까지 ───────────────────────────
print("[통합] 실제 데이터 + main.lua 자동 시연 입력")
do
  local g = GameModel.new(data)
  local script = { "n", "a", "a", "n", "n", "i", "1", "a", "a", "a", "a", "n", "i", "1",
    "n", "x", "a", "a", "a", "a", "n", "r", "n", "b", "b", "l", "n" }
  local router = InputRouter.new(g, { showNotice = function() end, render = function() end }, {
    explore = ExploreController.new(),
    battle = require("controllers.battle_controller").new(),
    inventory = require("controllers.inventory_controller").new(),
    shop = ShopController.new(),
  })
  for _, input in ipairs(script) do
    router:handle(input)
  end
  check("승리", g.mode == "victory")
  check("퀘스트 4개 모두 완료", g.quests:countDone() == 4)
  check("업적 달성", g.achievements.achievements[1].done)
  check("처치 3마리, 골드 18 - 10 = 8, 물약 2개", g.kills:count() == 3 and g.player.gold == 8 and #g.inventory.items == 2)
end

print(string.format("\n결과: %d 통과, %d 실패", passed, failed))
if failed > 0 then
  os.exit(1)
end
