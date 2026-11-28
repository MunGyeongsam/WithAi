local PathReroute = {}

local EPSILON = 0.000001
local SAMPLE_FRACTION = 0.25

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function isWalkable(grid, col, row, rows, cols, isWalkableCell)
    if col < 1 or col > cols or row < 1 or row > rows then
        return false
    end
    local cell = grid[row] and grid[row][col]
    return isWalkableCell(cell)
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
    local dx = targetX - startX
    local dy = targetY - startY
    local distance = math.sqrt(dx * dx + dy * dy)
    local steps = math.max(1,
        math.ceil(distance / (cellSize * SAMPLE_FRACTION)))
    local previousCol
    local previousRow

    for step = 0, steps do
        local ratio = step / steps
        local x = startX + dx * ratio
        local y = startY + dy * ratio
        local col, row = toCell(x, y, cellSize)
        if not isWalkable(grid, col, row, rows, cols, isWalkableCell) then
            return false
        end

        if previousCol and col ~= previousCol and row ~= previousRow then
            if not isWalkable(
                    grid, col, previousRow, rows, cols, isWalkableCell
                )
                or not isWalkable(
                    grid, previousCol, row, rows, cols, isWalkableCell
                ) then
                return false
            end
        end

        previousCol = col
        previousRow = row
    end

    return true
end

local function findTargetIndex(grid, rows, cols, cellSize, path, enemy,
        isWalkableCell)
    if enemy.flying then
        return nil, true
    end
    if enemy.dead or enemy.reachedEnd then
        return nil, true
    end
    if not isFiniteNumber(enemy.x) or not isFiniteNumber(enemy.y) then
        return nil, false
    end

    local progress = isFiniteNumber(enemy.progress) and enemy.progress or 0
    local progressStep = #path > 1 and 1 / (#path - 1) or 0
    local minimumProgress = math.max(0, progress - progressStep)
    local bestIndex
    local bestDistanceSquared = math.huge

    for index, node in ipairs(path) do
        local nodeProgress = #path > 1 and (index - 1) / (#path - 1) or 0
        if nodeProgress >= minimumProgress then
            local targetX, targetY = toPixel(node, cellSize)
            if hasClearLine(grid, rows, cols, cellSize,
                    enemy.x, enemy.y, targetX, targetY,
                    isWalkableCell) then
                local dx = targetX - enemy.x
                local dy = targetY - enemy.y
                local distanceSquared = dx * dx + dy * dy
                if distanceSquared > EPSILON
                    and distanceSquared < bestDistanceSquared then
                    bestIndex = index
                    bestDistanceSquared = distanceSquared
                end
            end
        end
    end

    return bestIndex, bestIndex ~= nil
end

function PathReroute.plan(grid, rows, cols, cellSize, path, enemies,
        isWalkableCell)
    assert(type(isWalkableCell) == "function",
        "walkable cell predicate is required")
    enemies = enemies or {}
    if type(path) ~= "table" or #path == 0 then
        return nil
    end

    local joins = {}
    for index, enemy in ipairs(enemies) do
        local targetIndex, accepted = findTargetIndex(
            grid, rows, cols, cellSize, path, enemy, isWalkableCell
        )
        if not accepted then
            return nil
        end
        joins[index] = targetIndex or 0
    end
    return joins
end

return PathReroute
