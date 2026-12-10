--!strict

local Signal = require(game.ReplicatedStorage.Shared.Signal)

local NetworkService = {}

NetworkService.PlayerMoveSignal = Signal.new()
NetworkService.PlayerAttackSignal = Signal.new()
NetworkService.ServerStateUpdated = Signal.new()

NetworkService.TICK_RATE = 1 / 60
NetworkService.MAX_PREDICTION_FRAMES = 6

NetworkService.InputTypes = {
    MOVE = "MOVE",
    ATTACK = "ATTACK",
    JUMP = "JUMP"
}

setmetatable(NetworkService, NetworkService)
NetworkService.__index = NetworkService

return NetworkService
