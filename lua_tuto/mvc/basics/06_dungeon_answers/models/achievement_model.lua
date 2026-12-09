-- achievement_model.lua  [과제 3]
-- 업적. 이벤트의 data[field] 값을 누적해 goal 에 도달하면 "achievement_unlocked" 를 한 번 발행한다.
-- 플레이어 골드를 직접 읽지 않고 enemy_killed 의 gold 를 모으므로 GameModel·PlayerModel 을 모른다.
-- (그래서 상점에서 골드를 써도 "모은 골드" 업적은 취소되지 않는다)

local AchievementModel = {}
AchievementModel.__index = AchievementModel

-- defs: { { id, text, event, field, goal }, ... }
function AchievementModel.new(bus, defs)
  local self = setmetatable({ bus = bus, achievements = {} }, AchievementModel)
  for _, def in ipairs(defs or {}) do
    local achievement = { id = def.id, text = def.text, field = def.field, goal = def.goal, total = 0, done = false }
    self.achievements[#self.achievements + 1] = achievement
    bus:on(def.event, function(data)
      self:accumulate(achievement, data[def.field] or 0)
    end)
  end
  return self
end

function AchievementModel:accumulate(achievement, amount)
  if achievement.done then
    return
  end
  achievement.total = achievement.total + amount
  if achievement.total >= achievement.goal then
    achievement.done = true
    self.bus:emit("achievement_unlocked", { text = achievement.text })
  end
end

return AchievementModel
