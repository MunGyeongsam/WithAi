local MathUtils = {}

function MathUtils.clamp(value, minimum, maximum)
    assert(type(value) == "number" and value == value
            and math.abs(value) < math.huge,
        "value must be finite")
    assert(type(minimum) == "number" and type(maximum) == "number"
            and minimum == minimum and maximum == maximum
            and math.abs(minimum) < math.huge
            and math.abs(maximum) < math.huge
            and minimum <= maximum,
        "bounds must be ordered finite numbers")
    return math.min(math.max(value, minimum), maximum)
end

function MathUtils.distanceSquared(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return dx * dx + dy * dy
end

function MathUtils.roundHalfUp(value)
    assert(type(value) == "number" and value == value
            and math.abs(value) < math.huge,
        "value must be finite")
    return math.floor(value + 0.5)
end

return MathUtils
