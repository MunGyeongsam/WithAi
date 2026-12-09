-- 08 메타테이블 실습 과제 — 모범 답안 (강사용)
-- 검증: lua lua_tuto/assignments/08_metatables/metatable_tasks_test.lua answers

local M = {}

-- 문제 1. 기본값 테이블
function M.withDefaults(t, defaults)
  return setmetatable(t, { __index = defaults })
end

-- 문제 2. 읽기 전용 테이블
function M.readOnly(t)
  return setmetatable({}, {
    __index = t,
    __newindex = function(_, key)
      error("read-only: " .. tostring(key), 2)
    end,
  })
end

-- 문제 3. Stats 값 타입
local Stats = {}
Stats.__index = Stats
Stats.DEFAULT = { hp = 100, atk = 10, def = 5 }

function Stats.new(o)
  o = o or {}
  local d = Stats.DEFAULT
  return setmetatable({
    hp = o.hp or d.hp,
    atk = o.atk or d.atk,
    def = o.def or d.def,
  }, Stats)
end

function Stats.__add(a, b)
  return Stats.new({ hp = a.hp + b.hp, atk = a.atk + b.atk, def = a.def + b.def })
end

function Stats.__mul(a, b)
  if type(a) == "number" then
    a, b = b, a
  end
  if type(b) ~= "number" then
    error("Stats can only be multiplied by a number", 2)
  end
  return Stats.new({ hp = a.hp * b, atk = a.atk * b, def = a.def * b })
end

function Stats.__eq(a, b)
  return a.hp == b.hp and a.atk == b.atk and a.def == b.def
end

function Stats.__tostring(s)
  return string.format("Stats(hp=%g, atk=%g, def=%g)", s.hp, s.atk, s.def)
end

function Stats:power()
  return self.atk * 2 + self.def
end

M.Stats = Stats

-- 문제 4. 변경 감시 프록시
function M.tracked(t, onChange)
  return setmetatable({}, {
    __index = t,
    __newindex = function(_, key, value)
      local old = t[key]
      if old == value then
        return
      end
      t[key] = value
      onChange(key, old, value)
    end,
  })
end

-- 문제 5. __call 팩토리 + __lt 정렬
local Enemy = {}
Enemy.__index = Enemy
Enemy.count = 0

function Enemy.new(name, hp)
  Enemy.count = Enemy.count + 1
  return setmetatable({ id = Enemy.count, name = name, hp = hp }, Enemy)
end

function Enemy.__lt(a, b)
  if a.hp ~= b.hp then
    return a.hp < b.hp
  end
  return a.id < b.id
end

function Enemy.__tostring(e)
  return string.format("%s#%d(hp=%g)", e.name, e.id, e.hp)
end

setmetatable(Enemy, {
  __call = function(cls, name, hp)
    return cls.new(name, hp)
  end,
})

M.Enemy = Enemy

return M
