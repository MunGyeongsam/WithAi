-- ============================================================================
-- levels.lua — 레벨 데이터 (오픈 필드 맵 설정)
-- ============================================================================
local Levels = {}

-- 레벨 1: 기본 9×14 (상단 진입 → 하단 출구)
Levels[1] = {
    name = "Training Ground",
    cols = 9,
    rows = 14,
    cellSize = 60,
    entryCol = 5,
    entryRow = 1,
    exitCol = 5,
    exitRow = 14,
    startGold = 150,
    startLives = 20,
    waves = {
        {{type = "normal", count = 4, interval = 1.0}},
        {{type = "normal", count = 6, interval = 0.9}},
        {{type = "normal", count = 8, interval = 0.75}},
        {
            {type = "normal", count = 3, interval = 0.8},
            {type = "fast", count = 3, interval = 0.7},
        },
        {
            {type = "normal", count = 2, interval = 0.8},
            {type = "fast", count = 3, interval = 0.65},
            {type = "normal", count = 2, interval = 0.8},
            {type = "fast", count = 2, interval = 0.65},
        },
        {
            {type = "normal", count = 4, interval = 0.7},
            {type = "fast", count = 4, interval = 0.55},
            {type = "normal", count = 4, interval = 0.65},
            {type = "fast", count = 4, interval = 0.5},
        },
    },
}

-- 레벨 2: 좌상단 → 우하단 (대각 경로 유도)
Levels[2] = {
    name = "Crossfire",
    cols = 9,
    rows = 14,
    cellSize = 60,
    entryCol = 1,
    entryRow = 1,
    exitCol = 9,
    exitRow = 14,
    startGold = 180,
    startLives = 15,
    waves = {
        {{type = "normal", count = 8, interval = 0.9}},
        {
            {type = "normal", count = 5, interval = 0.8},
            {type = "fast", count = 4, interval = 0.65},
        },
        {
            {type = "normal", count = 4, interval = 0.8},
            {type = "tank", count = 2, interval = 1.6},
        },
        {
            {type = "fast", count = 4, interval = 0.6},
            {type = "tank", count = 2, interval = 1.4},
            {type = "fast", count = 3, interval = 0.6},
        },
        {
            {type = "normal", count = 3, interval = 0.85},
            {type = "flyer", count = 4, interval = 0.9},
        },
        {
            {type = "tank", count = 3, interval = 1.35},
            {type = "flyer", count = 5, interval = 0.8},
        },
        {
            {type = "normal", count = 4, interval = 0.7},
            {type = "fast", count = 4, interval = 0.55},
            {type = "tank", count = 3, interval = 1.25},
            {type = "flyer", count = 5, interval = 0.75},
        },
    },
}

-- 레벨 3: 양쪽 입구 (중앙 출구)
Levels[3] = {
    name = "Pincer",
    cols = 9,
    rows = 14,
    cellSize = 60,
    entryCol = 1,
    entryRow = 7,
    exitCol = 9,
    exitRow = 7,
    startGold = 200,
    startLives = 10,
    waves = {
        {
            {type = "normal", count = 5, interval = 0.8},
            {type = "fast", count = 4, interval = 0.6},
        },
        {
            {type = "normal", count = 4, interval = 0.75},
            {type = "tank", count = 3, interval = 1.3},
        },
        {
            {type = "fast", count = 5, interval = 0.55},
            {type = "flyer", count = 4, interval = 0.85},
        },
        {
            {type = "tank", count = 3, interval = 1.2},
            {type = "flyer", count = 5, interval = 0.8},
        },
        {
            {type = "normal", count = 6, interval = 0.65},
            {type = "fast", count = 4, interval = 0.55},
            {type = "normal", count = 2, interval = 0.6},
            {type = "flyer", count = 4, interval = 0.8},
        },
        {
            {type = "tank", count = 3, interval = 1.15},
            {type = "fast", count = 6, interval = 0.5},
        },
        {
            {type = "normal", count = 5, interval = 0.6},
            {type = "fast", count = 5, interval = 0.5},
            {type = "tank", count = 3, interval = 1.1},
            {type = "flyer", count = 4, interval = 0.75},
        },
        {
            {type = "normal", count = 4, interval = 0.7},
            {type = "flyer", count = 4, interval = 0.8},
            {type = "boss", count = 1, interval = 1.0},
        },
    },
}

function Levels.getLevel(index)
    return Levels[index]
end

function Levels.getCount()
    return #Levels
end

function Levels.getWaves(index)
    local level = Levels[index]
    if not level then
        return nil
    end
    return level.waves
end

return Levels
