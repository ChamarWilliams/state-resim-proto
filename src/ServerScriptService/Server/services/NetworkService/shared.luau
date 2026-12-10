--!strict

local Signal = require(game.ReplicatedStorage.Shared.Signal)

local NetworkService = {}

-- Signals (fired when events happen)
NetworkService.PlayerMoveSignal = Signal.new()
NetworkService.PlayerAttackSignal = Signal.new()
NetworkService.ServerStateUpdated = Signal.new()

-- Constants
NetworkService.TICK_RATE = 1 / 30 -- 60 Hz server
NetworkService.MAX_PREDICTION_FRAMES = 3 -- ~100ms latency

-- Types
NetworkService.InputTypes = {
    MOVE = "MOVE",
    ATTACK = "ATTACK",
    JUMP = "JUMP"
}

-- Metatables for inheritance
setmetatable(NetworkService, NetworkService)
NetworkService.__index = NetworkService

return NetworkService
