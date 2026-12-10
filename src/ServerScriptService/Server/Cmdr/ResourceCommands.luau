--!strict

--| Services |--
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local StatsService = require(ServerScriptService.Server.services.stats.stats)

--| Constants |--
local RESOURCE_ALIASES = {
	health = "Health",
	force = "Force",
	hunger = "Hunger",
	thirst = "Thirst",
	posture = "Posture",
}

local OPERATION_ALIASES = {
	set = "set",
	["="] = "set",
	to = "set",
	add = "add",
	plus = "add",
	inc = "add",
	increment = "add",
	sub = "subtract",
	subtract = "subtract",
	remove = "subtract",
	take = "subtract",
	multiply = "multiply",
	mult = "multiply",
	mul = "multiply",
	x = "multiply",
}

--| Local Functions |--
local function normalizeResource(resourceName: string): string?
	return RESOURCE_ALIASES[string.lower(resourceName)]
end

local function normalizeOperation(operation: string): string?
	return OPERATION_ALIASES[string.lower(operation)]
end

local function splitOperationAndAmount(operation: string, amount: number?): (string, number?)
	local op, embeddedAmount = string.match(operation, "^([^:]+):(.+)$")
	if op and embeddedAmount then
		return op, tonumber(embeddedAmount)
	end

	return operation, amount
end

local function syncCharacterResource(player: Player, resourceName: string, value: number)
	local character = player.Character
	if not character then
		return
	end

	local maxValue = StatsService.GetMax(player, resourceName) or 0
	character:SetAttribute(resourceName, value)
	character:SetAttribute(resourceName .. "Target", value)
	character:SetAttribute(resourceName .. "Max", maxValue)

	if resourceName == "Health" then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.MaxHealth = maxValue
			humanoid.Health = value
		end
	end
end

--| Module Functions |--
local ResourceCommands = {}

function ResourceCommands.Apply(context: any, target: Player?, resourceName: string, operation: string, amount: number?): string
	local player = target or context.Executor
	if not player then
		return "Error: No target player."
	end

	local resolvedResource = normalizeResource(resourceName)
	if not resolvedResource then
		return ("Error: Unknown resource '%s'."):format(tostring(resourceName))
	end

	local rawOperation, resolvedAmount = splitOperationAndAmount(operation, amount)
	local resolvedOperation = normalizeOperation(rawOperation)
	if not resolvedOperation then
		return ("Error: Unknown operation '%s'. Use set, add, subtract, or multiply."):format(tostring(rawOperation))
	end
	if typeof(resolvedAmount) ~= "number" then
		return "Error: Missing amount. Example: resource posture set 20 or resource posture set:20"
	end

	local maxValue = StatsService.GetMax(player, resolvedResource) or 0
	if maxValue <= 0 then
		return ("Error: %s has max 0 for %s. Rejoin or reload the character so stat defaults migrate."):format(
			resolvedResource,
			player.Name
		)
	end

	local before = StatsService.GetCurrent(player, resolvedResource)
	local after = before

	if resolvedOperation == "set" then
		StatsService.SetCurrent(player, resolvedResource, resolvedAmount)
		after = StatsService.GetCurrent(player, resolvedResource)
	elseif resolvedOperation == "add" then
		after = StatsService.IncrementCurrent(player, resolvedResource, resolvedAmount)
	elseif resolvedOperation == "subtract" then
		after = StatsService.IncrementCurrent(player, resolvedResource, -resolvedAmount)
	elseif resolvedOperation == "multiply" then
		StatsService.SetCurrent(player, resolvedResource, before * resolvedAmount)
		after = StatsService.GetCurrent(player, resolvedResource)
	end

	syncCharacterResource(player, resolvedResource, after)

	return ("%s %s changed for %s: %.2f -> %.2f"):format(
		resolvedResource,
		resolvedOperation,
		player.Name,
		before,
		after
	)
end

return ResourceCommands
