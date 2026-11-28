local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local EconomyPolicy = require("03_game.economyPolicy")
local Enemy = require("03_game.enemy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local RemoveWallTransaction =
    require("03_game.simulation.removeWallTransaction")
local PlaceWallTransaction =
    require("03_game.simulation.placeWallTransaction")

local function gridFingerprint(map)
    local values = {}
    for row = 1, map.rows do
        for col = 1, map.cols do
            values[#values + 1] = tostring(map.grid[row][col])
        end
    end
    return table.concat(values, ",")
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
    local enemies = {}
    for _, enemy in ipairs(state.enemies) do
        enemies[#enemies + 1] = enemyFingerprint(enemy)
    end
    local towers = {}
    for _, tower in ipairs(state.towers) do
        towers[#towers + 1] = tostring(tower.id) .. ":" .. tostring(tower.type)
    end
    return table.concat({
        state.phase,
        tostring(state.revision),
        tostring(state.tick),
        tostring(state.nextEntityId),
        gridFingerprint(state.map),
        tostring(#state.map.currentPath),
        tostring(state.economy.gold),
        tostring(state.economy.lives),
        tostring(state.economy.totalSpent),
        tostring(state.economy.totalEarned),
        table.concat(enemies, ";"),
        table.concat(towers, ";"),
    }, "|")
end

local function newState()
    local map = GameMap.new({
        cols = 5,
        rows = 5,
        cellSize = 60,
        entryCol = 3,
        entryRow = 1,
        exitCol = 3,
        exitRow = 5,
    })
    assert(map:placeWall(3, 3))
    return GameState.new({
        phase = "build",
        map = map,
        economy = Economy.new(50, 20),
        enemies = {},
        towers = {},
        wave = {},
    })
end

local function command(id, col, row)
    return {
        id = id,
        type = "REMOVE_WALL",
        tick = 0,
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

local function test_preview_and_commit_apply_refund_atomically()
    local state = newState()
    local enemy = addGroundEnemy(state, 10)
    local preview = RemoveWallTransaction.preview(state, command(1, 3, 3))
    local beforeX = enemy.x
    local beforeY = enemy.y
    local beforeProgress = enemy.progress

    assert(preview.accepted == true)
    assert(state.map:getCellType(3, 3) == GameMap.CELL_WALL)
    assert(state.economy.gold == 50)
    assert(state.economy.totalEarned == 50)
    assert(enemy.x == beforeX and enemy.y == beforeY)
    assert(enemy._pendingPath == nil)
    assert(#preview.joinPlans == 1)
    assert(preview.joinPlans[1].enemyId == 10)
    assert(preview.joinPlans[1].progress >= beforeProgress)

    RemoveWallTransaction.commit(state, preview)

    assert(state.map:getCellType(3, 3) == GameMap.CELL_EMPTY)
    assert(state.map.currentPath == state.map:getPath())
    assert(state.economy.gold == 53)
    assert(state.economy.totalSpent == 0)
    assert(state.economy.totalEarned == 53)
    assert(preview.installationCost == 5)
    assert(preview.refund == 3)
    assert(preview.goldAfter == 53)
    assert(preview.totalEarnedAfter == 53)
    assert(state.revision == 1)
    assert(enemy.x == beforeX and enemy.y == beforeY)
    assert(enemy.progress >= beforeProgress)
    assert(enemy._pendingPath ~= nil)
    print("[PASS] test_preview_and_commit_apply_refund_atomically")
end

local function test_commit_preserves_current_segment_then_moves_forward()
    local state = newState()
    local enemy = addGroundEnemy(state, 2)
    local preview = RemoveWallTransaction.preview(state, command(2, 3, 3))
    local originalTarget = enemy.waypoints[enemy.waypointIndex + 1]
    RemoveWallTransaction.commit(state, preview)

    local originalProgress = enemy.progress
    local targetX = originalTarget.x
    local targetY = originalTarget.y
    enemy:update(60 / enemy.speed + 0.001)

    assert(enemy.x == targetX and enemy.y == targetY)
    assert(enemy._pendingPath == nil)
    assert(enemy.progress >= originalProgress)
    local joinedProgress = enemy.progress
    enemy:update(0.1)
    assert(enemy.progress >= joinedProgress)
    print("[PASS] test_commit_preserves_current_segment_then_moves_forward")
end

local function test_rejections_preserve_complete_fingerprint()
    local fixtures = {
        {
            state = function()
                local state = newState()
                state.phase = "gameover"
                return state
            end,
            command = command(3, 1, 2),
            code = "INVALID_PHASE",
        },
        {
            state = newState,
            command = command(4, 1, 2),
            code = "TARGET_NOT_FOUND",
        },
        {
            state = newState,
            command = {
                id = 5,
                type = "REMOVE_WALL",
                tick = 0,
                payload = {col = "3", row = 3},
            },
            code = "INVALID_COMMAND",
        },
        {
            state = newState,
            command = command(6, 0, 3),
            code = "INVALID_CELL",
        },
    }

    for _, fixture in ipairs(fixtures) do
        local state = fixture.state()
        local before = fingerprint(state)
        local preview = RemoveWallTransaction.preview(state, fixture.command)
        assert(preview.accepted == false)
        assert(preview.code == fixture.code)
        assert(fingerprint(state) == before)
    end
    print("[PASS] test_rejections_preserve_complete_fingerprint")
end

local function test_one_unsafe_enemy_rejects_all_joins()
    local state = newState()
    addGroundEnemy(state, 1)
    state.enemies[#state.enemies + 1] = {id = 2, flying = false}
    local before = fingerprint(state)
    local preview = RemoveWallTransaction.preview(state, command(7, 3, 3))

    assert(preview.accepted == false)
    assert(preview.code == "NO_SAFE_JOIN")
    assert(fingerprint(state) == before)
    print("[PASS] test_one_unsafe_enemy_rejects_all_joins")
end

local function test_blocked_path_rejects_without_mutation()
    local state = newState()
    local map = state.map
    map.grid[map.exitRow][map.exitCol] = GameMap.CELL_TOWER
    local before = fingerprint(state)

    local preview = RemoveWallTransaction.preview(
        state, command(70, 3, 3)
    )

    assert(preview.accepted == false)
    assert(preview.code == "PATH_BLOCKED")
    assert(fingerprint(state) == before)
    print("[PASS] test_blocked_path_rejects_without_mutation")
end

local function test_flying_enemy_is_not_given_a_join_plan()
    local state = newState()
    local path = state.map:getPathPixels()
    local entry = path[1]
    local exit = path[#path]
    local flyer = Enemy.new("flyer", path, entry, exit)
    flyer.id = 3
    state.enemies[1] = flyer
    state.nextEntityId = 4
    local preview = RemoveWallTransaction.preview(state, command(8, 3, 3))

    assert(preview.accepted == true)
    assert(#preview.joinPlans == 0)
    local beforeWaypoints = flyer.waypoints
    RemoveWallTransaction.commit(state, preview)
    assert(flyer.waypoints == beforeWaypoints)
    assert(flyer._pendingPath == nil)
    print("[PASS] test_flying_enemy_is_not_given_a_join_plan")
end

local function test_public_mutation_and_stale_preview_cannot_commit()
    local state = newState()
    local preview = RemoveWallTransaction.preview(state, command(9, 3, 3))
    preview.col = 2
    local ok, message = pcall(function()
        RemoveWallTransaction.commit(state, preview)
    end)
    assert(not ok)
    assert(tostring(message):find("preview data changed", 1, true))
    assert(state.map:getCellType(3, 3) == GameMap.CELL_WALL)
    assert(state.economy.gold == 50)
    assert(state.economy.totalEarned == 50)

    local staleState = newState()
    preview = RemoveWallTransaction.preview(staleState, command(10, 3, 3))
    staleState.economy:earn(1)
    ok, message = pcall(function()
        RemoveWallTransaction.commit(staleState, preview)
    end)
    assert(not ok)
    assert(tostring(message):find("transaction inputs changed", 1, true))
    assert(staleState.map:getCellType(3, 3) == GameMap.CELL_WALL)
    print("[PASS] test_public_mutation_and_stale_preview_cannot_commit")
end

local function assertPolicyChangeIsStale(change, expectedMessage)
    local state = newState()
    local preview = RemoveWallTransaction.preview(state, command(90, 3, 3))
    local before = fingerprint(state)
    local originalRate = EconomyPolicy.wall.refundRate
    local originalRounding = EconomyPolicy.wall.rounding
    local originalCost = PlaceWallTransaction.WALL_COST
    local ok, message = pcall(function()
        change()
        RemoveWallTransaction.commit(state, preview)
    end)
    EconomyPolicy.wall.refundRate = originalRate
    EconomyPolicy.wall.rounding = originalRounding
    PlaceWallTransaction.WALL_COST = originalCost

    assert(ok == false)
    assert(tostring(message):find(expectedMessage, 1, true))
    assert(fingerprint(state) == before)
end

local function test_commit_rejects_changed_refund_policy_and_cost()
    assertPolicyChangeIsStale(function()
        EconomyPolicy.wall.refundRate = 0.5
    end, "wall refund policy changed")
    assertPolicyChangeIsStale(function()
        EconomyPolicy.wall.rounding = "floor"
    end, "wall refund policy changed")
    assertPolicyChangeIsStale(function()
        PlaceWallTransaction.WALL_COST = 6
    end, "wall cost changed")
    print("[PASS] test_commit_rejects_changed_refund_policy_and_cost")
end

local function test_public_refund_policy_mutation_cannot_commit()
    local state = newState()
    local preview = RemoveWallTransaction.preview(state, command(91, 3, 3))
    local before = fingerprint(state)
    preview.refundPolicy.refundRate = 0.5

    local ok, message = pcall(function()
        RemoveWallTransaction.commit(state, preview)
    end)

    assert(ok == false)
    assert(tostring(message):find("preview data changed", 1, true))
    assert(fingerprint(state) == before)
    print("[PASS] test_public_refund_policy_mutation_cannot_commit")
end

local function test_processor_commits_before_simulation()
    local state = newState()
    local processor = CommandProcessor.new(state, {
        REMOVE_WALL = RemoveWallTransaction.handle,
    })
    processor:enqueue(command(11, 3, 3))
    local results = processor:drain()

    assert(#results == 1)
    assert(results[1].accepted == true)
    assert(results[1].events[1].type == "WALL_REMOVED")
    assert(state.map:getCellType(3, 3) == GameMap.CELL_EMPTY)
    print("[PASS] test_processor_commits_before_simulation")
end

test_preview_and_commit_apply_refund_atomically()
test_commit_preserves_current_segment_then_moves_forward()
test_rejections_preserve_complete_fingerprint()
test_one_unsafe_enemy_rejects_all_joins()
test_blocked_path_rejects_without_mutation()
test_flying_enemy_is_not_given_a_join_plan()
test_public_mutation_and_stale_preview_cannot_commit()
test_commit_rejects_changed_refund_policy_and_cost()
test_public_refund_policy_mutation_cannot_commit()
test_processor_commits_before_simulation()
print("\n=== All remove_wall_transaction_harness tests passed ===")
