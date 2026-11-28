local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local CommandProcessor = require("03_game.simulation.commandProcessor")
local Economy = require("03_game.economy")
local Enemy = require("03_game.enemy")
local GameMap = require("03_game.gameMap")
local GameState = require("03_game.simulation.gameState")
local PlaceTowerTransaction =
    require("03_game.simulation.placeTowerTransaction")
local PlaceWallTransaction =
    require("03_game.simulation.placeWallTransaction")
local RemoveWallTransaction =
    require("03_game.simulation.removeWallTransaction")
local SellTowerTransaction =
    require("03_game.simulation.sellTowerTransaction")
local UpgradeTowerTransaction =
    require("03_game.simulation.upgradeTowerTransaction")
local WaveManager = require("03_game.waveManager")

local function joinValues(values, separator)
    return table.concat(values, separator or ";")
end

local function numberOf(value)
    return value == nil and "nil" or tostring(value)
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

local function fingerprintTower(tower)
    local targetId = tower.target and tower.target.id or "nil"
    local color = tower.color or {}
    return joinValues({
        "id=" .. numberOf(tower.id),
        "type=" .. numberOf(tower.type),
        "x=" .. numberOf(tower.x),
        "y=" .. numberOf(tower.y),
        "level=" .. numberOf(tower.level),
        "range=" .. numberOf(tower.range),
        "damage=" .. numberOf(tower.damage),
        "fireRate=" .. numberOf(tower.fireRate),
        "slow=" .. numberOf(tower.slow),
        "slowDuration=" .. numberOf(tower.slowDuration),
        "splash=" .. numberOf(tower.splash),
        "targetAir=" .. numberOf(tower.targetAir),
        "totalInvestment=" .. numberOf(tower.totalInvestment),
        "cooldown=" .. numberOf(tower.cooldown),
        "target=" .. targetId,
        "color=" .. numberOf(color[1]) .. "/" ..
            numberOf(color[2]) .. "/" .. numberOf(color[3]),
    }, ":")
end

local function fingerprintEnemy(enemy)
    return joinValues({
        "id=" .. numberOf(enemy.id),
        "type=" .. numberOf(enemy.type),
        "x=" .. numberOf(enemy.x),
        "y=" .. numberOf(enemy.y),
        "hp=" .. numberOf(enemy.hp),
        "maxHp=" .. numberOf(enemy.maxHp),
        "baseSpeed=" .. numberOf(enemy.baseSpeed),
        "speed=" .. numberOf(enemy.speed),
        "slowAmount=" .. numberOf(enemy.slowAmount),
        "slowTimer=" .. numberOf(enemy.slowTimer),
        "waypoints=" .. fingerprintPixelPath(enemy.waypoints),
        "waypointIndex=" .. numberOf(enemy.waypointIndex),
        "progress=" .. numberOf(enemy.progress),
        "pendingPath=" .. fingerprintPixelPath(enemy._pendingPath),
        "pendingJoinIndex=" .. numberOf(enemy._pendingJoinIndex),
        "pendingProgress=" .. numberOf(enemy._pendingProgress),
        "flying=" .. numberOf(enemy.flying),
        "dead=" .. numberOf(enemy.dead),
        "reachedEnd=" .. numberOf(enemy.reachedEnd),
    }, ":")
end

local function fingerprintWave(wave)
    local queue = {}
    for _, entry in ipairs(wave.spawnQueue or {}) do
        queue[#queue + 1] =
            numberOf(entry.type) .. ":" .. numberOf(entry.delay)
    end
    return joinValues({
        "currentWave=" .. numberOf(wave.currentWave),
        "totalWaves=" .. numberOf(wave.totalWaves),
        "spawnQueue=" .. joinValues(queue, ","),
        "spawnTimer=" .. numberOf(wave.spawnTimer),
        "spawning=" .. numberOf(wave.spawning),
        "allWavesComplete=" .. numberOf(wave.allWavesComplete),
    }, ":")
end

local function fingerprintJoinPlans(plans)
    local values = {}
    for _, plan in ipairs(plans or {}) do
        local target = plan.currentTarget or {}
        values[#values + 1] = joinValues({
            numberOf(plan.enemyId),
            numberOf(target.x),
            numberOf(target.y),
            numberOf(plan.currentWaypointIndex),
            numberOf(plan.joinIndex),
            numberOf(plan.progress),
        }, ":")
    end
    return joinValues(values, ",")
end

local function fingerprintEvent(event)
    local values = {
        "type=" .. numberOf(event.type),
        "col=" .. numberOf(event.col),
        "row=" .. numberOf(event.row),
        "cost=" .. numberOf(event.cost),
        "towerType=" .. numberOf(event.towerType),
        "entityId=" .. numberOf(event.entityId),
        "towerId=" .. numberOf(event.towerId),
        "level=" .. numberOf(event.level),
        "installationCost=" .. numberOf(event.installationCost),
        "totalInvestment=" .. numberOf(event.totalInvestment),
        "refund=" .. numberOf(event.refund),
        "joinPlans=" .. fingerprintJoinPlans(event.joinPlans),
    }
    local policy = event.refundPolicy
    if policy then
        values[#values + 1] =
            "refundPolicy=" .. numberOf(policy.refundRate) ..
            "/" .. numberOf(policy.rounding)
    else
        values[#values + 1] = "refundPolicy=nil"
    end
    if event.tower then
        values[#values + 1] = "tower={" .. fingerprintTower(event.tower) .. "}"
    else
        values[#values + 1] = "tower=nil"
    end
    if event.reroutes then
        values[#values + 1] =
            "reroutes=" .. joinValues(event.reroutes, ",")
    else
        values[#values + 1] = "reroutes=nil"
    end
    return "{" .. joinValues(values, ":") .. "}"
end

local function fingerprintResult(result)
    if result == nil then
        return "id=nil,accepted=nil,code=PREVIEW_CANCELLED," ..
            "revision=nil,events=[]"
    end
    local events = {}
    for _, event in ipairs(result.events) do
        events[#events + 1] = fingerprintEvent(event)
    end
    return joinValues({
        "id=" .. numberOf(result.commandId),
        "accepted=" .. tostring(result.accepted),
        "code=" .. numberOf(result.code),
        "revision=" .. numberOf(result.revision),
        "events=[" .. joinValues(events, ">") .. "]",
    }, ",")
end

local function fingerprintState(state)
    local enemies = {}
    for _, enemy in ipairs(state.enemies) do
        enemies[#enemies + 1] = fingerprintEnemy(enemy)
    end
    local towers = {}
    for _, tower in ipairs(state.towers) do
        towers[#towers + 1] = fingerprintTower(tower)
    end
    local map = state.map
    local economy = state.economy
    return joinValues({
        "phase=" .. numberOf(state.phase),
        "revision=" .. numberOf(state.revision),
        "tick=" .. numberOf(state.tick),
        "map=" .. numberOf(map.rows) .. "x" .. numberOf(map.cols) ..
            ",cell=" .. numberOf(map.cellSize) ..
            ",entry=" .. numberOf(map.entryCol) .. ":" ..
            numberOf(map.entryRow) .. ",exit=" ..
            numberOf(map.exitCol) .. ":" .. numberOf(map.exitRow) ..
            ",grid=" .. fingerprintGrid(map),
        "path=" .. fingerprintGridPath(map.currentPath),
        "economy=gold:" .. numberOf(economy.gold) ..
            ",lives:" .. numberOf(economy.lives) ..
            ",totalSpent:" .. numberOf(economy.totalSpent) ..
            ",totalEarned:" .. numberOf(economy.totalEarned),
        "tower=[" .. joinValues(towers, ">") .. "]",
        "enemy=[" .. joinValues(enemies, ">") .. "]",
        "wave={" .. fingerprintWave(state.wave) .. "}",
        "nextEntityId=" .. numberOf(state.nextEntityId),
    }, "|")
end

local function fingerprintPreview(preview)
    if preview == nil then
        return "nil"
    end
    local grid
    if type(preview.grid) == "table" then
        local values = {}
        for rowIndex, row in ipairs(preview.grid) do
            for colIndex, cell in ipairs(row) do
                values[#values + 1] =
                    rowIndex .. ":" .. colIndex .. ":" .. tostring(cell)
            end
        end
        grid = joinValues(values, ",")
    else
        grid = "nil"
    end
    local reroutes = type(preview.reroutes) == "table"
        and joinValues(preview.reroutes, ",") or "nil"
    local policy = preview.refundPolicy
    local refundPolicy = policy and
        numberOf(policy.refundRate) .. "/" .. numberOf(policy.rounding)
        or "nil"
    return joinValues({
        "accepted=" .. tostring(preview.accepted),
        "code=" .. numberOf(preview.code),
        "col=" .. numberOf(preview.col),
        "row=" .. numberOf(preview.row),
        "cost=" .. numberOf(preview.cost),
        "towerId=" .. numberOf(preview.towerId),
        "towerType=" .. numberOf(preview.towerType),
        "installationCost=" .. numberOf(preview.installationCost),
        "totalInvestment=" .. numberOf(preview.totalInvestment),
        "refund=" .. numberOf(preview.refund),
        "goldAfter=" .. numberOf(preview.goldAfter),
        "totalSpentAfter=" .. numberOf(preview.totalSpentAfter),
        "totalEarnedAfter=" .. numberOf(preview.totalEarnedAfter),
        "totalInvestmentAfter=" ..
            numberOf(preview.totalInvestmentAfter),
        "grid=" .. grid,
        "path=" .. fingerprintGridPath(preview.path),
        "reroutes=" .. reroutes,
        "refundPolicy=" .. refundPolicy,
        "joinPlans=" .. fingerprintJoinPlans(preview.joinPlans),
    }, ",")
end

local function observation(label, state, result, preview)
    local value = label .. ":" .. fingerprintState(state) ..
        "|CommandResult=" .. fingerprintResult(result)
    if preview ~= nil then
        value = value .. "|Preview=" .. fingerprintPreview(preview)
    end
    for _, domain in ipairs({
        "phase=", "revision=", "map=", "path=", "economy=",
        "tower=[", "enemy=[", "wave={", "nextEntityId=",
        "CommandResult=", "events=[",
    }) do
        assert(value:find(domain, 1, true),
            "observation is missing " .. domain)
    end
    return value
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
    local economy = Economy.new(200, 20)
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
        phase = "build",
        revision = 0,
        tick = 4.25,
        nextEntityId = 1,
        map = map,
        economy = economy,
        enemies = {},
        towers = {},
        wave = wave,
    })
end

local handlers = {
    PLACE_WALL = PlaceWallTransaction.handle,
    REMOVE_WALL = RemoveWallTransaction.handle,
    PLACE_TOWER = PlaceTowerTransaction.handle,
    UPGRADE_TOWER = UpgradeTowerTransaction.handle,
    SELL_TOWER = SellTowerTransaction.handle,
}

local function command(id, commandType, payload)
    return {
        id = id,
        type = commandType,
        tick = 4.25,
        payload = payload,
    }
end

local function dispatch(state, queuedCommand)
    local processor = CommandProcessor.new(state, handlers)
    processor:enqueue(queuedCommand)
    return processor:drain()[1]
end

local function wallCommand(id, commandType, col, row)
    return command(id, commandType, {col = col or 3, row = row or 3})
end

local function placeWall(state, id)
    local result = dispatch(
        state, wallCommand(id, "PLACE_WALL", 3, 3)
    )
    assert(result.accepted)
    assert(result.code == "COMMITTED")
    assert(#result.events == 1 and result.events[1].type == "WALL_PLACED")
    return result
end

local function removeWall(state, id)
    local result = dispatch(
        state, wallCommand(id, "REMOVE_WALL", 3, 3)
    )
    assert(result.accepted)
    assert(result.code == "COMMITTED")
    assert(#result.events == 1 and result.events[1].type == "WALL_REMOVED")
    return result
end

local function assertUnchanged(before, after, message)
    assert(after == before, message)
end

local function fingerprintChecksum(value)
    local checksum = 5381
    for index = 1, #value do
        checksum = (checksum * 33 + string.byte(value, index)) % 4294967296
    end
    return string.format("%.0f", checksum)
end

local function addUnsafeGroundEnemy(state)
    local path = state.map:getPathPixels()
    local enemy = Enemy.new("normal", path, path[1], path[#path])
    enemy.id = 50
    enemy._pendingPath = path
    state.enemies[#state.enemies + 1] = enemy
    state.nextEntityId = math.max(state.nextEntityId, enemy.id + 1)
    return enemy
end

local function deterministicSequence()
    local state = newState()
    local observed = {}

    local wallPreview = PlaceWallTransaction.preview(
        state, wallCommand(1, "PLACE_WALL", 3, 3)
    )
    local before = fingerprintState(state)
    assert(wallPreview.accepted)
    assertUnchanged(before, fingerprintState(state),
        "EC-01 preview changed state")
    observed[#observed + 1] =
        observation("EC-01", state, nil, wallPreview)

    local place = placeWall(state, 2)
    assert(state.economy.gold == 195)
    observed[#observed + 1] =
        observation("EC-02-place", state, place)
    local remove = removeWall(state, 3)
    assert(remove.events[1].refund == 3)
    assert(remove.events[1].refund < remove.events[1].installationCost)
    assert(state.economy.gold == 198)
    observed[#observed + 1] =
        observation("EC-02-remove", state, remove)

    local goldBeforeCycles = state.economy.gold
    for cycle = 1, 2 do
        local cyclePlace = placeWall(state, 10 + cycle * 2)
        observed[#observed + 1] = observation(
            "EC-03-cycle-" .. cycle .. "-place", state, cyclePlace
        )
        local cycleRemove = removeWall(state, 11 + cycle * 2)
        observed[#observed + 1] = observation(
            "EC-03-cycle-" .. cycle .. "-remove", state, cycleRemove
        )
        assert(state.economy.gold < goldBeforeCycles)
        goldBeforeCycles = state.economy.gold
    end

    local unsafePlace = placeWall(state, 20)
    observed[#observed + 1] =
        observation("EC-04-setup", state, unsafePlace)
    local enemy = addUnsafeGroundEnemy(state)
    before = fingerprintState(state)
    local unsafeRemove = dispatch(
        state, wallCommand(21, "REMOVE_WALL", 3, 3)
    )
    assert(unsafeRemove.accepted == false)
    assert(unsafeRemove.code == "NO_SAFE_JOIN")
    assert(#unsafeRemove.events == 0)
    assertUnchanged(before, fingerprintState(state),
        "EC-04 unsafe join changed state")
    observed[#observed + 1] =
        observation("EC-04", state, unsafeRemove)
    assert(state.enemies[1] == enemy)
    table.remove(state.enemies, 1)
    local cleanupRemove = removeWall(state, 22)
    observed[#observed + 1] =
        observation("EC-04-cleanup", state, cleanupRemove)

    local towerPlace = dispatch(state, command(30, "PLACE_TOWER", {
        towerType = "gun",
        col = 1,
        row = 2,
    }))
    assert(towerPlace.accepted)
    assert(#towerPlace.events == 1
        and towerPlace.events[1].type == "TOWER_PLACED")
    local tower = state.towers[1]
    local towerId = tower.id
    observed[#observed + 1] =
        observation("EC-05-setup", state, towerPlace)

    before = fingerprintState(state)
    local sellPreview = SellTowerTransaction.preview(
        state, command(31, "SELL_TOWER", {towerId = towerId})
    )
    assert(sellPreview.accepted)
    assert(sellPreview.totalInvestment == 30)
    assertUnchanged(before, fingerprintState(state),
        "EC-05 sell preview changed state")
    observed[#observed + 1] =
        observation("EC-05", state, nil, sellPreview)

    local upgrade = dispatch(state, command(
        32, "UPGRADE_TOWER", {towerId = towerId}
    ))
    assert(upgrade.accepted)
    assert(#upgrade.events == 1
        and upgrade.events[1].type == "TOWER_UPGRADED")
    assert(tower.totalInvestment == 70)
    observed[#observed + 1] =
        observation("EC-06-upgrade", state, upgrade)

    local sell = dispatch(state, command(
        33, "SELL_TOWER", {towerId = towerId}
    ))
    assert(sell.accepted)
    assert(#sell.events == 1 and sell.events[1].type == "TOWER_SOLD")
    assert(sell.events[1].totalInvestment == 70)
    assert(sell.events[1].refund == 42)
    assert(#state.towers == 0)
    observed[#observed + 1] =
        observation("EC-06-sell", state, sell)

    before = fingerprintState(state)
    local duplicate = dispatch(state, command(
        34, "SELL_TOWER", {towerId = towerId}
    ))
    assert(duplicate.accepted == false)
    assert(duplicate.code == "TARGET_NOT_FOUND")
    assert(#duplicate.events == 0)
    assertUnchanged(before, fingerprintState(state),
        "EC-07 duplicate sale changed state")
    observed[#observed + 1] =
        observation("EC-07", state, duplicate)

    state.phase = "gameover"
    local terminalCommands = {
        wallCommand(40, "PLACE_WALL", 3, 3),
        wallCommand(41, "REMOVE_WALL", 3, 3),
    }
    for index, terminalCommand in ipairs(terminalCommands) do
        before = fingerprintState(state)
        local result = dispatch(state, terminalCommand)
        assert(result.accepted == false)
        assert(result.code == "INVALID_PHASE")
        assert(#result.events == 0)
        assertUnchanged(before, fingerprintState(state),
            "EC-08 edit changed terminal state")
        observed[#observed + 1] = observation(
            "EC-08-gameover-" .. index, state, result
        )
    end

    state.phase = "victory"
    terminalCommands = {
        command(42, "UPGRADE_TOWER", {towerId = towerId}),
        command(43, "SELL_TOWER", {towerId = towerId}),
    }
    for index, terminalCommand in ipairs(terminalCommands) do
        before = fingerprintState(state)
        local result = dispatch(state, terminalCommand)
        assert(result.accepted == false)
        assert(result.code == "INVALID_PHASE")
        assert(#result.events == 0)
        assertUnchanged(before, fingerprintState(state),
            "EC-08 tower transaction changed terminal state")
        observed[#observed + 1] = observation(
            "EC-08-victory-" .. index, state, result
        )
    end

    for index = 1, 8 do
        local id = "EC-" .. string.format("%02d", index)
        local found = false
        for _, value in ipairs(observed) do
            if value:sub(1, #id) == id then
                found = true
                break
            end
        end
        assert(found, "missing observation for " .. id)
    end

    assert(state.revision == 11)
    assert(state.nextEntityId == 52)
    assert(state.economy.gold == 164)
    assert(state.economy.totalSpent == 90)
    assert(state.economy.totalEarned == 254)
    assert(#state.towers == 0)
    return joinValues(observed, "\n")
end

local function test_ec01_to_ec08_are_deterministic_and_complete()
    local first = deterministicSequence()
    local second = deterministicSequence()
    assert(first == second,
        "independent EC sequences produced different observations")
    local checksum = fingerprintChecksum(first)
    assert(checksum == "4278258681",
        "EC observation checksum changed: " .. checksum)
    print("[CHECKSUM] " .. checksum)
    assert(first:find("code=NO_SAFE_JOIN", 1, true))
    assert(first:find("type=TOWER_SOLD", 1, true))
    assert(first:find("code=INVALID_PHASE", 1, true))
    print("[PASS] EC-01~EC-08: complete deterministic transaction sequence")
end

test_ec01_to_ec08_are_deterministic_and_complete()
print("\n=== All economy_ec_integration_harness tests passed ===")
