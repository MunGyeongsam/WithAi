-- server.lua
-- Pong 네트워크 서버 (lua-enet 사용)
-- 실행: love . --server

local enet = require "enet"
local class = require "class"
local shared = require "shared"

local S = shared

-- ── 엔티티 클래스 ──────────────────────────────────────────────────────────
local Paddle = class()

function Paddle:init(x)
  self.x = x
  self.y = (S.HEIGHT - S.PADDLE_H) * 0.5
  self.w = S.PADDLE_W
  self.h = S.PADDLE_H
  self.vy = 0
end

function Paddle:update(dt, dir)
  self.y = self.y + dir * S.PADDLE_SPEED * dt
  if self.y < 0 then
    self.y = 0
  elseif self.y > S.HEIGHT - self.h then
    self.y = S.HEIGHT - self.h
  end
end

local Ball = class()

function Ball:init()
  self:reset(1)
end

function Ball:reset(dir)
  self.x = (S.WIDTH - S.BALL_SIZE) * 0.5
  self.y = (S.HEIGHT - S.BALL_SIZE) * 0.5
  self.w = S.BALL_SIZE
  self.h = S.BALL_SIZE
  self.vx = S.BALL_SPEED * dir
  self.vy = S.BALL_SPEED * 0.35
end

function Ball:update(dt)
  self.x = self.x + self.vx * dt
  self.y = self.y + self.vy * dt
end

-- ── 충돌 검사 ──────────────────────────────────────────────────────────────
local function overlaps(a, b)
  return a.x < b.x + b.w
    and b.x < a.x + a.w
    and a.y < b.y + b.h
    and b.y < a.y + a.h
end

-- ── 서버 상태 ──────────────────────────────────────────────────────────────
local server = {
  host = nil,
  left_peer = nil,   -- 왼쪽 플레이어
  right_peer = nil,  -- 오른쪽 플레이어
  left_dir = 0,      -- 왼쪽 입력 방향
  right_dir = 0,     -- 오른쪽 입력 방향
  ball = nil,
  left = nil,
  right = nil,
  scoreL = 0,
  scoreR = 0,
  acc = 0,
  send_acc = 0,
}

-- ── 게임 로직 (step) ──────────────────────────────────────────────────────
local function gameStep(dt)
  server.left:update(dt, server.left_dir)
  server.right:update(dt, server.right_dir)

  local ball = server.ball
  ball:update(dt)

  -- 상/하 벽 반사
  if ball.y < 0 then
    ball.y = 0
    ball.vy = -ball.vy
  elseif ball.y > S.HEIGHT - ball.h then
    ball.y = S.HEIGHT - ball.h
    ball.vy = -ball.vy
  end

  -- 패들 반사
  if ball.vx < 0 and overlaps(ball, server.left) then
    ball.x = server.left.x + server.left.w
    ball.vx = -ball.vx * 1.05
  elseif ball.vx > 0 and overlaps(ball, server.right) then
    ball.x = server.right.x - ball.w
    ball.vx = -ball.vx * 1.05
  end

  -- 득점
  if ball.x + ball.w < 0 then
    server.scoreR = server.scoreR + 1
    ball:reset(1)
  elseif ball.x > S.WIDTH then
    server.scoreL = server.scoreL + 1
    ball:reset(-1)
  end
end

-- ── 상태 전송 ──────────────────────────────────────────────────────────────
local function broadcastState()
  if not server.left_peer or not server.right_peer then
    return
  end
  
  local state = S.encodeState(
    server.ball, server.left, server.right,
    server.scoreL, server.scoreR
  )
  
  server.host:broadcast(state, 0, "reliable")
end

-- ── LÖVE 콜백 ──────────────────────────────────────────────────────────────
function love.load(args)
  -- 서버 모드 확인
  local isServer = false
  for i, arg in ipairs(args) do
    if arg == "--server" then
      isServer = true
      break
    end
  end
  
  if not isServer then
    error("서버 모드로 실행하려면: love . --server")
  end
  
  -- 네트워크 호스트 생성
  server.host = enet.host_create("*:5959", 2)
  if not server.host then
    error("서버 시작 실패")
  end
  
  print("Pong 서버 시작 (포트 5959)")
  
  -- 게임 객체 초기화
  server.ball = Ball()
  server.left = Paddle(24)
  server.right = Paddle(S.WIDTH - 24 - S.PADDLE_W)
  
  love.graphics.setBackgroundColor(0, 0, 0)
end

function love.update(dt)
  -- 클라이언트 이벤트 처리
  local event = server.host:service(0)
  while event do
    if event.type == "connect" then
      print("클라이언트 연결:", event.peer)
      
      if not server.left_peer then
        server.left_peer = event.peer
        event.peer:send("LEFT", "reliable")
        print("  → 왼쪽 플레이어 배정")
      elseif not server.right_peer then
        server.right_peer = event.peer
        event.peer:send("RIGHT", "reliable")
        print("  → 오른쪽 플레이어 배정")
      else
        event.peer:send("FULL", "reliable")
        event.peer:disconnect_now()
        print("  → 게임 풀 (연결 거부)")
      end
    
    elseif event.type == "receive" then
      -- 입력 처리
      if event.peer == server.left_peer then
        server.left_dir = S.decodeInput(event.data)
      elseif event.peer == server.right_peer then
        server.right_dir = S.decodeInput(event.data)
      end
    
    elseif event.type == "disconnect" then
      print("클라이언트 연결 해제:", event.peer)
      if event.peer == server.left_peer then
        server.left_peer = nil
      elseif event.peer == server.right_peer then
        server.right_peer = nil
      end
    end
    
    event = server.host:service(0)
  end
  
  -- 게임 로직 (고정 타임스텝)
  if server.left_peer and server.right_peer then
    server.acc = server.acc + dt
    while server.acc >= S.FIXED_DT do
      gameStep(S.FIXED_DT)
      server.acc = server.acc - S.FIXED_DT
    end
    
    -- 상태 전송 (30Hz)
    server.send_acc = server.send_acc + dt
    if server.send_acc >= S.SEND_INTERVAL then
      broadcastState()
      server.send_acc = server.send_acc - S.SEND_INTERVAL
    end
  end
end

function love.draw()
  local lg = love.graphics
  
  -- 게임 상태
  local b = server.ball
  lg.setColor(1, 1, 1)
  lg.rectangle("fill", server.left.x, server.left.y, server.left.w, server.left.h)
  lg.rectangle("fill", server.right.x, server.right.y, server.right.w, server.right.h)
  lg.rectangle("fill", b.x, b.y, b.w, b.h)
  
  -- 점수
  lg.printf(tostring(server.scoreL), 0, 20, S.WIDTH * 0.5 - 20, "right")
  lg.printf(tostring(server.scoreR), S.WIDTH * 0.5 + 20, 20, S.WIDTH * 0.5 - 20, "left")
  
  -- 상태
  local status = "대기 중..."
  if server.left_peer and server.right_peer then
    status = "게임 중"
  elseif server.left_peer then
    status = "왼쪽 플레이어만 연결 (오른쪽 대기)"
  elseif server.right_peer then
    status = "오른쪽 플레이어만 연결 (왼쪽 대기)"
  end
  
  lg.setColor(0.7, 0.7, 0.7)
  lg.printf(status, 20, S.HEIGHT - 40, S.WIDTH - 40)
end

function love.keypressed(key)
  if key == "escape" then
    if server.host then
      server.host:destroy()
    end
    love.event.quit()
  end
end
