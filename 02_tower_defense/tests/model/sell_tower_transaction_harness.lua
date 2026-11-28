local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local EconomyPolicy = require("03_game.economyPolicy")
local Enemy = require("03_game.enemy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local PlaceTowerTransaction =
    require("03_game.simulation.placeTowerTransaction")
local SellTowerTransaction =
    require("03_game.simulation.sellTowerTransaction")
local UpgradeTowerTransaction =
    require("03_game.simulation.upgradeTowerTransaction")

local function gridFingerprint(map)
    local values = {}
    for row = 1, map.rows do
        for col = 1, map.cols do
            values[#values + 1] = tostring(map.grid[row][col])
        end
    end
    return table.concat(values, ",")
end

local function pathFingerprint(path)
    local values = {}
    for _, node in ipairs(path or {}) do
        values[#values + 1] = node.col .. ":" .. node.row
    end
    return table.concat(values, ">")
end

local function towerFingerprint(tower)
    return table.concat({
        tostring(tower.id),
        tostring(tower.type),
        tostring(tower.x),
        tostring(tower.y),
        tostring(tower.level),
        tostring(tower.damage),
        tostring(tower.range),
        tostring(tower.fireRate),
        tostring(tower.slow),
        tostring(tower.slowDuration),
        tostring(tower.splash),
        tostring(tower.targetAir),
        tostring(tower.totalInvestment),
        tostring(tower.cooldown),
        tostring(tower.target),
    }, ":")
end

local function enemyFingerprint(enemy)
    return table.concat({
        tostring(enemy.id),
        tostring(enemy.x),
        tostring(enemy.y),
        tostring(enemy.progress),
        tostring(enemy.waypointIndex),
        tostring(enemy.flying),
        tostring(enemy.dead),
        tostring(enemy.reachedEnd),
        tostring(enemy._pendingPath),
    }, ":")
end

local function fingerprint(state)
    local towers = {}
    for _, tower in ipairs(state.towers) do
        towers[#towers + 1] = towerFingerprint(tower)
    end
    local enemies = {}
    for _, enemy in ipairs(state.enemies) do
        enemies[#enemies + 1] = enemyFingerprint(enemy)
    end
    return table.concat({
        state.phase,
        tostring(state.revision),
        tostring(state.tick),
        tostring(state.nextEntityId),
        gridFingerprint(state.map),
        pathFingerprint(state.map.currentPath),
        tostring(state.economy.gold),
        tostring(state.economy.lives),
        tostring(state.economy.totalSpent),
        tostring(state.economy.totalEarned),
        table.concat(towers, ";"),
        table.concat(enemies, ";"),
    }, "|")
end

local function newState(options)
    options = options or {}
    local map = GameMap.new({
        cols = options.cols or 5,
        rows = options.rows or 5,
        cellSize = 60,
        entryCol = options.entryCol or 3,
        entryRow = options.entryRow or 1,
        exitCol = options.exitCol or 3,
        exitRow = options.exitRow or 5,
    })
    return GameState.new({
        phase = options.phase or "build",
        map = map,
        economy = Economy.new(options.gold or 200, 20),
        enemies = {},
        towers = {},
        wave = options.wave or {},
        nextEntityId = options.nextEntityId or 1,
    })
end

local function placeCommand(id, towerType, col, row)
    return {
        id = id,
        type = "PLACE_TOWER",
        tick = 0,
        payload = {
            towerType = towerType,
            col = col,
            row = row,
        },
    }
end

local function sellCommand(id, towerId)
    return {
        id = id,
        type = "SELL_TOWER",
        tick = 0,
        payload = {towerId = towerId},
    }
end

local function placeTower(state, col, row, towerType)
    local processor = CommandProcessor.new(state, {
        PLACE_TOWER = PlaceTowerTransaction.handle,
    })
    processor:enqueue(placeCommand(1000 + state.nextEntityId,
        towerType or "gun", col, row))
    local result = processor:drain()[1]
    assert(result.accepted)
    return state.towers[#state.towers]
end

local function addGroundEnemy(state, id)
    local path = state.map:getPathPixels()
    local enemy = Enemy.new("normal", path, path[1], path[#path])
    enemy.id = id
    state.enemies[#state.enemies + 1] = enemy
    state.nextEntityId = math.max(state.nextEntityId, id + 1)
    return enemy
end

local function assertRejected(state, command, code)
    local before = fingerprint(state)
    local processor = CommandProcessor.new(state, {
        SELL_TOWER = SellTowerTransaction.handle,
    })
    processor:enqueue(command)
    local result = processor:drain()[1]

    assert(result.accepted == false)
    assert(result.code == code,
        "expected " .. code .. ", got " .. tostring(result.code))
    assert(result.revision == state.revision)
    assert(fingerprint(state) == before)
end

local function test_preview_and_commit_sell_tower_atomically()
    local state = newState()
    local tower = placeTower(state, 3, 3)
    local otherTower = placeTower(state, 1, 2, "slow")
    local enemy = addGroundEnemy(state, 20)
    local beforeX = enemy.x
    local beforeY = enemy.y
    local before = fingerprint(state)
    local preview = SellTowerTransaction.preview(
        state, sellCommand(1, tower.id)
    )

    assert(preview.accepted == true)
    assert(preview.code == "READY")
    assert(preview.towerId == tower.id)
    assert(preview.towerType == "gun")
    assert(preview.totalInvestment == 30)
    assert(preview.refund == 18)
    assert(preview.goldAfter == state.economy.gold + 18)
    assert(preview.totalEarnedAfter ==
        state.economy.totalEarned + 18)
    assert(preview.refundPolicy.refundRate == 0.6)
    assert(preview.refundPolicy.rounding == "round")
    assert(preview.grid[3][3] == GameMap.CELL_EMPTY)
    assert(#preview.joinPlans == 1)
    assert(fingerprint(state) == before)

    SellTowerTransaction.commit(state, preview)

    assert(#state.towers == 1)
    assert(state.towers[1] == otherTower)
    assert(state.map.grid[3][3] == GameMap.CELL_EMPTY)
    assert(state.map.grid[2][1] == GameMap.CELL_TOWER)
    assert(state.map.currentPath == state.map:getPath())
    assert(state.economy.gold == 138)
    assert(state.economy.totalSpent == 80)
    assert(state.economy.totalEarned == 218)
    assert(state.revision == 3)
    assert(enemy.x == beforeX and enemy.y == beforeY)
    assert(enemy._pendingPath ~= nil)
    print("[PASS] test_preview_and_commit_sell_tower_atomically")
end

local function test_sell_uses_successful_total_investment()
    local state = newState()
    local tower = placeTower(state, 3, 3)
    local processor = CommandProcessor.new(state, {
        UPGRADE_TOWER = UpgradeTowerTransaction.handle,
    })
    processor:enqueue({
        id = 10,
        type = "UPGRADE_TOWER",
        tick = 0,
        payload = {towerId = tower.id},
    })
    local upgradeResult = processor:drain()[1]
    assert(upgradeResult.accepted)
    assert(tower.totalInvestment == 70)

    local preview = SellTowerTransaction.preview(
        state, sellCommand(11, tower.id)
    )
    assert(preview.totalInvestment == 70)
    assert(preview.refund == 42)
    assert(tower:getSellValue() == preview.refund)
    SellTowerTransaction.commit(state, preview)

    assert(#state.towers == 0)
    assert(state.economy.gold == 172)
    assert(state.economy.totalSpent == 70)
    assert(state.economy.totalEarned == 242)
    print("[PASS] test_sell_uses_successful_total_investment")
end

local function test_rejections_preserve_complete_fingerprint()
    local invalidPhase = newState()
    placeTower(invalidPhase, 3, 3)
    invalidPhase.phase = "victory"
    assertRejected(
        invalidPhase,
        sellCommand(20, invalidPhase.towers[1].id),
        "INVALID_PHASE"
    )

    local malformed = newState()
    placeTower(malformed, 3, 3)
    assertRejected(malformed, {
        id = 21,
        type = "SELL_TOWER",
        tick = 0,
        payload = {towerId = "1"},
    }, "INVALID_COMMAND")

    local missing = newState()
    assertRejected(missing, sellCommand(22, 999), "TARGET_NOT_FOUND")
    print("[PASS] test_rejections_preserve_complete_fingerprint")
end

local function test_path_and_join_failures_are_atomic()
    local unsafe = newState()
    placeTower(unsafe, 3, 3)
    unsafe.enemies[1] = {id = 40, flying = false}
    assertRejected(
        unsafe,
        sellCommand(30, unsafe.towers[1].id),
        "NO_SAFE_JOIN"
    )

    local blocked = newState()
    for col = 1, 5 do
        blocked.map.grid[4][col] = GameMap.CELL_WALL
    end
    local towerX, towerY = blocked.map:cellToPixel(3, 3)
    blocked.map.grid[3][3] = GameMap.CELL_TOWER
    blocked.towers[1] = {
        id = 1,
        type = "gun",
        x = towerX,
        y = towerY,
        totalInvestment = 30,
    }
    assertRejected(blocked, sellCommand(31, 1), "PATH_BLOCKED")
    print("[PASS] test_path_and_join_failures_are_atomic")
end

local function test_duplicate_sale_pays_refund_once()
    local state = newState()
    local tower = placeTower(state, 3, 3)
    local processor = CommandProcessor.new(state, {
        SELL_TOWER = SellTowerTransaction.handle,
    })
    processor:enqueue(sellCommand(40, tower.id))
    local first = processor:drain()[1]

    assert(first.accepted == true)
    assert(first.code == "COMMITTED")
    assert(first.events[1].type == "TOWER_SOLD")
    assert(first.events[1].towerId == tower.id)
    assert(first.events[1].refund == 18)
    local goldAfter = state.economy.gold
    local earnedAfter = state.economy.totalEarned
    local before = fingerprint(state)

    processor:enqueue(sellCommand(41, tower.id))
    local second = processor:drain()[1]
    assert(second.accepted == false)
    assert(second.code == "TARGET_NOT_FOUND")
    assert(state.economy.gold == goldAfter)
    assert(state.economy.totalEarned == earnedAfter)
    assert(fingerprint(state) == before)
    print("[PASS] test_duplicate_sale_pays_refund_once")
end

local function test_public_mutation_stale_and_consumed_previews_are_rejected()
    local mutated = newState()
    local tower = placeTower(mutated, 3, 3)
    local preview = SellTowerTransaction.preview(
        mutated, sellCommand(50, tower.id)
    )
    local before = fingerprint(mutated)
    preview.refund = 1
    local ok, message = pcall(function()
        SellTowerTransaction.commit(mutated, preview)
    end)
    assert(not ok)
    assert(tostring(message):find("preview data changed", 1, true))
    assert(fingerprint(mutated) == before)

    local stale = newState()
    tower = placeTower(stale, 3, 3)
    preview = SellTowerTransaction.preview(
        stale, sellCommand(51, tower.id)
    )
    tower.totalInvestment = 31
    before = fingerprint(stale)
    ok, message = pcall(function()
        SellTowerTransaction.commit(stale, preview)
    end)
    assert(not ok)
    assert(tostring(message):find("transaction inputs changed", 1, true))
    assert(fingerprint(stale) == before)

    local consumed = newState()
    tower = placeTower(consumed, 3, 3)
    preview = SellTowerTransaction.preview(
        consumed, sellCommand(52, tower.id)
    )
    SellTowerTransaction.commit(consumed, preview)
    before = fingerprint(consumed)
    ok, message = pcall(function()
        SellTowerTransaction.commit(consumed, preview)
    end)
    assert(not ok)
    assert(tostring(message):find("already been committed", 1, true))
    assert(fingerprint(consumed) == before)
    print("[PASS] test_public_mutation_stale_and_consumed_previews_are_rejected")
end

local function test_policy_change_rejects_stale_preview()
    local state = newState()
    local tower = placeTower(state, 3, 3)
    local preview = SellTowerTransaction.preview(
        state, sellCommand(60, tower.id)
    )
    local before = fingerprint(state)
    local originalRate = EconomyPolicy.wall.refundRate
    local ok, message = pcall(function()
        EconomyPolicy.wall.refundRate = 0.5
        SellTowerTransaction.commit(state, preview)
    end)
    EconomyPolicy.wall.refundRate = originalRate

    assert(not ok)
    assert(tostring(message):find("tower refund policy changed", 1, true))
    assert(fingerprint(state) == before)
    print("[PASS] test_policy_change_rejects_stale_preview")
end

local function test_wave_phase_allows_sale()
    local state = newState({phase = "wave"})
    local tower = placeTower(state, 3, 3)
    local processor = CommandProcessor.new(state, {
        SELL_TOWER = SellTowerTransaction.handle,
    })
    processor:enqueue(sellCommand(70, tower.id))
    local result = processor:drain()[1]

    assert(result.accepted == true)
    assert(state.phase == "wave")
    assert(#state.towers == 0)
    print("[PASS] test_wave_phase_allows_sale")
end

test_preview_and_commit_sell_tower_atomically()
test_sell_uses_successful_total_investment()
test_rejections_preserve_complete_fingerprint()
test_path_and_join_failures_are_atomic()
test_duplicate_sale_pays_refund_once()
test_public_mutation_stale_and_consumed_previews_are_rejected()
test_policy_change_rejects_stale_preview()
test_wave_phase_allows_sale()
print("\n=== All sell_tower_transaction_harness tests passed ===")
