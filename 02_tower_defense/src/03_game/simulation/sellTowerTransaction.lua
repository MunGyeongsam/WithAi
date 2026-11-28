local CommandResult = require("03_game.simulation.commandResult")
local EconomyPolicy = require("03_game.economyPolicy")
local GameMap = require("03_game.gameMap")
local Pathfinder = require("03_game.pathfinder")
local PathReroute = require("03_game.pathReroute")

local SellTowerTransaction = {}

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
    if #left ~= #right then
        return false
    end
    for index, value in ipairs(left) do
        if value ~= right[index] then
            return false
        end
    end
    return true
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

local function snapshotRefundPolicy()
    local policy = EconomyPolicy.wall
    assert(type(policy) == "table", "tower refund policy must be a table")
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

local function captureTower(tower)
    return {
        reference = tower,
        id = tower.id,
        type = tower.type,
        x = tower.x,
        y = tower.y,
        level = tower.level,
        range = tower.range,
        damage = tower.damage,
        fireRate = tower.fireRate,
        slow = tower.slow,
        slowDuration = tower.slowDuration,
        splash = tower.splash,
        targetAir = tower.targetAir,
        totalInvestment = tower.totalInvestment,
        cooldown = tower.cooldown,
        target = tower.target,
    }
end

local function towerMatchesSnapshot(tower, snapshot)
    return tower == snapshot.reference
        and tower.id == snapshot.id
        and tower.type == snapshot.type
        and tower.x == snapshot.x
        and tower.y == snapshot.y
        and tower.level == snapshot.level
        and tower.range == snapshot.range
        and tower.damage == snapshot.damage
        and tower.fireRate == snapshot.fireRate
        and tower.slow == snapshot.slow
        and tower.slowDuration == snapshot.slowDuration
        and tower.splash == snapshot.splash
        and tower.targetAir == snapshot.targetAir
        and tower.totalInvestment == snapshot.totalInvestment
        and tower.cooldown == snapshot.cooldown
        and tower.target == snapshot.target
end

local function snapshotEnemies(enemies)
    local snapshots = {}
    for index, enemy in ipairs(enemies) do
        snapshots[index] = {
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
    return snapshots
end

local function enemiesMatchSnapshot(enemies, snapshots)
    if #enemies ~= #snapshots then
        return false
    end
    for index, enemy in ipairs(enemies) do
        local snapshot = snapshots[index]
        if enemy ~= snapshot.reference
            or enemy.id ~= snapshot.id
            or enemy.x ~= snapshot.x
            or enemy.y ~= snapshot.y
            or enemy.progress ~= snapshot.progress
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
    local towerSnapshots = {}
    for index, tower in ipairs(state.towers) do
        towerSnapshots[index] = captureTower(tower)
    end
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
        enemies = copyReferences(state.enemies),
        enemySnapshots = snapshotEnemies(state.enemies),
        towers = copyReferences(state.towers),
        towerSnapshots = towerSnapshots,
        waveCurrentWave = state.wave.currentWave,
        waveQueue = copyReferences(state.wave.spawnQueue or {}),
        waveSpawnTimer = state.wave.spawnTimer,
        waveSpawning = state.wave.spawning,
        waveAllWavesComplete = state.wave.allWavesComplete,
    }
end

local function matchesSnapshot(state, snapshot)
    local map = state.map
    if state.phase ~= snapshot.phase
        or state.revision ~= snapshot.revision
        or state.tick ~= snapshot.tick
        or state.nextEntityId ~= snapshot.nextEntityId
        or map.rows ~= snapshot.rows
        or map.cols ~= snapshot.cols
        or map.cellSize ~= snapshot.cellSize
        or map.entryCol ~= snapshot.entryCol
        or map.entryRow ~= snapshot.entryRow
        or map.exitCol ~= snapshot.exitCol
        or map.exitRow ~= snapshot.exitRow
        or not sameGrid(map.grid, snapshot.grid, snapshot.rows, snapshot.cols)
        or not samePath(map.currentPath, snapshot.path)
        or state.economy.gold ~= snapshot.gold
        or state.economy.lives ~= snapshot.lives
        or state.economy.totalSpent ~= snapshot.totalSpent
        or state.economy.totalEarned ~= snapshot.totalEarned
        or not sameReferences(state.enemies, snapshot.enemies)
        or not enemiesMatchSnapshot(state.enemies, snapshot.enemySnapshots)
        or not sameReferences(state.towers, snapshot.towers)
        or state.wave.currentWave ~= snapshot.waveCurrentWave
        or not sameReferences(state.wave.spawnQueue or {}, snapshot.waveQueue)
        or state.wave.spawnTimer ~= snapshot.waveSpawnTimer
        or state.wave.spawning ~= snapshot.waveSpawning
        or state.wave.allWavesComplete ~=
            snapshot.waveAllWavesComplete then
        return false
    end

    for index, tower in ipairs(state.towers) do
        if not towerMatchesSnapshot(tower, snapshot.towerSnapshots[index]) then
            return false
        end
    end
    return true
end

local function matchesPublicPreview(preview, expected)
    return type(preview) == "table"
        and preview.accepted == expected.accepted
        and preview.code == expected.code
        and preview.towerId == expected.towerId
        and preview.towerType == expected.towerType
        and preview.col == expected.col
        and preview.row == expected.row
        and preview.totalInvestment == expected.totalInvestment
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
    assert(isFiniteNumber(state.economy.gold),
        "economy gold must be finite")
    assert(isFiniteNumber(state.economy.lives),
        "economy lives must be finite")
    assert(isFiniteNumber(state.economy.totalSpent),
        "economy totalSpent must be finite")
    assert(isFiniteNumber(state.economy.totalEarned),
        "economy totalEarned must be finite")
end

local function findTowerById(towers, towerId)
    local found
    local foundIndex
    for index, tower in ipairs(towers) do
        if tower.id == towerId then
            assert(found == nil, "tower IDs must be unique")
            found = tower
            foundIndex = index
        end
    end
    return found, foundIndex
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

function SellTowerTransaction.preview(state, command)
    assertValidState(state)
    if state.phase ~= "build" and state.phase ~= "wave" then
        return rejected("INVALID_PHASE")
    end

    local payload = type(command) == "table" and command.payload or nil
    if type(payload) ~= "table"
        or not isInteger(payload.towerId)
        or payload.towerId <= 0 then
        return rejected("INVALID_COMMAND")
    end

    local tower, towerIndex =
        findTowerById(state.towers, payload.towerId)
    if not tower then
        return rejected("TARGET_NOT_FOUND")
    end
    assert(isFiniteNumber(tower.totalInvestment)
            and tower.totalInvestment > 0,
        "tower totalInvestment must be a finite positive number")
    assert(isFiniteNumber(tower.x) and isFiniteNumber(tower.y),
        "tower position must be finite")

    local map = state.map
    local col, row = map:pixelToCell(tower.x, tower.y)
    assert(isInteger(col) and isInteger(row)
            and col >= 1 and col <= map.cols
            and row >= 1 and row <= map.rows,
        "tower position must be inside the map")
    assert(map.grid[row][col] == GameMap.CELL_TOWER,
        "tower target must occupy a tower cell")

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

    local refundPolicy = snapshotRefundPolicy()
    local refund = EconomyPolicy.getTowerRefund(tower.totalInvestment)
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
        towerId = tower.id,
        towerType = tower.type,
        col = col,
        row = row,
        totalInvestment = tower.totalInvestment,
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
            towerId = result.towerId,
            towerType = result.towerType,
            col = result.col,
            row = result.row,
            totalInvestment = result.totalInvestment,
            refund = result.refund,
            goldAfter = result.goldAfter,
            totalEarnedAfter = result.totalEarnedAfter,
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
        towers = state.towers,
        tower = tower,
        towerIndex = towerIndex,
        grid = candidateGrid,
        path = candidatePath,
        col = col,
        row = row,
        totalInvestment = tower.totalInvestment,
        refund = refund,
        goldAfter = goldAfter,
        totalEarnedAfter = totalEarnedAfter,
        refundPolicy = refundPolicy,
        joinPlans = copyJoinPlans(joinPlans),
    }
    return result
end

function SellTowerTransaction.commit(state, preview)
    local plan = previewPlans[preview]
    assert(plan ~= nil, "cannot commit an unknown preview")
    assert(plan.state == state, "preview belongs to a different state")
    assert(plan.consumed == false, "preview has already been committed")
    assert(matchesPublicPreview(preview, plan.public),
        "preview data changed after creation")
    assert(plan.map == state.map
            and plan.economy == state.economy
            and plan.towers == state.towers,
        "preview is stale because state ownership changed")
    assert(state.revision == plan.snapshot.revision,
        "preview is stale because the revision changed")
    assert(matchesSnapshot(state, plan.snapshot),
        "preview is stale because the transaction inputs changed")

    local currentPolicy = snapshotRefundPolicy()
    assert(currentPolicy.refundRate == plan.refundPolicy.refundRate
            and currentPolicy.rounding == plan.refundPolicy.rounding,
        "preview is stale because tower refund policy changed")
    assert(EconomyPolicy.getTowerRefund(plan.totalInvestment) == plan.refund,
        "preview refund changed under current policy")
    assert(state.towers[plan.towerIndex] == plan.tower
            and plan.tower.totalInvestment == plan.totalInvestment,
        "preview tower target changed after preview")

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
    table.remove(state.towers, plan.towerIndex)
    state.economy.gold = plan.goldAfter
    state.economy.totalEarned = plan.totalEarnedAfter
    state.revision = revision
    plan.consumed = true
    return revision
end

function SellTowerTransaction.handle(state, command)
    local preview = SellTowerTransaction.preview(state, command)
    if not preview.accepted then
        return CommandResult.rejected(command.id, preview.code, state.revision)
    end

    local plan = previewPlans[preview]
    local revision = SellTowerTransaction.commit(state, preview)
    return CommandResult.committed(command.id, revision, {
        {
            type = "TOWER_SOLD",
            towerId = plan.tower.id,
            towerType = plan.tower.type,
            col = plan.col,
            row = plan.row,
            totalInvestment = plan.totalInvestment,
            refund = plan.refund,
            refundPolicy = {
                refundRate = plan.refundPolicy.refundRate,
                rounding = plan.refundPolicy.rounding,
            },
            joinPlans = copyJoinPlans(plan.joinPlans),
        },
    })
end

return SellTowerTransaction
