--!strict
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local StatsService = require(game.ServerScriptService.Server.services.stats.stats) 
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local ResourcesService = {}

local RESOURCE_CONFIG = GameConfig.Resources.Regeneration
local DISPLAY_TWEEN_SECONDS = GameConfig.Resources.DisplayTweenSeconds
local HEALTH_REGEN_NEEDS = GameConfig.Resources.HealthRegenNeeds
local HEALTH_CONFIG = GameConfig.UI.ResourceBars.Health
local HEALTH_REGEN_SUPPRESS_UNTIL_ATTRIBUTE = HEALTH_CONFIG.RegenSuppressUntilAttribute

local dashTimers = {} :: {[Player]: number}
local displayedResources = {} :: {[Player]: {[string]: number}}
local displayedCharacters = {} :: {[Player]: Model}

local function MoveTowards(current: number, target: number, maxDelta: number): number
	local delta = target - current
	if math.abs(delta) <= maxDelta then
		return target
	end
	return current + math.sign(delta) * maxDelta
end

local function GetDisplayedResource(player: Player, resourceName: string, target: number, maxValue: number, dt: number): number
	local tweenSeconds = DISPLAY_TWEEN_SECONDS[resourceName]
	if not tweenSeconds then
		return target
	end

	displayedResources[player] = displayedResources[player] or {}
	local bucket = displayedResources[player]
	local displayed = bucket[resourceName]
	if typeof(displayed) ~= "number" then
		displayed = target
	end

	local maxDelta = math.max(maxValue, 1) * (dt / math.max(tweenSeconds, 1 / 60))
	displayed = MoveTowards(displayed, target, maxDelta)
	bucket[resourceName] = displayed

	return displayed
end

local function GetHealthRegenFuelCapacity(player: Player): number
	if typeof(HEALTH_REGEN_NEEDS) ~= "table" or typeof(HEALTH_REGEN_NEEDS.Resources) ~= "table" then
		return math.huge
	end

	local healthPerPoint = tonumber(HEALTH_REGEN_NEEDS.HealthPerPoint) or 4
	local capacity = math.huge

	for _, resourceName in ipairs(HEALTH_REGEN_NEEDS.Resources) do
		capacity = math.min(capacity, (StatsService.GetCurrent(player, resourceName) or 0) * healthPerPoint)
	end

	return capacity
end

local function SpendHealthRegenFuel(player: Player, healthGained: number)
	if healthGained <= 0 then
		return
	end
	if typeof(HEALTH_REGEN_NEEDS) ~= "table" or typeof(HEALTH_REGEN_NEEDS.Resources) ~= "table" then
		return
	end

	local healthPerPoint = math.max(tonumber(HEALTH_REGEN_NEEDS.HealthPerPoint) or 4, 1)
	local resourceCost = healthGained / healthPerPoint

	for _, resourceName in ipairs(HEALTH_REGEN_NEEDS.Resources) do
		StatsService.IncrementCurrent(player, resourceName, -resourceCost)
	end
end

Players.PlayerRemoving:Connect(function(player)
	dashTimers[player] = nil
	displayedResources[player] = nil
	displayedCharacters[player] = nil
end)

RunService.Heartbeat:Connect(function(dt)
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		if not char or not char:FindFirstChild("Humanoid") then continue end
		if char:GetAttribute("DataLoaded") ~= true then continue end
		local humanoid = char.Humanoid
		if displayedCharacters[player] ~= char then
			displayedCharacters[player] = char
			displayedResources[player] = nil
		end

		if humanoid.Health <= 0 then continue end

		for _, config in ipairs(RESOURCE_CONFIG) do
			local resName = config.ResourceName
			local maxStatName = config.MaxStatName
			local rateStatName = config.RateStatName
			local isDecay = config.IsDecay
			local baseFraction = config.BaseFraction


			local maxVal = StatsService.GetMax(player, maxStatName) or 0

			local statMultiplier = StatsService.GetMax(player, rateStatName) or 1

			local change = maxVal * (baseFraction * statMultiplier) * dt
			local before = StatsService.GetCurrent(player, resName) or 0
			local after = before

			local posturePausedUntil = char:GetAttribute("PostureRegenPausedUntil")
			if resName == "Health" then
				local fuelCapacity = GetHealthRegenFuelCapacity(player)
				if fuelCapacity <= 0 then
					continue
				end
				change = math.min(change, fuelCapacity)
				after = StatsService.IncrementCurrent(player, resName, change) or before
			elseif resName == "Posture"
				and (char:GetAttribute("NoPostureRegen")
					or (typeof(posturePausedUntil) == "number" and os.clock() < posturePausedUntil)) then
				continue
			elseif isDecay then
				after = StatsService.IncrementCurrent(player, resName, -change) or before
			else
				after = StatsService.IncrementCurrent(player, resName, change) or before
			end

			if resName == "Health" and after > before then
				SpendHealthRegenFuel(player, after - before)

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
			local current = StatsService.GetCurrent(player, resName) or 0
			local max = StatsService.GetMax(player, config.MaxStatName) or 0
			local displayed = GetDisplayedResource(player, resName, current, max, dt)

			char:SetAttribute(resName, displayed)
			char:SetAttribute(resName .. "Target", current)
			char:SetAttribute(resName .. "Max", max)

			if resName == "Health" then
				humanoid.MaxHealth = max
				humanoid.Health = current
			end
		end

		local maxDashes = StatsService.GetMax(player, "DashCount") or 0
		local currentDashes = StatsService.GetCurrent(player, "DashCount") or 0

		if char:GetAttribute("DashCount") ~= currentDashes then
			char:SetAttribute("DashCount", currentDashes)
		end
		local timePerDash = StatsService.GetMax(player, "DashRegenRate") or 3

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
