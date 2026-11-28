local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local Enemy = require("03_game.enemy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local Pathfinder = require("03_game.pathfinder")
local PlaceTowerTransaction =
    require("03_game.simulation.placeTowerTransaction")
local PlaceWallTransaction =
    require("03_game.simulation.placeWallTransaction")
local RemoveWallTransaction =
    require("03_game.simulation.removeWallTransaction")
local Tower = require("03_game.tower")
local WaveManager = require("03_game.waveManager")

local FIXED_DT = 1 / 60

local function joinValues(values, separator)
    return table.concat(values, separator or ";")
end

local function fingerprintGrid(map)
    local values = {}
    for row = 1, map.rows do
        for col = 1, map.cols do
            values[#values + 1] = tostring(map.grid[row][col])
        end
    end
    return joinValues(values, ",")
end

local function fingerprintGridPath(path)
    if path == nil then
        return "nil"
    end
    local values = {}
    for _, node in ipairs(path) do
        values[#values + 1] = node.col .. ":" .. node.row
    end
    return joinValues(values, ">")
end

local function fingerprintPixelPath(path)
    if path == nil then
        return "nil"
    end
    local values = {}
    for _, point in ipairs(path) do
        values[#values + 1] = tostring(point.x) .. ":" .. tostring(point.y)
    end
    return joinValues(values, ">")
end

local function fingerprintEnemy(enemy)
    return joinValues({
        tostring(enemy.id),
        tostring(enemy.type),
        tostring(enemy.x),
        tostring(enemy.y),
        tostring(enemy.hp),
        tostring(enemy.maxHp),
        tostring(enemy.baseSpeed),
        tostring(enemy.speed),
        tostring(enemy.slowAmount),
        tostring(enemy.slowTimer),
        fingerprintPixelPath(enemy.waypoints),
        tostring(enemy.waypointIndex),
        tostring(enemy.progress),
        fingerprintPixelPath(enemy._pendingPath),
        tostring(enemy._pendingJoinIndex),
        tostring(enemy._pendingProgress),
        tostring(enemy.flying),
        tostring(enemy.dead),
        tostring(enemy.reachedEnd),
    }, ":")
end

local function fingerprintTower(tower)
    local targetId = tower.target and tower.target.id or "nil"
    local color = tower.color or {}
    return joinValues({
        tostring(tower.id),
        tostring(tower.type),
        tostring(tower.x),
        tostring(tower.y),
        tostring(tower.level),
        tostring(tower.cooldown),
        tostring(targetId),
        tostring(tower.range),
        tostring(tower.damage),
        tostring(tower.fireRate),
        tostring(tower.targetAir),
        tostring(tower.slow),
        tostring(tower.slowDuration),
        tostring(tower.splash),
        tostring(color[1]),
        tostring(color[2]),
        tostring(color[3]),
    }, ":")
end

local function fingerprintWave(wave)
    local queue = {}
    for _, entry in ipairs(wave.spawnQueue or {}) do
        queue[#queue + 1] = tostring(entry.type) .. ":" .. tostring(entry.delay)
    end
    return joinValues({
        tostring(wave.currentWave),
        tostring(wave.totalWaves),
        joinValues(queue, ","),
        tostring(wave.spawnTimer),
        tostring(wave.spawning),
        tostring(wave.allWavesComplete),
    }, ":")
end

local function fingerprintState(state)
    local enemyValues = {}
    local towerValues = {}
    for _, enemy in ipairs(state.enemies) do
        enemyValues[#enemyValues + 1] = fingerprintEnemy(enemy)
    end
    for _, tower in ipairs(state.towers) do
        towerValues[#towerValues + 1] = fingerprintTower(tower)
    end
    return joinValues({
        tostring(state.revision),
        tostring(state.tick),
        tostring(state.phase),
        tostring(state.map.rows),
        tostring(state.map.cols),
        tostring(state.map.cellSize),
        tostring(state.map.entryCol),
        tostring(state.map.entryRow),
        tostring(state.map.exitCol),
        tostring(state.map.exitRow),
        fingerprintGrid(state.map),
        fingerprintGridPath(state.map.currentPath),
        tostring(state.economy.gold),
        tostring(state.economy.lives),
        tostring(state.economy.totalSpent),
        tostring(state.economy.totalEarned),
        fingerprintWave(state.wave),
        joinValues(enemyValues, "|"),
        joinValues(towerValues, "|"),
        tostring(state.nextEntityId),
    }, "#")
end

local function fingerprintJoinPlans(plans)
    local values = {}
    for _, plan in ipairs(plans or {}) do
        values[#values + 1] = joinValues({
            tostring(plan.enemyId),
            tostring(plan.currentTarget.x),
            tostring(plan.currentTarget.y),
            tostring(plan.currentWaypointIndex),
            tostring(plan.joinIndex),
            tostring(plan.progress),
        }, ":")
    end
    return joinValues(values, ",")
end

local function fingerprintEvent(event)
    local values = {
        tostring(event.type),
        tostring(event.col),
        tostring(event.row),
        tostring(event.cost),
        tostring(event.towerType),
        tostring(event.entityId),
        fingerprintJoinPlans(event.joinPlans),
    }
    if event.reroutes then
        values[#values + 1] = joinValues(event.reroutes, ",")
    end
    if event.tower then
        values[#values + 1] = fingerprintTower(event.tower)
    end
    return joinValues(values, ":")
end

local function fingerprintResult(result)
    local events = {}
    for _, event in ipairs(result.events) do
        events[#events + 1] = fingerprintEvent(event)
    end
    return joinValues({
        tostring(result.commandId),
        tostring(result.accepted),
        tostring(result.code),
        tostring(result.revision),
        joinValues(events, ">"),
    }, "|")
end

local function newState(options)
    options = options or {}
    local map = GameMap.new({
        cols = 5,
        rows = 5,
        cellSize = 60,
        entryCol = 3,
        entryRow = 1,
        exitCol = 3,
        exitRow = 5,
    })
    if options.wallAtCenter then
        assert(map:placeWall(3, 3))
    end

    local economy = Economy.new(200, 20)
    economy.lives = 17
    economy.totalSpent = 35
    economy.totalEarned = 235
    local wave = WaveManager.new()
    wave.currentWave = 2
    wave.spawnQueue = {
        {type = "normal", delay = 0.5},
        {type = "flyer", delay = 1.0},
    }
    wave.spawnTimer = 0.125
    wave.spawning = true
    wave.allWavesComplete = false

    return GameState.new({
        revision = 7,
        tick = 4.25,
        nextEntityId = options.nextEntityId or 1,
        phase = "wave",
        map = map,
        economy = economy,
        enemies = {},
        towers = {},
        wave = wave,
    })
end

local function addGroundEnemy(state, id, waypointIndex, fraction)
    local path = state.map:getPathPixels()
    local enemy = Enemy.new("normal", path, path[1], path[#path])
    enemy.id = id
    enemy.waypointIndex = waypointIndex or 1
    local source = path[enemy.waypointIndex]
    local target = path[enemy.waypointIndex + 1]
    fraction = fraction or 0
    enemy.x = source.x + (target.x - source.x) * fraction
    enemy.y = source.y + (target.y - source.y) * fraction
    enemy.progress = math.max(
        0,
        (enemy.waypointIndex - 1 + fraction) / math.max(1, #path - 1)
    )
    state.enemies[#state.enemies + 1] = enemy
    state.nextEntityId = math.max(state.nextEntityId, id + 1)
    return enemy
end

local function addFlyingEnemy(state, id)
    local path = state.map:getPathPixels()
    local flyer = Enemy.new("flyer", path, path[1], path[#path])
    flyer.id = id
    flyer.x = path[1].x + (path[#path].x - path[1].x) * 0.25
    flyer.y = path[1].y + (path[#path].y - path[1].y) * 0.25
    flyer.progress = 0.25
    state.enemies[#state.enemies + 1] = flyer
    state.nextEntityId = math.max(state.nextEntityId, id + 1)
    return flyer
end

local function addTower(state, id, target)
    local tower = Tower.new("gun", 30, 90)
    tower.id = id
    tower.level = 2
    tower.cooldown = 0.375
    tower.target = target
    state.towers[#state.towers + 1] = tower
    state.map.grid[2][1] = GameMap.CELL_TOWER
    state.nextEntityId = math.max(state.nextEntityId, id + 1)
    return tower
end

local function command(id, commandType, payload, tick)
    return {
        id = id,
        type = commandType,
        tick = tick or 4.25,
        payload = payload,
    }
end

local function handlers()
    return {
        PLACE_WALL = PlaceWallTransaction.handle,
        REMOVE_WALL = RemoveWallTransaction.handle,
        PLACE_TOWER = PlaceTowerTransaction.handle,
    }
end

local function runCommands(state, commands, wrappedHandlers)
    local processor = CommandProcessor.new(state, wrappedHandlers or handlers())
    for _, queuedCommand in ipairs(commands) do
        processor:enqueue(queuedCommand)
    end
    return processor:drain()
end

local function assertUniqueEntityIds(state)
    local ids = {}
    for _, enemy in ipairs(state.enemies) do
        assert(ids[enemy.id] == nil, "duplicate enemy id " .. tostring(enemy.id))
        ids[enemy.id] = true
    end
    for _, tower in ipairs(state.towers) do
        assert(ids[tower.id] == nil, "duplicate tower id " .. tostring(tower.id))
        ids[tower.id] = true
    end
    assert(state.nextEntityId > 0)
    for id in pairs(ids) do
        assert(id < state.nextEntityId, "nextEntityId was reused")
    end
end

local function test_rt01_preserves_position_then_moves_forward()
    local state = newState()
    local enemy = addGroundEnemy(state, 1, 1, 0.25)
    local beforePreview = fingerprintState(state)
    local x = enemy.x
    local y = enemy.y
    local preview = PlaceWallTransaction.preview(
        state, command(101, "PLACE_WALL", {col = 3, row = 3})
    )

    assert(preview.accepted and preview.code == "READY")
    assert(fingerprintState(state) == beforePreview)
    PlaceWallTransaction.commit(state, preview)
    assert(enemy.x == x and enemy.y == y)
    assert(enemy._pendingPath ~= nil)

    local target = enemy.waypoints[enemy.waypointIndex + 1]
    enemy:update(FIXED_DT)
    local motionX = enemy.x - x
    local motionY = enemy.y - y
    assert(motionX * (target.x - x) + motionY * (target.y - y) > 0)
    print("[PASS] RT-01: commit keeps coordinates and the next move is forward")
end

local function test_rt02_rejects_occupied_segment_atomically()
    local state = newState()
    local enemy = addGroundEnemy(state, 1, 1, 0.5)
    addTower(state, 2, enemy)
    local before = fingerprintState(state)
    local nextEntityId = state.nextEntityId
    local result = runCommands(state, {
        command(102, "PLACE_WALL", {col = 3, row = 2}),
    })[1]

    assert(result.accepted == false)
    assert(result.code == "ENEMY_OCCUPIES_CELL")
    assert(#result.events == 0)
    assert(fingerprintState(state) == before)
    assert(state.nextEntityId == nextEntityId)
    print("[PASS] RT-02: occupied segment rejection leaves every field unchanged")
end

local function test_rt03_shares_one_path_calculation_and_plans_each_join()
    local state = newState()
    local first = addGroundEnemy(state, 1, 1, 0.25)
    local second = addGroundEnemy(state, 2, 4, 0.25)
    local originalFindPath = Pathfinder.findPath
    local pathCalculations = 0
    Pathfinder.findPath = function(...)
        pathCalculations = pathCalculations + 1
        return originalFindPath(...)
    end

    local preview = PlaceWallTransaction.preview(
        state, command(103, "PLACE_WALL", {col = 3, row = 3})
    )
    Pathfinder.findPath = originalFindPath

    assert(preview.accepted)
    assert(pathCalculations == 1)
    assert(#preview.joinPlans == 2)
    assert(preview.joinPlans[1].enemyId == first.id)
    assert(preview.joinPlans[2].enemyId == second.id)
    assert(preview.joinPlans[1].joinIndex > 0)
    assert(preview.joinPlans[2].joinIndex > 0)

    PlaceWallTransaction.commit(state, preview)
    assert(first._pendingPath == second._pendingPath)
    assert(first._pendingPath ~= nil)
    print("[PASS] RT-03: one candidate path gives every ground enemy a join")
end

local function test_rt04_rejects_all_when_one_enemy_cannot_join()
    local state = newState()
    local safe = addGroundEnemy(state, 1, 1, 0.25)
    addTower(state, 4, safe)
    state.enemies[#state.enemies + 1] = {
        id = 2,
        flying = false,
        dead = false,
        reachedEnd = false,
    }
    state.nextEntityId = 5
    local before = fingerprintState(state)
    local result = runCommands(state, {
        command(104, "PLACE_WALL", {col = 3, row = 3}),
    })[1]

    assert(result.accepted == false)
    assert(result.code == "NO_SAFE_JOIN")
    assert(#result.events == 0)
    assert(fingerprintState(state) == before)
    assert(safe._pendingPath == nil)
    print("[PASS] RT-04: one failed join rejects the whole enemy and resource set")
end

local function test_rt05_shorter_path_finishes_segment_without_skipping()
    local state = newState({wallAtCenter = true})
    local enemy = addGroundEnemy(state, 1, 1, 0.25)
    local originalTarget = enemy.waypoints[enemy.waypointIndex + 1]
    local originalProgress = enemy.progress
    local result = runCommands(state, {
        command(105, "REMOVE_WALL", {col = 3, row = 3}),
    })[1]

    assert(result.accepted)
    assert(enemy._pendingPath ~= nil)
    assert(enemy.progress >= originalProgress)
    enemy:update(FIXED_DT)
    assert(enemy._pendingPath ~= nil)
    assert(enemy.x < originalTarget.x + 0.000001
        or enemy.y < originalTarget.y + 0.000001)
    assert(enemy.progress >= originalProgress)

    local beforeCompletion = enemy.progress
    enemy:update(60 / enemy.speed + 0.001)
    assert(enemy.x == originalTarget.x and enemy.y == originalTarget.y)
    assert(enemy._pendingPath == nil)
    assert(enemy.progress >= beforeCompletion)

    local joinedProgress = enemy.progress
    enemy:update(FIXED_DT)
    assert(enemy.progress >= joinedProgress)
    print("[PASS] RT-05: shorter path completes the current segment monotonically")
end

local function test_rt06_ground_only_reroute_preserves_flyer()
    local state = newState()
    local ground = addGroundEnemy(state, 1, 1, 0.25)
    local flyer = addFlyingEnemy(state, 2)
    local flyerBefore = fingerprintEnemy(flyer)
    local result = runCommands(state, {
        command(106, "PLACE_WALL", {col = 3, row = 3}),
    })[1]

    assert(result.accepted)
    assert(#result.events[1].joinPlans == 1)
    assert(result.events[1].joinPlans[1].enemyId == ground.id)
    assert(ground._pendingPath ~= nil)
    assert(fingerprintEnemy(flyer) == flyerBefore)
    print("[PASS] RT-06: flying enemy state is unchanged while ground joins")
end

local function deterministicScenario()
    local state = newState()
    local enemy = addGroundEnemy(state, 10, 1, 0.25)
    local flyer = addFlyingEnemy(state, 11)
    addTower(state, 20, enemy)
    local result = runCommands(state, {
        command(107, "PLACE_TOWER", {
            towerType = "slow",
            col = 3,
            row = 3,
        }, 4.25),
    })[1]
    assertUniqueEntityIds(state)
    enemy:update(FIXED_DT)
    flyer:update(FIXED_DT)
    return {
        result = fingerprintResult(result),
        state = fingerprintState(state),
    }
end

local function test_rt07_independent_runs_are_deterministic()
    local first = deterministicScenario()
    local second = deterministicScenario()

    assert(first.result == second.result)
    assert(first.state == second.state)
    print("[PASS] RT-07: independent results, events, and fingerprints match")
end

local function test_rt08_failures_return_only_rejection_reason()
    local pathState = newState()
    local enemy = addGroundEnemy(pathState, 1, 1, 0.25)
    addTower(pathState, 2, enemy)
    local pathBefore = fingerprintState(pathState)
    local originalFindPath = Pathfinder.findPath
    Pathfinder.findPath = function()
        return nil
    end
    local pathResult = runCommands(pathState, {
        command(108, "PLACE_WALL", {col = 3, row = 3}),
    })[1]
    Pathfinder.findPath = originalFindPath

    assert(pathResult.accepted == false)
    assert(pathResult.code == "PATH_BLOCKED")
    assert(#pathResult.events == 0)
    assert(fingerprintState(pathState) == pathBefore)
    assert(enemy._pendingPath == nil)

    local joinState = newState()
    local joinEnemy = addGroundEnemy(joinState, 1, 1, 0.25)
    addTower(joinState, 4, joinEnemy)
    joinState.enemies[#joinState.enemies + 1] = {id = 2, flying = false}
    joinState.nextEntityId = 5
    local joinBefore = fingerprintState(joinState)
    local joinResult = runCommands(joinState, {
        command(109, "PLACE_TOWER", {
            towerType = "gun",
            col = 3,
            row = 3,
        }),
    })[1]

    assert(joinResult.accepted == false)
    assert(joinResult.code == "NO_SAFE_JOIN")
    assert(#joinResult.events == 0)
    assert(fingerprintState(joinState) == joinBefore)
    print("[PASS] RT-08: path and join failures return rejection without mutation")
end

local function test_pending_join_reedit_and_ids_are_preserved()
    local state = newState()
    addGroundEnemy(state, 1, 1, 0.25)
    local first = command(
        110, "PLACE_WALL", {col = 3, row = 3}, 4.25
    )
    local second = command(
        111, "PLACE_TOWER",
        {towerType = "gun", col = 1, row = 2},
        4.25
    )
    local results = runCommands(state, {first, second})

    assert(results[1].accepted)
    assert(results[2].accepted == false)
    assert(results[2].code == "NO_SAFE_JOIN")
    assert(results[2].revision == results[1].revision)
    assert(#results[2].events == 0)
    assert(state.nextEntityId == 2)
    assert(#state.towers == 0)
    print("[PASS] pending join re-edit is rejected without consuming an entity id")
end

local function test_rejected_remove_and_place_keep_entity_counter()
    local state = newState()
    state.nextEntityId = 9
    local before = fingerprintState(state)
    local removeResult = runCommands(state, {
        command(112, "REMOVE_WALL", {col = 3, row = 3}),
    })[1]
    assert(removeResult.code == "TARGET_NOT_FOUND")
    assert(fingerprintState(state) == before)

    before = fingerprintState(state)
    local towerResult = runCommands(state, {
        command(113, "PLACE_TOWER", {
            towerType = "gun",
            col = 3,
            row = 1,
        }),
    })[1]
    assert(towerResult.code == "CELL_OCCUPIED")
    assert(fingerprintState(state) == before)
    assert(state.nextEntityId == 9)
    print("[PASS] rejected remove and placement commands keep nextEntityId")
end

local function test_same_tick_command_and_event_order_is_fixed()
    local state = newState()
    local trace = {}
    local orderedHandlers = {}
    for commandType, handler in pairs(handlers()) do
        orderedHandlers[commandType] = function(currentState, queuedCommand)
            trace[#trace + 1] =
                "command:" .. queuedCommand.id .. ":" .. queuedCommand.type
            local result = handler(currentState, queuedCommand)
            for _, event in ipairs(result.events) do
                trace[#trace + 1] = "event:" .. event.type
            end
            return result
        end
    end
    local results = runCommands(state, {
        command(114, "PLACE_TOWER", {
            towerType = "gun",
            col = 1,
            row = 2,
        }, 8),
        command(115, "PLACE_TOWER", {
            towerType = "gun",
            col = 1,
            row = 2,
        }, 8),
    }, orderedHandlers)

    assert(results[1].commandId == 114 and results[1].accepted)
    assert(results[2].commandId == 115 and not results[2].accepted)
    assert(results[2].code == "CELL_OCCUPIED")
    assert(joinValues(trace, ">") ==
        "command:114:PLACE_TOWER>event:TOWER_PLACED>" ..
        "command:115:PLACE_TOWER")
    assert(results[1].revision == 8 and results[2].revision == 8)
    assertUniqueEntityIds(state)
    print("[PASS] same-tick commands and events execute in FIFO order")
end

local function test_all_joins_are_validated_before_any_state_change()
    local state = newState()
    local first = addGroundEnemy(state, 1, 1, 0.25)
    local second = addGroundEnemy(state, 2, 4, 0.25)
    local before = fingerprintState(state)
    local validations = 0
    local originalCan = Enemy.canApplyJoinPlan
    local originalApply = Enemy.applyJoinPlan

    for _, enemy in ipairs({first, second}) do
        enemy.canApplyJoinPlan = function(self, path, plan)
            if validations < 2 then
                assert(fingerprintState(state) == before,
                    "state changed before all joins were validated")
                validations = validations + 1
            end
            return originalCan(self, path, plan)
        end
        enemy.applyJoinPlan = function(self, path, plan)
            assert(validations == 2,
                "join application started before all join validation")
            return originalApply(self, path, plan)
        end
    end

    local result = runCommands(state, {
        command(116, "PLACE_WALL", {col = 3, row = 3}),
    })[1]
    assert(result.accepted)
    assert(validations == 2)
    assert(first._pendingPath ~= nil and second._pendingPath ~= nil)
    print("[PASS] every join validates before any live state is changed")
end

local function test_second_join_apply_failure_preserves_fingerprint()
    local state = newState()
    local first = addGroundEnemy(state, 1, 1, 0.25)
    local second = addGroundEnemy(state, 2, 4, 0.25)
    local before = fingerprintState(state)
    local originalApply = Enemy.applyJoinPlan
    local applications = 0
    first.applyJoinPlan = function(self, path, plan)
        applications = applications + 1
        return originalApply(self, path, plan)
    end
    second.applyJoinPlan = function()
        applications = applications + 1
        assert(applications == 2)
        return false
    end

    local ok, message = pcall(function()
        runCommands(state, {
            command(117, "PLACE_WALL", {col = 3, row = 3}),
        })
    end)

    assert(ok == false)
    assert(tostring(message):find("must apply", 1, true))
    assert(applications == 2)
    assert(fingerprintState(state) == before)
    assert(first._pendingPath == nil and second._pendingPath == nil)
    print("[PASS] a second join apply failure leaves live state unchanged")
end

test_rt01_preserves_position_then_moves_forward()
test_rt02_rejects_occupied_segment_atomically()
test_rt03_shares_one_path_calculation_and_plans_each_join()
test_rt04_rejects_all_when_one_enemy_cannot_join()
test_rt05_shorter_path_finishes_segment_without_skipping()
test_rt06_ground_only_reroute_preserves_flyer()
test_rt07_independent_runs_are_deterministic()
test_rt08_failures_return_only_rejection_reason()
test_pending_join_reedit_and_ids_are_preserved()
test_rejected_remove_and_place_keep_entity_counter()
test_same_tick_command_and_event_order_is_fixed()
test_all_joins_are_validated_before_any_state_change()
test_second_join_apply_failure_preserves_fingerprint()

print("\n=== All path_edit_rt_integration_harness tests passed ===")
