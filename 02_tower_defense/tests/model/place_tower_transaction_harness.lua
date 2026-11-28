local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local Enemy = require("03_game.enemy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local PlaceTowerTransaction =
    require("03_game.simulation.placeTowerTransaction")

local function fingerprintGrid(grid, rows, cols)
    local values = {}
    for row = 1, rows do
        for col = 1, cols do
            values[#values + 1] = tostring(grid[row][col])
        end
    end
    return table.concat(values, ",")
end

local function fingerprintPath(path)
    if path == nil then return "nil" end
    local values = {}
    for _, node in ipairs(path) do
        values[#values + 1] = node.col .. ":" .. node.row
    end
    return table.concat(values, ">")
end

local function fingerprint(state)
    local towerValues = {}
    local enemyValues = {}
    for _, tower in ipairs(state.towers) do
        towerValues[#towerValues + 1] = table.concat({
            tostring(tower.id), tostring(tower.type),
            tostring(tower.x), tostring(tower.y),
        }, ":")
    end
    for _, enemy in ipairs(state.enemies) do
        enemyValues[#enemyValues + 1] = table.concat({
            tostring(enemy.id), tostring(enemy.x), tostring(enemy.y),
            tostring(enemy.progress), tostring(enemy.flying),
            tostring(enemy.dead), tostring(enemy.reachedEnd),
        }, ":")
    end
    return table.concat({
        tostring(state.revision),
        tostring(state.tick),
        tostring(state.nextEntityId),
        state.phase,
        fingerprintGrid(state.map.grid, state.map.rows, state.map.cols),
        fingerprintPath(state.map.currentPath),
        tostring(state.economy.gold),
        tostring(state.economy.lives),
        tostring(state.economy.totalSpent),
        tostring(state.economy.totalEarned),
        table.concat(towerValues, ";"),
        table.concat(enemyValues, ";"),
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
        enemies = options.enemies or {},
        towers = options.towers or {},
        wave = options.wave or {},
        nextEntityId = options.nextEntityId,
    })
end

local function command(id, towerType, col, row, tick)
    return {
        id = id,
        type = "PLACE_TOWER",
        tick = tick or 0,
        payload = {
            towerType = towerType,
            col = col,
            row = row,
        },
    }
end

local function assertRejected(code, state, queuedCommand)
    local before = fingerprint(state)
    local processor = CommandProcessor.new(state, {
        PLACE_TOWER = PlaceTowerTransaction.handle,
    })
    processor:enqueue(queuedCommand)
    local result = processor:drain()[1]

    assert(result.accepted == false)
    assert(result.code == code,
        "expected " .. code .. ", got " .. tostring(result.code))
    assert(result.revision == state.revision)
    assert(fingerprint(state) == before)
end

local function test_preview_is_read_only_and_contains_tower_info()
    local state = newState()
    local before = fingerprint(state)
    local preview = PlaceTowerTransaction.preview(
        state, command(1, "rocket", 1, 2)
    )

    assert(preview.accepted == true)
    assert(preview.code == "READY")
    assert(preview.towerType == "rocket")
    assert(preview.cost == 80)
    assert(preview.entityId == 1)
    assert(preview.x == 30 and preview.y == 90)
    assert(preview.grid ~= state.map.grid)
    assert(preview.grid[2][1] == GameMap.CELL_TOWER)
    assert(fingerprint(state) == before)
    print("[PASS] test_preview_is_read_only_and_contains_tower_info")
end

local function test_commit_updates_all_transaction_fields_once()
    local state = newState({nextEntityId = 9})
    local processor = CommandProcessor.new(state, {
        PLACE_TOWER = PlaceTowerTransaction.handle,
    })
    processor:enqueue(command(2, "slow", 1, 2, 4))
    local result = processor:drain()[1]

    assert(result.accepted == true)
    assert(result.code == "COMMITTED")
    assert(result.revision == 1)
    assert(state.revision == 1)
    assert(state.nextEntityId == 10)
    assert(#state.towers == 1)
    assert(state.towers[1].id == 9)
    assert(state.towers[1].type == "slow")
    assert(state.towers[1].totalInvestment == 50)
    assert(state.map.grid[2][1] == GameMap.CELL_TOWER)
    assert(state.economy.gold == 150)
    assert(state.economy.totalSpent == 50)
    assert(#state.map.currentPath > 0)
    assert(#result.events == 1)
    assert(result.events[1].type == "TOWER_PLACED")
    assert(result.events[1].tower == state.towers[1])
    assert(result.events[1].entityId == 9)
    print("[PASS] test_commit_updates_all_transaction_fields_once")
end

local function test_explicit_rejection_codes_preserve_state()
    local invalidPhase = newState({phase = "victory", gold = 0})
    assertRejected(
        "INVALID_PHASE",
        invalidPhase,
        command(10, "missing", 0, 0)
    )

    local malformed = newState()
    assertRejected("INVALID_COMMAND", malformed, {
        id = 11,
        type = "PLACE_TOWER",
        tick = 0,
        payload = {col = 1, row = 2},
    })

    local unknownType = newState()
    assertRejected(
        "INVALID_TOWER_TYPE",
        unknownType,
        command(12, "laser", 1, 2)
    )

    local invalidCells = {0, 0 / 0, math.huge, 1.5}
    for index, invalidCell in ipairs(invalidCells) do
        local state = newState()
        assertRejected(
            "INVALID_CELL",
            state,
            command(20 + index, "gun", invalidCell, 2)
        )
    end

    local occupied = newState({gold = 0})
    assertRejected(
        "CELL_OCCUPIED",
        occupied,
        command(30, "gun", 3, 1)
    )

    local poor = newState({gold = 29})
    assertRejected(
        "INSUFFICIENT_GOLD",
        poor,
        command(31, "gun", 1, 2)
    )

    local blocked = newState({
        cols = 3,
        rows = 3,
        entryCol = 2,
        entryRow = 1,
        exitCol = 2,
        exitRow = 3,
    })
    assert(blocked.map:placeWall(1, 2))
    assert(blocked.map:placeWall(3, 2))
    assertRejected(
        "PATH_BLOCKED",
        blocked,
        command(32, "gun", 2, 2)
    )

    local unsafe = newState({enemies = {{id = 1}}})
    assertRejected(
        "NO_SAFE_JOIN",
        unsafe,
        command(33, "gun", 1, 2)
    )
    print("[PASS] test_explicit_rejection_codes_preserve_state")
end

local function test_wave_phase_allows_safe_tower_placement()
    local state = newState({phase = "wave"})
    local processor = CommandProcessor.new(state, {
        PLACE_TOWER = PlaceTowerTransaction.handle,
    })
    processor:enqueue(command(40, "gun", 1, 2))
    local result = processor:drain()[1]

    assert(result.accepted == true)
    assert(state.phase == "wave")
    assert(#state.towers == 1)
    print("[PASS] test_wave_phase_allows_safe_tower_placement")
end

local function test_stale_and_consumed_previews_cannot_commit()
    local stale = newState()
    local stalePreview = PlaceTowerTransaction.preview(
        stale, command(50, "gun", 1, 2)
    )
    stale.revision = 3
    local before = fingerprint(stale)
    local ok, message = pcall(function()
        PlaceTowerTransaction.commit(stale, stalePreview)
    end)
    assert(ok == false)
    assert(tostring(message):find("revision changed", 1, true) ~= nil)
    assert(fingerprint(stale) == before)

    local consumed = newState()
    local consumedPreview = PlaceTowerTransaction.preview(
        consumed, command(51, "gun", 1, 2)
    )
    PlaceTowerTransaction.commit(consumed, consumedPreview)
    before = fingerprint(consumed)
    ok, message = pcall(function()
        PlaceTowerTransaction.commit(consumed, consumedPreview)
    end)
    assert(ok == false)
    assert(tostring(message):find("already been committed", 1, true) ~= nil)
    assert(fingerprint(consumed) == before)
    print("[PASS] test_stale_and_consumed_previews_cannot_commit")
end

local function test_changed_inputs_and_public_preview_are_rejected()
    local changedInput = newState()
    local preview = PlaceTowerTransaction.preview(
        changedInput, command(60, "gun", 1, 2)
    )
    changedInput.towers[#changedInput.towers + 1] = {id = 100}
    local before = fingerprint(changedInput)
    local ok, message = pcall(function()
        PlaceTowerTransaction.commit(changedInput, preview)
    end)
    assert(ok == false)
    assert(tostring(message):find("transaction inputs changed", 1, true) ~= nil)
    assert(fingerprint(changedInput) == before)

    local mutatedPreviewState = newState()
    preview = PlaceTowerTransaction.preview(
        mutatedPreviewState, command(61, "gun", 1, 2)
    )
    preview.towerType = "rocket"
    before = fingerprint(mutatedPreviewState)
    ok, message = pcall(function()
        PlaceTowerTransaction.commit(mutatedPreviewState, preview)
    end)
    assert(ok == false)
    assert(tostring(message):find("preview data changed", 1, true) ~= nil)
    assert(fingerprint(mutatedPreviewState) == before)
    print("[PASS] test_changed_inputs_and_public_preview_are_rejected")
end

local function test_safe_enemy_join_is_planned_without_mutating_enemy()
    local state = newState({nextEntityId = 2})
    local path = state.map:getPathPixels()
    local enemy = Enemy.new("normal", path, path[1], path[#path])
    enemy.id = 1
    state.enemies[#state.enemies + 1] = enemy
    local preview = PlaceTowerTransaction.preview(
        state, command(70, "gun", 3, 3)
    )

    assert(preview.accepted == true)
    assert(#preview.reroutes == 1)
    assert(preview.reroutes[1] > 0)
    assert(state.map.grid[3][3] == GameMap.CELL_EMPTY)
    assert(enemy.progress == 0 and enemy.x == 150 and enemy.y == 30)
    print("[PASS] test_safe_enemy_join_is_planned_without_mutating_enemy")
end

test_preview_is_read_only_and_contains_tower_info()
test_commit_updates_all_transaction_fields_once()
test_explicit_rejection_codes_preserve_state()
test_wave_phase_allows_safe_tower_placement()
test_stale_and_consumed_previews_cannot_commit()
test_changed_inputs_and_public_preview_are_rejected()
test_safe_enemy_join_is_planned_without_mutating_enemy()
print("\n=== All place_tower_transaction_harness tests passed ===")
