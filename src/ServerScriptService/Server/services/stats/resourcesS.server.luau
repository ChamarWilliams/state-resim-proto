--!strict
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local StatsService = require(game.ServerScriptService.Server.services.stats.stats) 
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local ResourcesService = {}

local RESOURCE_CONFIG = GameConfig.Resources.Regeneration
local HEALTH_CONFIG = GameConfig.UI.ResourceBars.Health
local HEALTH_REGEN_SUPPRESS_UNTIL_ATTRIBUTE = HEALTH_CONFIG.RegenSuppressUntilAttribute

local dashTimers = {} :: {[Player]: number}

Players.PlayerRemoving:Connect(function(player)
	dashTimers[player] = nil
end)

RunService.Heartbeat:Connect(function(dt)
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		if not char or not char:FindFirstChild("Humanoid") then continue end
		local humanoid = char.Humanoid

		if humanoid.Health <= 0 then continue end

		for _, config in ipairs(RESOURCE_CONFIG) do
			local resName = config.ResourceName
			local maxStatName = config.MaxStatName
			local rateStatName = config.RateStatName
			local isDecay = config.IsDecay
			local baseFraction = config.BaseFraction


			local maxVal = StatsService.GetMax(player, maxStatName)

			local statMultiplier = StatsService.GetMax(player, rateStatName) or 1

			local change = maxVal * (baseFraction * statMultiplier) * dt
			local before = StatsService.GetCurrent(player, resName) or 0
			local after = before

			if isDecay then
				after = StatsService.IncrementCurrent(player, resName, -change) or before
			else
				after = StatsService.IncrementCurrent(player, resName, change) or before
			end

			if resName == "Health" and after > before then
				local now = Workspace:GetServerTimeNow()
				local suppressUntil = char:GetAttribute(HEALTH_REGEN_SUPPRESS_UNTIL_ATTRIBUTE)
				local shouldRefresh = typeof(suppressUntil) ~= "number"
					or suppressUntil - now <= HEALTH_CONFIG.RegenSuppressRefreshLeadSeconds
				if shouldRefresh then
					char:SetAttribute(
						HEALTH_REGEN_SUPPRESS_UNTIL_ATTRIBUTE,
						now + HEALTH_CONFIG.RegenSuppressWindowSeconds
					)
				end
			end
		end

		for _, config in ipairs(RESOURCE_CONFIG) do
			local resName = config.ResourceName
			local current = StatsService.GetCurrent(player, resName)
			local max = StatsService.GetMax(player, config.MaxStatName)

			char:SetAttribute(resName, current)
			char:SetAttribute(resName .. "Max", max)

			if resName == "Health" then
				humanoid.MaxHealth = max
				humanoid.Health = current
			end
		end

		local maxDashes = StatsService.GetMax(player, "DashCount")
		local currentDashes = StatsService.GetCurrent(player, "DashCount")

		if char:GetAttribute("DashCount") ~= currentDashes then
			char:SetAttribute("DashCount", currentDashes)
		end
		local timePerDash = StatsService.GetMax(player, "DashRegenRate") 

		if timePerDash <= 0 then timePerDash = 3 end

		if currentDashes < maxDashes then
			dashTimers[player] = (dashTimers[player] or 0) + dt

			if dashTimers[player] >= timePerDash then
				dashTimers[player] = 0

				local newValue = StatsService.IncrementCurrent(player, "DashCount", 1)

				char:SetAttribute("DashCount", newValue)
			end
		else
			dashTimers[player] = 0           
		end

		char:SetAttribute("MaxDashCount", maxDashes)
	end
end)

return ResourcesService
