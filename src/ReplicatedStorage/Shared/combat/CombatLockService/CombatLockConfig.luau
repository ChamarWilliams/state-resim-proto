--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local CombatLockConfig = {}

CombatLockConfig.States = GameConfig.Combat.LockStates

return CombatLockConfig
