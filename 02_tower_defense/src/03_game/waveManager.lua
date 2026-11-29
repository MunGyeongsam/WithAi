-- ============================================================================
-- waveManager.lua — 웨이브 스폰 관리 (Xeno Tactic 스타일)
-- ============================================================================
local Enemy = require("03_game.enemy")
local Levels = require("03_game.levels")

local WaveManager = {}
WaveManager.__index = WaveManager

local function isFiniteNumber(value)
    return type(value) == "number"
        and value == value
        and math.abs(value) < math.huge
end

local function validateContiguousIndices(values, context)
    local count = 0
    local highestIndex = 0
    for index in pairs(values) do
        if isFiniteNumber(index)
            and index >= 1
            and index == math.floor(index) then
            count = count + 1
            highestIndex = math.max(highestIndex, index)
        end
    end
    assert(count == highestIndex, context .. " must have contiguous indices")
end

local function validateWaveData(waves)
    assert(type(waves) == "table", "level waves must be a table")
    validateContiguousIndices(waves, "level waves")
    assert(#waves > 0, "level must contain at least one wave")

    for waveIndex, groups in ipairs(waves) do
        local waveLabel = "wave " .. waveIndex
        assert(type(groups) == "table", waveLabel .. " must contain at least one group")
        validateContiguousIndices(groups, waveLabel .. " groups")
        assert(#groups > 0, waveLabel .. " must contain at least one group")
        for groupIndex, group in ipairs(groups) do
            local prefix = waveLabel .. " group " .. groupIndex
            assert(type(group) == "table", prefix .. " must be a table")
            assert(type(group.type) == "string"
                    and Enemy.DEFS[group.type] ~= nil,
                prefix .. " has an unknown enemy type")
            assert(isFiniteNumber(group.count)
                    and group.count == math.floor(group.count)
                    and group.count > 0,
                prefix .. " count must be a positive integer")
            assert(isFiniteNumber(group.interval) and group.interval >= 0,
                prefix .. " interval must be a non-negative finite number")
        end
    end
end

function WaveManager.new(levelIndex)
    if levelIndex == nil then
        levelIndex = 1
    end
    assert(isFiniteNumber(levelIndex)
            and levelIndex == math.floor(levelIndex)
            and levelIndex >= 1,
        "levelIndex must be a positive integer")

    local level = Levels.getLevel(levelIndex)
    assert(level, "unknown levelIndex: " .. tostring(levelIndex))
    local waves = Levels.getWaves(levelIndex)
    validateWaveData(waves)

    local self = setmetatable({}, WaveManager)
    self.levelIndex = levelIndex
    self.waveData = waves
    self.currentWave = 0
    self.totalWaves = #waves
    self.spawnQueue = {}
    self.spawnTimer = 0
    self.spawning = false
    self.allWavesComplete = false
    return self
end

function WaveManager:startNextWave()
    if self.currentWave >= self.totalWaves then
        self.allWavesComplete = true
        return false
    end

    self.currentWave = self.currentWave + 1
    self.allWavesComplete = self.currentWave >= self.totalWaves
    self.spawnQueue = {}
    self.spawnTimer = 0
    self.spawning = true

    local waveGroups = self.waveData[self.currentWave]
    local delay = 0
    for _, group in ipairs(waveGroups) do
        for _ = 1, group.count do
            self.spawnQueue[#self.spawnQueue + 1] = {
                type = group.type,
                delay = delay,
            }
            delay = delay + group.interval
        end
    end

    return true
end

--- 적 스폰 (waypoints는 caller가 제공)
-- @param dt number
-- @param groundWaypoints table 지상 경로 (픽셀)
-- @param entryPixel table {x, y}
-- @param exitPixel table {x, y}
-- @return table|nil 스폰된 적 배열
function WaveManager:update(dt, groundWaypoints, entryPixel, exitPixel)
    if not self.spawning then return nil end
    if #self.spawnQueue == 0 then
        self.spawning = false
        return nil
    end

    self.spawnTimer = self.spawnTimer + dt

    local spawned = {}
    while #self.spawnQueue > 0 and self.spawnQueue[1].delay <= self.spawnTimer do
        local entry = table.remove(self.spawnQueue, 1)
        local enemy = Enemy.new(entry.type, groundWaypoints, entryPixel, exitPixel)
        if enemy then
            spawned[#spawned + 1] = enemy
        end
    end

    if #spawned > 0 then
        return spawned
    end
    return nil
end

function WaveManager:isWaveInProgress()
    return self.spawning or #self.spawnQueue > 0
end

function WaveManager:getCurrentWave()
    return self.currentWave
end

function WaveManager:getTotalWaves()
    return self.totalWaves
end

function WaveManager:getNextThreat(...)
    assert(select("#", ...) == 0, "getNextThreat does not accept a wave index")
    assert(isFiniteNumber(self.currentWave)
            and self.currentWave == math.floor(self.currentWave)
            and self.currentWave >= 0
            and self.currentWave <= self.totalWaves,
        "currentWave must be within the level wave range")

    local nextIndex = self.currentWave + 1
    local result = {
        available = nextIndex <= self.totalWaves,
        currentWave = self.currentWave,
        totalWaves = self.totalWaves,
        allWavesComplete = self.allWavesComplete,
        isFinal = nextIndex == self.totalWaves,
        groups = {},
    }
    if not result.available then
        return result
    end

    result.waveIndex = nextIndex
    local waveGroups = self.waveData[nextIndex]
    assert(type(waveGroups) == "table" and #waveGroups > 0,
        "next wave must contain at least one group")
    for _, group in ipairs(waveGroups) do
        local def = Enemy.DEFS[group.type]
        assert(def, "next wave has an unknown enemy type: " .. tostring(group.type))
        local traits = {def.flying and "air" or "ground"}
        -- Use the existing specialist definitions as classification thresholds.
        if def.speed >= Enemy.DEFS.fast.speed then
            traits[#traits + 1] = "fast"
        end
        if def.hp >= Enemy.DEFS.tank.hp then
            traits[#traits + 1] = "high_health"
        end
        if group.type == "boss" then
            traits[#traits + 1] = "boss"
        end

        local countBand = "large"
        if group.count <= 3 then
            countBand = "small"
        elseif group.count <= 6 then
            countBand = "medium"
        end
        result.groups[#result.groups + 1] = {
            type = group.type,
            count = group.count,
            countBand = countBand,
            interval = group.interval,
            traits = traits,
        }
    end
    return result
end

return WaveManager
