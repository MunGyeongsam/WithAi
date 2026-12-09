-- kill_list_view.lua  [과제 2]
-- 처치한 적 목록 패널. 읽는 모델: kills

local KillListView = { title = "처치 목록" }
KillListView.__index = KillListView

function KillListView.new()
  return setmetatable({}, KillListView)
end

function KillListView:lines(game)
  local kills = game.kills
  if kills:count() == 0 then
    return { "(아직 없음)" }
  end
  return { string.format("%s  (%d마리)", table.concat(kills.kills, ", "), kills:count()) }
end

return KillListView
