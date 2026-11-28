local CommandResult = require("03_game.simulation.commandResult")
local GameMap = require("03_game.gameMap")
local Pathfinder = require("03_game.pathfinder")
local PathReroute = require("03_game.pathReroute")

local PlaceWallTransaction = {}

local WALL_COST = 5
local previewPlans = setmetatable({}, {__mode = "k"})

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function isInteger(value)
    return isFiniteNumber(value) and value == math.floor(value)
end

local function rejected(code)
    return {
        accepted = false,
        code = code,
    }
end

local function copyGrid(grid, rows, cols)
    local copied = {}
    for row = 1, rows do
        copied[row] = {}
        for col = 1, cols do
            copied[row][col] = grid[row][col]
        end
    end
    return copied
end

local function copyPath(path)
    local copied = {}
    for index, node in ipairs(path) do
        copied[index] = {
            col = node.col,
            row = node.row,
        }
    end
    return copied
end

local function pathGridFrom(grid, rows, cols)
    local pathGrid = {}
    for row = 1, rows do
        pathGrid[row] = {}
        for col = 1, cols do
            local cell = grid[row][col]
            if GameMap.isWalkableCell(cell) then
                pathGrid[row][col] = 0
            else
                pathGrid[row][col] = 1
            end
        end
    end
    return pathGrid
end

local function copyArrayReferences(array)
    local copied = {}
    for index, value in ipairs(array) do
        copied[index] = value
    end
    return copied
end

local function sameNumberArray(left, right)
    if type(left) ~= "table" or type(right) ~= "table"
        or #left ~= #right then
        return false
    end
    for index, value in ipairs(left) do
        if type(value) ~= "number" or value ~= right[index] then
            return false
        end
    end
    return true
end

local function copyJoinPlans(plans)
    local copied = {}
    for index, plan in ipairs(plans) do
        copied[index] = {
            enemyId = plan.enemyId,
            currentTarget = {
                x = plan.currentTarget.x,
                y = plan.currentTarget.y,
            },
            currentWaypointIndex = plan.currentWaypointIndex,
            joinIndex = plan.joinIndex,
            progress = plan.progress,
        }
    end
    return copied
end

local function sameJoinPlans(left, right)
    if type(left) ~= "table" or type(right) ~= "table"
        or #left ~= #right then
        return false
    end
    for index, plan in ipairs(left) do
        local other = right[index]
        if type(plan) ~= "table" or type(other) ~= "table"
            or plan.enemyId ~= other.enemyId
            or type(plan.currentTarget) ~= "table"
            or type(other.currentTarget) ~= "table"
            or plan.currentTarget.x ~= other.currentTarget.x
            or plan.currentTarget.y ~= other.currentTarget.y
            or plan.currentWaypointIndex ~= other.currentWaypointIndex
            or plan.joinIndex ~= other.joinIndex
            or plan.progress ~= other.progress then
            return false
        end
    end
    return true
end

local function snapshotEnemies(enemies)
    local snapshot = {}
    for index, enemy in ipairs(enemies) do
        snapshot[index] = {
            reference = enemy,
            x = enemy.x,
            y = enemy.y,
            progress = enemy.progress,
            id = enemy.id,
            waypointIndex = enemy.waypointIndex,
            waypoints = enemy.waypoints,
            pendingPath = enemy._pendingPath,
            pendingJoinIndex = enemy._pendingJoinIndex,
            pendingProgress = enemy._pendingProgress,
            canApplyJoinPlan = enemy.canApplyJoinPlan,
            applyJoinPlan = enemy.applyJoinPlan,
            flying = enemy.flying,
            dead = enemy.dead,
            reachedEnd = enemy.reachedEnd,
        }
    end
    return snapshot
end

local function sameEnemies(left, right)
    if #left ~= #right then
        return false
    end
    for index, enemy in ipairs(left) do
        local snapshot = right[index]
        if type(snapshot) ~= "table"
            or enemy ~= snapshot.reference
            or enemy.x ~= snapshot.x
            or enemy.y ~= snapshot.y
            or enemy.progress ~= snapshot.progress
            or enemy.id ~= snapshot.id
            or enemy.waypointIndex ~= snapshot.waypointIndex
            or enemy.waypoints ~= snapshot.waypoints
            or enemy._pendingPath ~= snapshot.pendingPath
            or enemy._pendingJoinIndex ~= snapshot.pendingJoinIndex
            or enemy._pendingProgress ~= snapshot.pendingProgress
            or enemy.canApplyJoinPlan ~= snapshot.canApplyJoinPlan
            or enemy.applyJoinPlan ~= snapshot.applyJoinPlan
            or enemy.flying ~= snapshot.flying
            or enemy.dead ~= snapshot.dead
            or enemy.reachedEnd ~= snapshot.reachedEnd then
            return false
        end
    end
    return true
end

local function snapshotState(state)
    local map = state.map
    return {
        phase = state.phase,
        revision = state.revision,
        tick = state.tick,
        nextEntityId = state.nextEntityId,
        rows = map.rows,
        cols = map.cols,
        cellSize = map.cellSize,
        entryCol = map.entryCol,
        entryRow = map.entryRow,
        exitCol = map.exitCol,
        exitRow = map.exitRow,
        grid = copyGrid(map.grid, map.rows, map.cols),
        path = map.currentPath and copyPath(map.currentPath) or nil,
        gold = state.economy.gold,
        lives = state.economy.lives,
        totalSpent = state.economy.totalSpent,
        totalEarned = state.economy.totalEarned,
        enemies = copyArrayReferences(state.enemies),
        enemySnapshot = snapshotEnemies(state.enemies),
        towers = copyArrayReferences(state.towers),
        waveCurrentWave = state.wave.currentWave,
        waveQueue = copyArrayReferences(state.wave.spawnQueue or {}),
        waveSpawnTimer = state.wave.spawnTimer,
        waveSpawning = state.wave.spawning,
        waveAllWavesComplete = state.wave.allWavesComplete,
    }
end

local function sameGrid(left, right, rows, cols)
    if type(left) ~= "table" or type(right) ~= "table" then
        return left == right
    end
    for row = 1, rows do
        if type(left[row]) ~= "table" or type(right[row]) ~= "table" then
            return false
        end
        for col = 1, cols do
            if left[row][col] ~= right[row][col] then
                return false
            end
        end
    end
    return true
end

local function samePath(left, right)
    if left == nil or right == nil then
        return left == right
    end
    if #left ~= #right then
        return false
    end
    for index, node in ipairs(left) do
        local other = right[index]
        if type(node) ~= "table" or type(other) ~= "table"
            or node.col ~= other.col or node.row ~= other.row then
            return false
        end
    end
    return true
end

local function sameReferences(left, right)
    if #left ~= #right then
        return false
    end
    for index, value in ipairs(left) do
        if right[index] ~= value then
            return false
        end
    end
    return true
end

local function matchesSnapshot(state, snapshot)
    local map = state.map
    return state.phase == snapshot.phase
        and state.revision == snapshot.revision
        and state.tick == snapshot.tick
        and state.nextEntityId == snapshot.nextEntityId
        and map.rows == snapshot.rows
        and map.cols == snapshot.cols
        and map.cellSize == snapshot.cellSize
        and map.entryCol == snapshot.entryCol
        and map.entryRow == snapshot.entryRow
        and map.exitCol == snapshot.exitCol
        and map.exitRow == snapshot.exitRow
        and sameGrid(map.grid, snapshot.grid, snapshot.rows, snapshot.cols)
        and samePath(map.currentPath, snapshot.path)
        and state.economy.gold == snapshot.gold
        and state.economy.lives == snapshot.lives
        and state.economy.totalSpent == snapshot.totalSpent
        and state.economy.totalEarned == snapshot.totalEarned
        and sameReferences(state.enemies, snapshot.enemies)
        and sameEnemies(state.enemies, snapshot.enemySnapshot)
        and sameReferences(state.towers, snapshot.towers)
        and state.wave.currentWave == snapshot.waveCurrentWave
        and sameReferences(state.wave.spawnQueue or {}, snapshot.waveQueue)
        and state.wave.spawnTimer == snapshot.waveSpawnTimer
        and state.wave.spawning == snapshot.waveSpawning
        and state.wave.allWavesComplete == snapshot.waveAllWavesComplete
end

local function matchesPublicPreview(preview, expected)
    return type(preview) == "table"
        and preview.accepted == expected.accepted
        and preview.code == expected.code
        and preview.col == expected.col
        and preview.row == expected.row
        and preview.cost == expected.cost
        and sameNumberArray(preview.reroutes, expected.reroutes)
        and sameJoinPlans(preview.joinPlans, expected.joinPlans)
        and sameGrid(preview.grid, expected.grid, expected.rows, expected.cols)
        and samePath(preview.path, expected.path)
end

local function assertValidTransactionState(state)
    assert(isFiniteNumber(state.revision), "state revision must be finite")
    assert(isFiniteNumber(state.tick), "state tick must be finite")
    assert(isFiniteNumber(state.nextEntityId),
        "state nextEntityId must be finite")
    assert(isFiniteNumber(state.economy.gold), "economy gold must be finite")
    assert(isFiniteNumber(state.economy.lives), "economy lives must be finite")
    assert(isFiniteNumber(state.economy.totalSpent),
        "economy totalSpent must be finite")
    assert(isFiniteNumber(state.economy.totalEarned),
        "economy totalEarned must be finite")
end

function PlaceWallTransaction.preview(state, command)
    assertValidTransactionState(state)
    if state.phase ~= "build" and state.phase ~= "wave" then
        return rejected("INVALID_PHASE")
    end

    local payload = type(command) == "table" and command.payload or nil
    if type(payload) ~= "table"
        or type(payload.col) ~= "number"
        or type(payload.row) ~= "number" then
        return rejected("INVALID_COMMAND")
    end

    local map = state.map
    local col = payload.col
    local row = payload.row
    if not isInteger(col) or not isInteger(row)
        or col < 1 or col > map.cols
        or row < 1 or row > map.rows then
        return rejected("INVALID_CELL")
    end

    if map.grid[row][col] ~= GameMap.CELL_EMPTY then
        return rejected("CELL_OCCUPIED")
    end

    if state.economy.gold < WALL_COST then
        return rejected("INSUFFICIENT_GOLD")
    end

    local candidateGrid = copyGrid(map.grid, map.rows, map.cols)
    candidateGrid[row][col] = GameMap.CELL_WALL
    local candidatePathGrid = pathGridFrom(candidateGrid, map.rows, map.cols)
    local candidatePath = Pathfinder.findPath(
        candidatePathGrid,
        map.cols,
        map.rows,
        map.entryCol,
        map.entryRow,
        map.exitCol,
        map.exitRow
    )
    if candidatePath == nil then
        return rejected("PATH_BLOCKED")
    end

    local joinPlans, rerouteCode = PathReroute.planDetailed(
        candidateGrid, map.rows, map.cols, map.cellSize,
        candidatePath, state.enemies, GameMap.isWalkableCell
    )
    if not joinPlans then
        return rejected(rerouteCode or "NO_SAFE_JOIN")
    end

    local reroutes = {}
    local joinById = {}
    for _, plan in ipairs(joinPlans) do
        joinById[plan.enemyId] = plan.joinIndex
    end
    for index, enemy in ipairs(state.enemies) do
        reroutes[index] = joinById[enemy.id] or 0
    end

    local result = {
        accepted = true,
        code = "READY",
        col = col,
        row = row,
        grid = copyGrid(candidateGrid, map.rows, map.cols),
        path = copyPath(candidatePath),
        cost = WALL_COST,
        reroutes = copyArrayReferences(reroutes),
        joinPlans = copyJoinPlans(joinPlans),
    }
    previewPlans[result] = {
        state = state,
        snapshot = snapshotState(state),
        public = {
            accepted = result.accepted,
            code = result.code,
            col = result.col,
            row = result.row,
            cost = result.cost,
            reroutes = copyArrayReferences(result.reroutes),
            joinPlans = copyJoinPlans(result.joinPlans),
            rows = map.rows,
            cols = map.cols,
            grid = copyGrid(result.grid, map.rows, map.cols),
            path = copyPath(result.path),
        },
        consumed = false,
        map = state.map,
        economy = state.economy,
        grid = candidateGrid,
        path = candidatePath,
        col = col,
        row = row,
        cost = WALL_COST,
        reroutes = copyArrayReferences(reroutes),
        joinPlans = copyJoinPlans(joinPlans),
    }
    return result
end

function PlaceWallTransaction.commit(state, preview)
    local plan = previewPlans[preview]
    assert(plan ~= nil, "cannot commit an unknown preview")
    assert(plan.state == state, "preview belongs to a different state")
    assert(plan.consumed == false, "preview has already been committed")
    assert(matchesPublicPreview(preview, plan.public),
        "preview data changed after creation")
    assert(plan.map == state.map and plan.economy == state.economy,
        "preview is stale because state ownership changed")
    assert(state.revision == plan.snapshot.revision,
        "preview is stale because the revision changed")
    assert(matchesSnapshot(state, plan.snapshot),
        "preview is stale because the transaction inputs changed")

    assertValidTransactionState(state)
    local gold = state.economy.gold - plan.cost
    local totalSpent = state.economy.totalSpent + plan.cost
    local revision = state.revision + 1
    assert(isFiniteNumber(gold) and gold < state.economy.gold,
        "gold subtraction is not representable")
    assert(isFiniteNumber(totalSpent)
            and totalSpent > state.economy.totalSpent,
        "totalSpent addition is not representable")
    assert(isFiniteNumber(revision) and revision == state.revision + 1
            and revision > state.revision,
        "revision increment is not representable")

    local pathPixels = {}
    for index, node in ipairs(plan.path) do
        local x, y = state.map:cellToPixel(node.col, node.row)
        pathPixels[index] = {x = x, y = y}
    end
    local joins = {}
    for _, joinPlan in ipairs(plan.joinPlans) do
        local found = false
        for _, enemy in ipairs(state.enemies) do
            if enemy.id == joinPlan.enemyId then
                assert(enemy:canApplyJoinPlan(pathPixels, joinPlan),
                    "validated enemy join plan must remain applicable")
                joins[#joins + 1] = {
                    enemy = enemy,
                    plan = joinPlan,
                }
                found = true
                break
            end
        end
        assert(found, "validated enemy join target must exist")
    end
    for _, join in ipairs(joins) do
        assert(join.enemy:applyJoinPlan(pathPixels, join.plan),
            "validated enemy join plan must apply")
    end

    state.map.grid = plan.grid
    state.map.currentPath = plan.path
    state.economy.gold = gold
    state.economy.totalSpent = totalSpent
    state.revision = revision
    plan.consumed = true

    return revision
end

function PlaceWallTransaction.handle(state, command)
    local preview = PlaceWallTransaction.preview(state, command)
    if not preview.accepted then
        return CommandResult.rejected(
            command.id,
            preview.code,
            state.revision
        )
    end

    local revision = PlaceWallTransaction.commit(state, preview)
    return CommandResult.committed(command.id, revision, {
        {
            type = "WALL_PLACED",
            col = previewPlans[preview].col,
            row = previewPlans[preview].row,
            cost = previewPlans[preview].cost,
            reroutes = copyArrayReferences(previewPlans[preview].reroutes),
            joinPlans = copyJoinPlans(previewPlans[preview].joinPlans),
        },
    })
end

PlaceWallTransaction.WALL_COST = WALL_COST

return PlaceWallTransaction
