-- kill_list_model.lua  [과제 2]
-- 처치한 적 목록. QuestModel 처럼 이벤트 버스만 구독하고 GameModel 은 모른다.

local KillListModel = {}
KillListModel.__index = KillListModel

function KillListModel.new(bus)
  local self = setmetatable({ kills = {} }, KillListModel)
  bus:on("enemy_killed", function(data)
    self:add(data.name)
  end)
  return self
end

function KillListModel:add(name)
  self.kills[#self.kills + 1] = name
end

function KillListModel:count()
  return #self.kills
end

return KillListModel
