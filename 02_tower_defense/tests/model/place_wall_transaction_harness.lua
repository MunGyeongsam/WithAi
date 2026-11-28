local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local Enemy = require("03_game.enemy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local PlaceWallTransaction = require("03_game.simulation.placeWallTransaction")

local WALL_COST = 5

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
    local waveQueue = state.wave.spawnQueue or {}
    local enemyValues = {}
    local towerValues = {}
    for _, enemy in ipairs(state.enemies) do
        enemyValues[#enemyValues + 1] = table.concat({
            tostring(enemy.id), tostring(enemy.x), tostring(enemy.y),
            tostring(enemy.hp), tostring(enemy.waypointIndex),
            tostring(enemy.progress), tostring(enemy.flying),
            tostring(enemy.dead), tostring(enemy.reachedEnd),
        }, ":")
    end
    for _, tower in ipairs(state.towers) do
        towerValues[#towerValues + 1] = table.concat({
            tostring(tower.id), tostring(tower.type), tostring(tower.x),
            tostring(tower.y), tostring(tower.level), tostring(tower.cooldown),
            tostring(tower.target),
        }, ":")
    end
    return table.concat({
        tostring(state.revision),
        tostring(state.tick),
        state.phase,
        tostring(state.nextEntityId),
        tostring(state.map.rows),
        tostring(state.map.cols),
        tostring(state.map.cellSize),
        tostring(state.map.entryCol),
        tostring(state.map.entryRow),
        tostring(state.map.exitCol),
        tostring(state.map.exitRow),
        fingerprintGrid(state.map.grid, state.map.rows, state.map.cols),
        fingerprintPath(state.map.currentPath),
        tostring(state.economy.gold),
        tostring(state.economy.lives),
        tostring(state.economy.totalSpent),
        tostring(state.economy.totalEarned),
        table.concat(enemyValues, ";"),
        table.concat(towerValues, ";"),
        tostring(state.wave.currentWave),
        tostring(#waveQueue),
        tostring(state.wave.spawnTimer),
        tostring(state.wave.spawning),
        tostring(state.wave.allWavesComplete),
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
    local economy = Economy.new(options.gold or 50, 20)
    return GameState.new({
        map = map,
        economy = economy,
        enemies = options.enemies or {},
        towers = {},
        wave = options.wave or {},
        phase = options.phase or "build",
    })
end

local function command(id, col, row, tick)
    return {
        id = id,
        type = "PLACE_WALL",
        tick = tick or 0,
        payload = {col = col, row = row},
    }
end

local function addGroundEnemy(state, id)
    local path = state.map:getPathPixels()
    local enemy = Enemy.new("normal", path, path[1], path[#path])
    enemy.id = id
    state.enemies[#state.enemies + 1] = enemy
    state.nextEntityId = id + 1
    return enemy
end

local function assertRejected(code, state, queuedCommand)
    local before = fingerprint(state)
    local processor = CommandProcessor.new(state, {
        PLACE_WALL = PlaceWallTransaction.handle,
    })
    processor:enqueue(queuedCommand)
    local result = processor:drain()[1]

    assert(result.accepted == false)
    assert(result.code == code, "expected " .. code .. ", got " .. tostring(result.code))
    assert(result.revision == state.revision)
    assert(fingerprint(state) == before)
    return true
end

local function test_preview_uses_value_copy_without_mutation()
    local state = newState()
    local before = fingerprint(state)

    local preview = PlaceWallTransaction.preview(state, command(1, 1, 2))

    assert(preview.accepted == true)
    assert(preview.grid ~= state.map.grid)
    assert(preview.grid[2][1] == GameMap.CELL_WALL)
    assert(preview.path)
    assert(preview.cost == WALL_COST)
    assert(fingerprint(state) == before)
    print("[PASS] test_preview_uses_value_copy_without_mutation")
    return true
end

local function test_non_finite_and_nan_cells_are_rejected()
    local invalidCells = {0 / 0, math.huge, -math.huge}
    for index, invalidCell in ipairs(invalidCells) do
        local state = newState()
        assertRejected(
            "INVALID_CELL",
            state,
            command(100 + index, invalidCell, 2)
        )
    end
    print("[PASS] test_non_finite_and_nan_cells_are_rejected")
    return true
end

local function test_commit_updates_wall_path_economy_and_revision_once()
    local state = newState()
    local processor = CommandProcessor.new(state, {
        PLACE_WALL = PlaceWallTransaction.handle,
    })
    processor:enqueue(command(1, 3, 2, 4))
    local result = processor:drain()[1]

    assert(result.accepted == true)
    assert(result.code == "COMMITTED")
    assert(result.revision == 1)
    assert(state.revision == 1)
    assert(state.map.grid[2][3] == GameMap.CELL_WALL)
    assert(state.economy.gold == 45)
    assert(state.economy.totalSpent == WALL_COST)
    assert(#state.map.currentPath > 5)
    assert(#result.events == 1 and result.events[1].type == "WALL_PLACED")
    print("[PASS] test_commit_updates_wall_path_economy_and_revision_once")
    return true
end

local function test_stale_preview_cannot_commit()
    local state = newState()
    local preview = PlaceWallTransaction.preview(state, command(20, 1, 2))
    assert(preview.accepted == true)

    state.revision = 9
    local before = fingerprint(state)
    local ok, message = pcall(function()
        PlaceWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("revision changed", 1, true) ~= nil)
    assert(fingerprint(state) == before)
    print("[PASS] test_stale_preview_cannot_commit")
    return true
end

local function test_same_revision_input_change_invalidates_preview()
    local state = newState()
    local preview = PlaceWallTransaction.preview(state, command(22, 1, 2))
    assert(preview.accepted == true)

    state.map.entryCol = 2
    local before = fingerprint(state)
    local ok, message = pcall(function()
        PlaceWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("transaction inputs changed", 1, true) ~= nil)
    assert(fingerprint(state) == before)
    print("[PASS] test_same_revision_input_change_invalidates_preview")
    return true
end

local function test_large_gold_change_with_same_string_is_rejected()
    local state = newState({gold = 100000000000000000000})
    local preview = PlaceWallTransaction.preview(state, command(24, 1, 2))
    local changedGold = 100000000000000016384
    assert(changedGold ~= state.economy.gold)
    assert(tostring(changedGold) == tostring(state.economy.gold))

    state.economy.gold = changedGold
    local ok, message = pcall(function()
        PlaceWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("transaction inputs changed", 1, true) ~= nil)
    assert(state.economy.gold == changedGold)
    assert(state.revision == 0)
    assert(state.map.grid[2][1] == GameMap.CELL_EMPTY)
    print("[PASS] test_large_gold_change_with_same_string_is_rejected")
    return true
end

local function test_preview_cannot_be_committed_twice()
    local state = newState()
    local preview = PlaceWallTransaction.preview(state, command(21, 1, 2))
    PlaceWallTransaction.commit(state, preview)
    local before = fingerprint(state)
    local ok, message = pcall(function()
        PlaceWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("already been committed", 1, true) ~= nil)
    assert(fingerprint(state) == before)
    print("[PASS] test_preview_cannot_be_committed_twice")
    return true
end

local function test_non_finite_economy_state_is_asserted_before_commit()
    local invalidGold = {0 / 0, math.huge, -math.huge}
    for _, gold in ipairs(invalidGold) do
        local state = newState()
        state.economy.gold = gold
        local beforeGrid = fingerprintGrid(
            state.map.grid,
            state.map.rows,
            state.map.cols
        )
        local ok, message = pcall(function()
            PlaceWallTransaction.preview(state, command(25, 1, 2))
        end)

        assert(ok == false)
        assert(tostring(message):find("economy gold must be finite", 1, true))
        assert(state.revision == 0)
        assert(fingerprintGrid(state.map.grid, state.map.rows, state.map.cols)
            == beforeGrid)
    end
    print("[PASS] test_non_finite_economy_state_is_asserted_before_commit")
    return true
end

local function test_unrepresentable_commit_deltas_preserve_state()
    local fixtures = {
        {
            name = "gold",
            configure = function(state)
                state.economy.gold = 100000000000000000000
            end,
            expected = "gold subtraction is not representable",
        },
        {
            name = "totalSpent",
            configure = function(state)
                state.economy.totalSpent = 100000000000000000000
            end,
            expected = "totalSpent addition is not representable",
        },
        {
            name = "revision",
            configure = function(state)
                state.revision = 9007199254740992
            end,
            expected = "revision increment is not representable",
        },
    }

    for _, fixture in ipairs(fixtures) do
        local state = newState()
        fixture.configure(state)
        local preview = PlaceWallTransaction.preview(
            state,
            command(26, 1, 2)
        )
        local before = fingerprint(state)
        local ok, message = pcall(function()
            PlaceWallTransaction.commit(state, preview)
        end)

        assert(ok == false, fixture.name .. " should reject")
        assert(tostring(message):find(fixture.expected, 1, true))
        assert(fingerprint(state) == before)
    end
    print("[PASS] test_unrepresentable_commit_deltas_preserve_state")
    return true
end

local function test_mutated_public_preview_cannot_commit()
    local state = newState()
    local preview = PlaceWallTransaction.preview(state, command(23, 1, 2))
    preview.cost = "not a number"
    local before = fingerprint(state)
    local ok, message = pcall(function()
        PlaceWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("preview data changed", 1, true) ~= nil)
    assert(fingerprint(state) == before)
    print("[PASS] test_mutated_public_preview_cannot_commit")
    return true
end

local function test_mutated_reroute_preview_cannot_commit()
    local state = newState()
    addGroundEnemy(state, 1)
    local preview = PlaceWallTransaction.preview(state, command(28, 3, 3))
    preview.reroutes[1] = preview.reroutes[1] + 1
    local before = fingerprint(state)

    local ok, message = pcall(function()
        PlaceWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("preview data changed", 1, true) ~= nil)
    assert(fingerprint(state) == before)
    print("[PASS] test_mutated_reroute_preview_cannot_commit")
    return true
end

local function test_enemy_movement_invalidates_reroute_preview()
    local state = newState()
    local enemy = addGroundEnemy(state, 1)
    local preview = PlaceWallTransaction.preview(state, command(29, 3, 3))
    enemy.x = enemy.x + 1
    local before = fingerprint(state)

    local ok, message = pcall(function()
        PlaceWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("transaction inputs changed", 1, true) ~= nil)
    assert(fingerprint(state) == before)
    print("[PASS] test_enemy_movement_invalidates_reroute_preview")
    return true
end

local function test_invalid_phase_has_highest_priority()
    local state = newState({phase = "gameover"})
    state.economy.gold = 0
    assertRejected("INVALID_PHASE", state, command(2, 0, 2))
    print("[PASS] test_invalid_phase_has_highest_priority")
    return true
end

local function test_invalid_shape_preserves_state()
    local state = newState()
    assertRejected("INVALID_COMMAND", state, {
        id = 3,
        type = "PLACE_WALL",
        tick = 0,
        payload = {},
    })
    print("[PASS] test_invalid_shape_preserves_state")
    return true
end

local function test_out_of_range_cell_precedes_occupancy_and_gold()
    local state = newState({gold = 0})
    assertRejected("INVALID_CELL", state, command(4, 0, 2))
    assertRejected("INVALID_CELL", state, command(5, 1.5, 2))
    print("[PASS] test_out_of_range_cell_precedes_occupancy_and_gold")
    return true
end

local function test_occupied_cell_precedes_gold()
    local state = newState({gold = 0})
    assertRejected("CELL_OCCUPIED", state, command(6, 3, 1))
    print("[PASS] test_occupied_cell_precedes_gold")
    return true
end

local function test_insufficient_gold_precedes_path()
    local state = newState({cols = 3, rows = 3, entryCol = 2, entryRow = 1,
        exitCol = 2, exitRow = 3, gold = 0})
    assertRejected("INSUFFICIENT_GOLD", state, command(7, 2, 2))
    print("[PASS] test_insufficient_gold_precedes_path")
    return true
end

local function test_blocked_path_preserves_every_state_field()
    local state = newState({cols = 3, rows = 3, entryCol = 2, entryRow = 1,
        exitCol = 2, exitRow = 3})
    assert(state.map:placeWall(1, 2))
    assert(state.map:placeWall(3, 2))

    assertRejected("PATH_BLOCKED", state, command(8, 2, 2))
    print("[PASS] test_blocked_path_preserves_every_state_field")
    return true
end

local function test_unsafe_enemy_join_rejects_transaction()
    local state = newState({enemies = {{id = 1}}})
    assertRejected("NO_SAFE_JOIN", state, command(9, 1, 2))
    print("[PASS] test_unsafe_enemy_join_rejects_transaction")
    return true
end

local function test_safe_enemy_join_allows_transaction()
    local state = newState()
    addGroundEnemy(state, 1)
    local preview = PlaceWallTransaction.preview(state, command(27, 3, 3))

    assert(preview.accepted == true)
    assert(preview.code == "READY")
    print("[PASS] test_safe_enemy_join_allows_transaction")
    return true
end

local function test_current_segment_occupancy_rejects_transaction()
    local state = newState()
    local enemy = addGroundEnemy(state, 1)
    local target = enemy.waypoints[enemy.waypointIndex + 1]
    assert(target.x == 150 and target.y == 90)
    local before = fingerprint(state)

    local preview = PlaceWallTransaction.preview(state, command(30, 3, 2))

    assert(preview.accepted == false)
    assert(preview.code == "ENEMY_OCCUPIES_CELL")
    assert(fingerprint(state) == before)
    print("[PASS] test_current_segment_occupancy_rejects_transaction")
end

local function test_processor_commits_before_subsequent_simulation()
    local state = newState()
    local trace = {}
    local processor = CommandProcessor.new(state, {
        PLACE_WALL = function(currentState, queuedCommand)
            trace[#trace + 1] = "command"
            return PlaceWallTransaction.handle(currentState, queuedCommand)
        end,
    })

    processor:enqueue(command(10, 1, 2))
    processor:drain()
    trace[#trace + 1] = "simulation"

    assert(table.concat(trace, ">") == "command>simulation")
    assert(state.revision == 1)
    print("[PASS] test_processor_commits_before_subsequent_simulation")
    return true
end

test_preview_uses_value_copy_without_mutation()
test_non_finite_and_nan_cells_are_rejected()
test_commit_updates_wall_path_economy_and_revision_once()
test_stale_preview_cannot_commit()
test_same_revision_input_change_invalidates_preview()
test_large_gold_change_with_same_string_is_rejected()
test_preview_cannot_be_committed_twice()
test_mutated_public_preview_cannot_commit()
test_mutated_reroute_preview_cannot_commit()
test_enemy_movement_invalidates_reroute_preview()
test_non_finite_economy_state_is_asserted_before_commit()
test_unrepresentable_commit_deltas_preserve_state()
test_invalid_phase_has_highest_priority()
test_invalid_shape_preserves_state()
test_out_of_range_cell_precedes_occupancy_and_gold()
test_occupied_cell_precedes_gold()
test_insufficient_gold_precedes_path()
test_blocked_path_preserves_every_state_field()
test_unsafe_enemy_join_rejects_transaction()
test_safe_enemy_join_allows_transaction()
test_current_segment_occupancy_rejects_transaction()
test_processor_commits_before_subsequent_simulation()
print("\n=== All place_wall_transaction_harness tests passed ===")
