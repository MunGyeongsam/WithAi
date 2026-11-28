local scriptDirectory = debug.getinfo(1, "S").source:match("@(.*/)") or ""
package.path = scriptDirectory .. "../../src/?.lua;" .. package.path

local MathUtils = require("02_utils.mathUtils")

local function test_clamp()
    assert(MathUtils.clamp(-1, 0, 1) == 0)
    assert(MathUtils.clamp(0.5, 0, 1) == 0.5)
    assert(MathUtils.clamp(2, 0, 1) == 1)
    local ok = pcall(MathUtils.clamp, 0 / 0, 0, 1)
    assert(not ok)
end

local function test_distance_squared()
    assert(MathUtils.distanceSquared(1, 2, 4, 6) == 25)
    assert(MathUtils.distanceSquared(-1, -1, -1, -1) == 0)
end

local function test_round_half_up()
    assert(MathUtils.roundHalfUp(2.49) == 2)
    assert(MathUtils.roundHalfUp(2.5) == 3)
    assert(MathUtils.roundHalfUp(0.1) == 0)
    local ok = pcall(MathUtils.roundHalfUp, math.huge)
    assert(not ok)
end

test_clamp()
test_distance_squared()
test_round_half_up()
print("\n=== All math_utils_harness tests passed ===")
