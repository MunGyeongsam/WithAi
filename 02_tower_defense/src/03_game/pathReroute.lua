local MathUtils = require("02_utils.mathUtils")

local PathReroute = {}

local EPSILON = 0.000001

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function isPositiveInteger(value)
    return isFiniteNumber(value)
        and value > 0
        and value == math.floor(value)
end

local function isWalkable(grid, col, row, rows, cols, isWalkableCell)
    if col < 1 or col > cols or row < 1 or row > rows then
        return false
    end
    local gridRow = grid[row]
    return type(gridRow) == "table"
        and isWalkableCell(gridRow[col])
end

local function toPixel(node, cellSize)
    return (node.col - 1) * cellSize + cellSize * 0.5,
        (node.row - 1) * cellSize + cellSize * 0.5
end

local function toCell(x, y, cellSize)
    return math.floor(x / cellSize) + 1,
        math.floor(y / cellSize) + 1
end

local function hasClearLine(grid, rows, cols, cellSize, startX, startY,
        targetX, targetY, isWalkableCell)
    if not isFiniteNumber(startX) or not isFiniteNumber(startY)
        or not isFiniteNumber(targetX) or not isFiniteNumber(targetY) then
        return false
    end

    local startCol, startRow = toCell(startX, startY, cellSize)
    local targetCol, targetRow = toCell(targetX, targetY, cellSize)
    if not isWalkable(grid, startCol, startRow, rows, cols, isWalkableCell)
        or not isWalkable(
            grid, targetCol, targetRow, rows, cols, isWalkableCell
        ) then
        return false
    end

    local zeroCol = startCol - 1
    local zeroRow = startRow - 1
    local targetZeroCol = targetCol - 1
    local targetZeroRow = targetRow - 1
    local dx = targetX - startX
    local dy = targetY - startY
    local stepCol = dx >= 0 and 1 or -1
    local stepRow = dy >= 0 and 1 or -1
    local deltaCol = dx == 0 and math.huge or cellSize / math.abs(dx)
    local deltaRow = dy == 0 and math.huge or cellSize / math.abs(dy)
    local boundaryX = dx >= 0
        and (zeroCol + 1) * cellSize or zeroCol * cellSize
    local boundaryY = dy >= 0
        and (zeroRow + 1) * cellSize or zeroRow * cellSize
    local maxCol = dx == 0 and math.huge or
        (boundaryX - startX) / dx
    local maxRow = dy == 0 and math.huge or
        (boundaryY - startY) / dy

    while zeroCol ~= targetZeroCol or zeroRow ~= targetZeroRow do
        local oldCol = zeroCol
        local oldRow = zeroRow
        if math.abs(maxCol - maxRow) <= EPSILON then
            if not isWalkable(
                    grid, zeroCol + stepCol + 1, zeroRow + 1,
                    rows, cols, isWalkableCell
                )
                or not isWalkable(
                    grid, zeroCol + 1, zeroRow + stepRow + 1,
                    rows, cols, isWalkableCell
                ) then
                return false
            end
            zeroCol = zeroCol + stepCol
            zeroRow = zeroRow + stepRow
            maxCol = maxCol + deltaCol
            maxRow = maxRow + deltaRow
        elseif maxCol < maxRow then
            zeroCol = zeroCol + stepCol
            maxCol = maxCol + deltaCol
        else
            zeroRow = zeroRow + stepRow
            maxRow = maxRow + deltaRow
        end

        if zeroCol ~= targetZeroCol or zeroRow ~= targetZeroRow
            or oldCol ~= zeroCol or oldRow ~= zeroRow then
            if not isWalkable(
                    grid, zeroCol + 1, zeroRow + 1,
                    rows, cols, isWalkableCell
                ) then
                return false
            end
        end
    end

    return true
end

local function progressAt(pathLength, index)
    if pathLength <= 1 then
        return 1
    end
    return (index - 1) / (pathLength - 1)
end

local function validateActiveEnemy(enemy)
    return enemy._pendingPath == nil
        and isPositiveInteger(enemy.id)
        and type(enemy.canApplyJoinPlan) == "function"
        and type(enemy.applyJoinPlan) == "function"
        and type(enemy.waypoints) == "table"
        and isPositiveInteger(enemy.waypointIndex)
        and isFiniteNumber(enemy.x)
        and isFiniteNumber(enemy.y)
end

local function planEnemy(grid, rows, cols, cellSize, path, enemy,
        isWalkableCell)
    if enemy.flying or enemy.dead or enemy.reachedEnd then
        return nil, true
    end
    if not validateActiveEnemy(enemy) then
        return nil, false, "NO_SAFE_JOIN"
    end

    local currentTarget = enemy.waypoints[enemy.waypointIndex + 1]
    if type(currentTarget) ~= "table"
        or not isFiniteNumber(currentTarget.x)
        or not isFiniteNumber(currentTarget.y) then
        return nil, false, "NO_SAFE_JOIN"
    end

    if not hasClearLine(
            grid, rows, cols, cellSize,
            enemy.x, enemy.y, currentTarget.x, currentTarget.y,
            isWalkableCell
        ) then
        return nil, false, "ENEMY_OCCUPIES_CELL"
    end

    local completedProgress = enemy.waypointIndex
        / math.max(1, #enemy.waypoints - 1)
    local minimumProgress = math.max(
        isFiniteNumber(enemy.progress) and enemy.progress or 0,
        completedProgress
    )
    local joinIndex
    for index = 1, #path do
        if progressAt(#path, index) + EPSILON >= minimumProgress then
            local targetX, targetY = toPixel(path[index], cellSize)
            local motionX = currentTarget.x - enemy.x
            local motionY = currentTarget.y - enemy.y
            if motionX * motionX + motionY * motionY <= EPSILON then
                local previousTarget = enemy.waypoints[enemy.waypointIndex]
                if type(previousTarget) == "table" then
                    motionX = currentTarget.x - previousTarget.x
                    motionY = currentTarget.y - previousTarget.y
                end
            end
            local joinX = targetX - currentTarget.x
            local joinY = targetY - currentTarget.y
            local forwardDot = motionX * joinX + motionY * joinY
            if forwardDot >= -EPSILON and hasClearLine(
                    grid, rows, cols, cellSize,
                    currentTarget.x, currentTarget.y, targetX, targetY,
                    isWalkableCell
                ) then
                joinIndex = index
                break
            end
        end
    end
    if not joinIndex then
        return nil, false, "NO_SAFE_JOIN"
    end

    return {
        enemyId = enemy.id,
        currentTarget = {
            x = currentTarget.x,
            y = currentTarget.y,
        },
        currentWaypointIndex = enemy.waypointIndex,
        joinIndex = joinIndex,
        progress = math.max(minimumProgress,
            progressAt(#path, joinIndex)),
    }, true
end

function PathReroute.planDetailed(grid, rows, cols, cellSize, path, enemies,
        isWalkableCell)
    assert(type(isWalkableCell) == "function",
        "walkable cell predicate is required")
    enemies = enemies or {}
    if type(path) ~= "table" or #path == 0 then
        return nil, "NO_SAFE_JOIN"
    end

    local plans = {}
    local ids = {}
    for _, enemy in ipairs(enemies) do
        local plan, accepted, reason = planEnemy(
            grid, rows, cols, cellSize, path, enemy, isWalkableCell
        )
        if not accepted then
            return nil, reason or "NO_SAFE_JOIN"
        end
        if plan then
            if ids[plan.enemyId] then
                return nil, "NO_SAFE_JOIN"
            end
            ids[plan.enemyId] = true
            plans[#plans + 1] = plan
        end
    end
    return plans
end

function PathReroute.plan(grid, rows, cols, cellSize, path, enemies,
        isWalkableCell)
    assert(type(isWalkableCell) == "function",
        "walkable cell predicate is required")
    if type(path) ~= "table" or #path == 0 then
        return nil, "NO_SAFE_JOIN"
    end

    local joins = {}
    for index, enemy in ipairs(enemies or {}) do
        if enemy.flying or enemy.dead or enemy.reachedEnd then
            joins[index] = 0
        elseif not isFiniteNumber(enemy.x)
            or not isFiniteNumber(enemy.y) then
            return nil, "NO_SAFE_JOIN"
        else
            local progress = isFiniteNumber(enemy.progress)
                and enemy.progress or 0
            local progressStep = #path > 1 and 1 / (#path - 1) or 0
            local minimumProgress = math.max(0, progress - progressStep)
            local bestIndex
            local bestDistanceSquared = math.huge
            for pathIndex, node in ipairs(path) do
                local nodeProgress = progressAt(#path, pathIndex)
                if nodeProgress >= minimumProgress then
                    local targetX, targetY = toPixel(node, cellSize)
                    if hasClearLine(
                            grid, rows, cols, cellSize,
                            enemy.x, enemy.y, targetX, targetY,
                            isWalkableCell
                        ) then
                        local distanceSquared = MathUtils.distanceSquared(
                            enemy.x, enemy.y, targetX, targetY
                        )
                        if distanceSquared > EPSILON
                            and distanceSquared < bestDistanceSquared then
                            bestIndex = pathIndex
                            bestDistanceSquared = distanceSquared
                        end
                    end
                end
            end
            if not bestIndex then
                return nil, "NO_SAFE_JOIN"
            end
            joins[index] = bestIndex
        end
    end
    return joins
end

local function shadowCopy(value)
    local copy = {}
    for key, field in pairs(value) do
        copy[key] = field
    end
    return setmetatable(copy, getmetatable(value))
end

local function pendingFieldsChangedOnly(original, shadow)
    for key, value in pairs(original) do
        if key ~= "_pendingPath"
            and key ~= "_pendingJoinIndex"
            and key ~= "_pendingProgress"
            and shadow[key] ~= value then
            return false
        end
    end
    for key in pairs(shadow) do
        if key ~= "_pendingPath"
            and key ~= "_pendingJoinIndex"
            and key ~= "_pendingProgress"
            and original[key] == nil then
            return false
        end
    end
    return true
end

function PathReroute.prepareJoinApplications(enemies, path, plans)
    local byId = {}
    for _, enemy in ipairs(enemies) do
        byId[enemy.id] = enemy
    end

    local applications = {}
    for _, plan in ipairs(plans) do
        local enemy = byId[plan.enemyId]
        assert(enemy ~= nil,
            "validated enemy join target must exist")
        assert(enemy:canApplyJoinPlan(path, plan),
            "validated enemy join plan must remain applicable")
        applications[#applications + 1] = {
            enemy = enemy,
            plan = plan,
        }
    end

    for _, application in ipairs(applications) do
        local enemy = application.enemy
        local shadow = shadowCopy(enemy)
        assert(shadow:applyJoinPlan(path, application.plan),
            "validated enemy join plan must apply")
        assert(pendingFieldsChangedOnly(enemy, shadow),
            "join application changed unexpected enemy fields")
        assert(shadow._pendingPath == path
                and shadow._pendingJoinIndex == application.plan.joinIndex
                and shadow._pendingProgress == application.plan.progress,
            "join application did not produce the validated pending path")
        application.pendingPath = shadow._pendingPath
        application.pendingJoinIndex = shadow._pendingJoinIndex
        application.pendingProgress = shadow._pendingProgress
    end
    return applications
end

function PathReroute.applyJoinApplications(applications)
    for _, application in ipairs(applications) do
        local enemy = application.enemy
        enemy._pendingPath = application.pendingPath
        enemy._pendingJoinIndex = application.pendingJoinIndex
        enemy._pendingProgress = application.pendingProgress
    end
end

return PathReroute
