-- shared.lua
-- 서버/클라이언트 공용 상수 및 유틸

local shared = {}

shared.WIDTH = 800
shared.HEIGHT = 600
shared.PADDLE_W = 16
shared.PADDLE_H = 100
shared.PADDLE_SPEED = 360
shared.BALL_SIZE = 16
shared.BALL_SPEED = 300
shared.FIXED_DT = 1 / 60
shared.SEND_INTERVAL = 1 / 30  -- 30Hz 동기화

function shared.encodeState(ball, left, right, scoreL, scoreR)
  return string.format(
    "STATE:%.1f:%.1f:%.1f:%.1f:%.1f:%.1f:%d:%d",
    ball.x, ball.y, ball.vx, ball.vy,
    left.y, right.y,
    scoreL, scoreR
  )
end

function shared.decodeState(data)
  local parts = {}
  for part in data:gmatch("[^:]+") do
    table.insert(parts, part)
  end
  
  if parts[1] == "STATE" then
    return {
      ball = { x = tonumber(parts[2]), y = tonumber(parts[3]), 
               vx = tonumber(parts[4]), vy = tonumber(parts[5]) },
      left = { y = tonumber(parts[6]) },
      right = { y = tonumber(parts[7]) },
      scoreL = tonumber(parts[8]),
      scoreR = tonumber(parts[9]),
    }
  end
  return nil
end

function shared.encodeInput(direction)
  return string.format("INPUT:%d", direction)
end

function shared.decodeInput(data)
  local dir = data:match("INPUT:(-?%d)")
  return dir and tonumber(dir) or 0
end

return shared
