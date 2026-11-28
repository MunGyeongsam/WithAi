package.path = "../../src/?.lua;" .. package.path

local Levels = require("03_game.levels")

local expected = {
    {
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
    },
    {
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
    },
    {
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
    },
}

local function assertLevel(level, fingerprint, index)
    local fields = {
        "name", "cols", "rows", "cellSize",
        "entryCol", "entryRow", "exitCol", "exitRow",
        "startGold", "startLives",
    }
    for _, field in ipairs(fields) do
        assert(level[field] == fingerprint[field],
            "level " .. index .. " " .. field .. " mismatch")
    end
end

local function test_level_fingerprints()
    assert(Levels.getCount() == 3)
    for index, fingerprint in ipairs(expected) do
        assertLevel(Levels.getLevel(index), fingerprint, index)
    end
    assert(Levels.getLevel(4) == nil)
    print("[PASS] test_level_fingerprints")
end

local function waveFingerprint(waves)
    local values = {}
    for waveIndex, groups in ipairs(waves) do
        local wave = {}
        for groupIndex, group in ipairs(groups) do
            wave[groupIndex] = table.concat({
                group.type,
                tostring(group.count),
                string.format("%.2f", group.interval),
            }, ":")
        end
        values[waveIndex] = waveIndex .. "=" .. table.concat(wave, ">")
    end
    return table.concat(values, "|")
end

local function test_level_wave_matrix_fingerprints()
    local expectedWaves = {
        "1=normal:4:1.00|2=normal:6:0.90|3=normal:8:0.75|" ..
            "4=normal:3:0.80>fast:3:0.70|" ..
            "5=normal:2:0.80>fast:3:0.65>normal:2:0.80>fast:2:0.65|" ..
            "6=normal:4:0.70>fast:4:0.55>normal:4:0.65>fast:4:0.50",
        "1=normal:8:0.90|2=normal:5:0.80>fast:4:0.65|" ..
            "3=normal:4:0.80>tank:2:1.60|" ..
            "4=fast:4:0.60>tank:2:1.40>fast:3:0.60|" ..
            "5=normal:3:0.85>flyer:4:0.90|" ..
            "6=tank:3:1.35>flyer:5:0.80|" ..
            "7=normal:4:0.70>fast:4:0.55>tank:3:1.25>flyer:5:0.75",
        "1=normal:5:0.80>fast:4:0.60|" ..
            "2=normal:4:0.75>tank:3:1.30|" ..
            "3=fast:5:0.55>flyer:4:0.85|" ..
            "4=tank:3:1.20>flyer:5:0.80|" ..
            "5=normal:6:0.65>fast:4:0.55>normal:2:0.60>flyer:4:0.80|" ..
            "6=tank:3:1.15>fast:6:0.50|" ..
            "7=normal:5:0.60>fast:5:0.50>tank:3:1.10>flyer:4:0.75|" ..
            "8=normal:4:0.70>flyer:4:0.80>boss:1:1.00",
    }
    local expectedCounts = {6, 7, 8}

    for levelIndex = 1, 3 do
        local waves = Levels.getWaves(levelIndex)
        assert(#waves == expectedCounts[levelIndex],
            "level " .. levelIndex .. " wave count mismatch")
        assert(waveFingerprint(waves) == expectedWaves[levelIndex],
            "level " .. levelIndex .. " wave fingerprint mismatch")
    end
    assert(Levels.getWaves(4) == nil)
    print("[PASS] test_level_wave_matrix_fingerprints")
end

test_level_fingerprints()
test_level_wave_matrix_fingerprints()
print("\n=== All levels_harness tests passed ===")
