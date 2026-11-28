local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local GameplayScene = require("03_game.scenes.gameplayScene")

local function newScene()
    return GameplayScene.new(540, 960, 1)
end

local function assertAliases(scene)
    assert(scene.map == scene.gameState.map)
    assert(scene.economy == scene.gameState.economy)
    assert(scene.enemies == scene.gameState.enemies)
    assert(scene.towers == scene.gameState.towers)
    assert(scene.waveManager == scene.gameState.wave)
    assert(scene.state == scene.gameState.phase)
end

local function test_scene_fields_are_game_state_aliases()
    local scene = newScene()
    assertAliases(scene)

    local map = {}
    local economy = {}
    local enemies = {}
    local towers = {}
    local wave = {
        currentWave = 0,
        totalWaves = 10,
    }
    scene.map = map
    scene.economy = economy
    scene.enemies = enemies
    scene.towers = towers
    scene.waveManager = wave
    scene.state = GameplayScene.STATE_WAVE

    assertAliases(scene)
    assert(scene.map == map)
    assert(scene.economy == economy)
    assert(scene.enemies == enemies)
    assert(scene.towers == towers)
    assert(scene.waveManager == wave)

    scene.gameState.map = {}
    scene.gameState.economy = {}
    assert(scene.map == scene.gameState.map)
    assert(scene.economy == scene.gameState.economy)
    print("[PASS] test_scene_fields_are_game_state_aliases")
end

local function test_wall_commit_is_visible_through_aliases()
    local scene = newScene()
    scene:setInputSnapshot({
        tapped = true,
        tapX = 270,
        tapY = 390,
    })

    scene:update(1 / 60)

    assertAliases(scene)
    assert(scene.map:getCellType(5, 7) == scene.map.CELL_WALL)
    assert(scene.gameState.map:getCellType(5, 7) == scene.map.CELL_WALL)
    assert(scene.economy:getGold() == 145)
    assert(scene.gameState.revision == 1)
    print("[PASS] test_wall_commit_is_visible_through_aliases")
end

local function test_tower_commit_is_visible_through_aliases()
    local scene = newScene()
    scene:selectTowerType("slow")
    scene:setInputSnapshot({
        tapped = true,
        tapX = 30,
        tapY = 90,
    })

    scene:update(1 / 60)

    assertAliases(scene)
    assert(#scene.gameState.towers == 1)
    assert(scene.towers[1] == scene.gameState.towers[1])
    assert(scene.gameState.revision == 1)
    print("[PASS] test_tower_commit_is_visible_through_aliases")
end

local function test_start_wave_commit_is_visible_through_aliases()
    local scene = newScene()
    scene:startWave()

    assert(scene.commandProcessor:pendingCount() == 1)
    assert(scene.state == GameplayScene.STATE_BUILD)
    assert(scene.gameState.phase == GameplayScene.STATE_BUILD)

    scene:update(1 / 60)

    assertAliases(scene)
    assert(scene.state == GameplayScene.STATE_WAVE)
    assert(scene.waveManager:getCurrentWave() == 1)
    assert(scene.gameState.revision == 1)
    assert(scene.commandResults[1].events[1].type == "WAVE_STARTED")
    print("[PASS] test_start_wave_commit_is_visible_through_aliases")
end

test_scene_fields_are_game_state_aliases()
test_wall_commit_is_visible_through_aliases()
test_tower_commit_is_visible_through_aliases()
test_start_wave_commit_is_visible_through_aliases()
print("\n=== All game_state_reference_harness tests passed ===")
