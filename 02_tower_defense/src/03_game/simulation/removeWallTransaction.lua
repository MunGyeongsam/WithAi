local CommandResult = require("03_game.simulation.commandResult")
local GameMap = require("03_game.gameMap")
local Pathfinder = require("03_game.pathfinder")
local PathReroute = require("03_game.pathReroute")
local EconomyPolicy = require("03_game.economyPolicy")
local PlaceWallTransaction =
    require("03_game.simulation.placeWallTransaction")

local RemoveWallTransaction = {}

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
    return {accepted = false, code = code}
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
        copied[index] = {col = node.col, row = node.row}
    end
    return copied
end

local function copyReferences(values)
    local copied = {}
    for index, value in ipairs(values or {}) do
        copied[index] = value
    end
    return copied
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
        if type(other) ~= "table"
            or node.col ~= other.col or node.row ~= other.row then
            return false
        end
    end
    return true
end

local function sameReferences(left, right)
    if type(left) ~= "table" or type(right) ~= "table"
        or #left ~= #right then
        return false
    end
    for index, value in ipairs(left) do
        if value ~= right[index] then
            return false
        end
    end
    return true
end

local function snapshotRefundPolicy()
    local policy = EconomyPolicy.wall
    assert(type(policy) == "table", "wall refund policy must be a table")
    return {
        refundRate = policy.refundRate,
        rounding = policy.rounding,
    }
end

local function sameRefundPolicy(left, right)
    return type(left) == "table"
        and left.refundRate == right.refundRate
        and left.rounding == right.rounding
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
            id = enemy.id,
            x = enemy.x,
            y = enemy.y,
            progress = enemy.progress,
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

local function sameEnemies(enemies, snapshot)
    if #enemies ~= #snapshot then
        return false
    end
    for index, enemy in ipairs(enemies) do
        local expected = snapshot[index]
        if enemy ~= expected.reference
            or enemy.id ~= expected.id
            or enemy.x ~= expected.x
            or enemy.y ~= expected.y
            or enemy.progress ~= expected.progress
            or enemy.waypointIndex ~= expected.waypointIndex
            or enemy.waypoints ~= expected.waypoints
            or enemy._pendingPath ~= expected.pendingPath
            or enemy._pendingJoinIndex ~= expected.pendingJoinIndex
            or enemy._pendingProgress ~= expected.pendingProgress
            or enemy.canApplyJoinPlan ~= expected.canApplyJoinPlan
            or enemy.applyJoinPlan ~= expected.applyJoinPlan
            or enemy.flying ~= expected.flying
            or enemy.dead ~= expected.dead
            or enemy.reachedEnd ~= expected.reachedEnd then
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
        path = copyPath(map.currentPath),
        gold = state.economy.gold,
        lives = state.economy.lives,
        totalSpent = state.economy.totalSpent,
        totalEarned = state.economy.totalEarned,
        enemies = copyReferences(state.enemies),
        enemySnapshot = snapshotEnemies(state.enemies),
        towers = copyReferences(state.towers),
        waveCurrentWave = state.wave.currentWave,
        waveQueue = copyReferences(state.wave.spawnQueue or {}),
        waveSpawnTimer = state.wave.spawnTimer,
        waveSpawning = state.wave.spawning,
        waveAllWavesComplete = state.wave.allWavesComplete,
    }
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
        and preview.installationCost == expected.installationCost
        and preview.refund == expected.refund
        and preview.goldAfter == expected.goldAfter
        and preview.totalEarnedAfter == expected.totalEarnedAfter
        and sameRefundPolicy(preview.refundPolicy, expected.refundPolicy)
        and sameJoinPlans(preview.joinPlans, expected.joinPlans)
        and sameGrid(preview.grid, expected.grid, expected.rows, expected.cols)
        and samePath(preview.path, expected.path)
end

local function assertValidState(state)
    assert(isFiniteNumber(state.revision), "state revision must be finite")
    assert(isFiniteNumber(state.tick), "state tick must be finite")
    assert(isInteger(state.nextEntityId) and state.nextEntityId > 0,
        "state nextEntityId must be a positive integer")
    assert(isFiniteNumber(state.economy.gold), "economy gold must be finite")
    assert(isFiniteNumber(state.economy.lives), "economy lives must be finite")
    assert(isFiniteNumber(state.economy.totalSpent),
        "economy totalSpent must be finite")
    assert(isFiniteNumber(state.economy.totalEarned),
        "economy totalEarned must be finite")
end

local function pathGridFrom(grid, rows, cols)
    local result = {}
    for row = 1, rows do
        result[row] = {}
        for col = 1, cols do
            result[row][col] =
                GameMap.isWalkableCell(grid[row][col]) and 0 or 1
        end
    end
    return result
end

function RemoveWallTransaction.preview(state, command)
    assertValidState(state)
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
    if map.grid[row][col] ~= GameMap.CELL_WALL then
        return rejected("TARGET_NOT_FOUND")
    end

    local candidateGrid = copyGrid(map.grid, map.rows, map.cols)
    candidateGrid[row][col] = GameMap.CELL_EMPTY
    local candidatePath = Pathfinder.findPath(
        pathGridFrom(candidateGrid, map.rows, map.cols),
        map.cols,
        map.rows,
        map.entryCol,
        map.entryRow,
        map.exitCol,
        map.exitRow
    )
    if not candidatePath then
        return rejected("PATH_BLOCKED")
    end

    local joinPlans, reason = PathReroute.planDetailed(
        candidateGrid, map.rows, map.cols, map.cellSize,
        candidatePath, state.enemies, GameMap.isWalkableCell
    )
    if not joinPlans then
        return rejected(reason or "NO_SAFE_JOIN")
    end

    local installationCost = PlaceWallTransaction.WALL_COST
    local refundPolicy = snapshotRefundPolicy()
    local refund = EconomyPolicy.getWallRefund(installationCost)
    local goldAfter = state.economy.gold + refund
    local totalEarnedAfter = state.economy.totalEarned + refund
    assert(isFiniteNumber(goldAfter) and goldAfter > state.economy.gold,
        "gold addition is not representable")
    assert(isFiniteNumber(totalEarnedAfter)
            and totalEarnedAfter > state.economy.totalEarned,
        "totalEarned addition is not representable")

    local result = {
        accepted = true,
        code = "READY",
        col = col,
        row = row,
        installationCost = installationCost,
        refund = refund,
        goldAfter = goldAfter,
        totalEarnedAfter = totalEarnedAfter,
        refundPolicy = {
            refundRate = refundPolicy.refundRate,
            rounding = refundPolicy.rounding,
        },
        grid = copyGrid(candidateGrid, map.rows, map.cols),
        path = copyPath(candidatePath),
        joinPlans = copyJoinPlans(joinPlans),
    }
    previewPlans[result] = {
        state = state,
        snapshot = snapshotState(state),
        public = {
            accepted = result.accepted,
            code = result.code,
            col = col,
            row = row,
            installationCost = installationCost,
            refund = refund,
            goldAfter = goldAfter,
            totalEarnedAfter = totalEarnedAfter,
            refundPolicy = {
                refundRate = refundPolicy.refundRate,
                rounding = refundPolicy.rounding,
            },
            rows = map.rows,
            cols = map.cols,
            grid = copyGrid(result.grid, map.rows, map.cols),
            path = copyPath(result.path),
            joinPlans = copyJoinPlans(result.joinPlans),
        },
        consumed = false,
        map = state.map,
        economy = state.economy,
        grid = candidateGrid,
        path = candidatePath,
        col = col,
        row = row,
        installationCost = installationCost,
        refund = refund,
        goldAfter = goldAfter,
        totalEarnedAfter = totalEarnedAfter,
        refundPolicy = refundPolicy,
        joinPlans = copyJoinPlans(joinPlans),
    }
    return result
end

function RemoveWallTransaction.commit(state, preview)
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
    assert(PlaceWallTransaction.WALL_COST == plan.installationCost,
        "preview is stale because wall cost changed")
    local currentPolicy = snapshotRefundPolicy()
    assert(currentPolicy.refundRate == plan.refundPolicy.refundRate
            and currentPolicy.rounding == plan.refundPolicy.rounding,
        "preview is stale because wall refund policy changed")
    assert(EconomyPolicy.getWallRefund(PlaceWallTransaction.WALL_COST)
            == plan.refund,
        "preview refund changed under current policy")

    local revision = state.revision + 1
    assert(isFiniteNumber(revision) and revision == state.revision + 1
            and revision > state.revision,
        "revision increment is not representable")
    assert(plan.goldAfter == state.economy.gold + plan.refund,
        "refund gold result changed after preview")
    assert(plan.totalEarnedAfter
            == state.economy.totalEarned + plan.refund,
        "refund totalEarned result changed after preview")

    local pathPixels = {}
    for index, node in ipairs(plan.path) do
        local x, y = state.map:cellToPixel(node.col, node.row)
        pathPixels[index] = {x = x, y = y}
    end
    local applications = PathReroute.prepareJoinApplications(
        state.enemies, pathPixels, plan.joinPlans
    )
    PathReroute.applyJoinApplications(applications)

    state.map.grid = plan.grid
    state.map.currentPath = plan.path
    state.economy.gold = plan.goldAfter
    state.economy.totalEarned = plan.totalEarnedAfter
    state.revision = revision
    plan.consumed = true
    return revision
end

function RemoveWallTransaction.handle(state, command)
    local preview = RemoveWallTransaction.preview(state, command)
    if not preview.accepted then
        return CommandResult.rejected(command.id, preview.code, state.revision)
    end

    local plan = previewPlans[preview]
    local revision = RemoveWallTransaction.commit(state, preview)
    return CommandResult.committed(command.id, revision, {
        {
            type = "WALL_REMOVED",
            col = plan.col,
            row = plan.row,
            installationCost = plan.installationCost,
            refund = plan.refund,
            refundPolicy = {
                refundRate = plan.refundPolicy.refundRate,
                rounding = plan.refundPolicy.rounding,
            },
            joinPlans = copyJoinPlans(plan.joinPlans),
        },
    })
end

return RemoveWallTransaction
