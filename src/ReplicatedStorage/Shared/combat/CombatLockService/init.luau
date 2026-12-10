--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local CombatLockConfig = require(script.CombatLockConfig)

local CombatLockService = {}

function CombatLockService:GetHighestActiveLock()
	local bestState = nil
	local bestData = nil

	for stateName, data in pairs(CombatLockConfig.States) do
		if StateManager:GetClientState(stateName) then
			if not bestData or data.Priority > bestData.Priority then
				bestState = stateName
				bestData = data
			end
		end
	end

	return bestState, bestData
end

function CombatLockService:BlocksNewActions(): boolean
	local _, data = self:GetHighestActiveLock()
	return data ~= nil and data.BlocksNewActions == true
end

function CombatLockService:ShouldForceCancel(): boolean
	local _, data = self:GetHighestActiveLock()
	return data ~= nil and data.ForceCancel == true
end

function CombatLockService:BlocksMovement(): boolean
	local _, data = self:GetHighestActiveLock()
	return data ~= nil and data.BlocksMovement == true
end

function CombatLockService:GetPriority(): number
	local _, data = self:GetHighestActiveLock()
	return data and data.Priority or 0
end

return CombatLockService