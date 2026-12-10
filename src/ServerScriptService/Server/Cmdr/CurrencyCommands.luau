--!strict

--| Services |--
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local CurrencyService = require(ServerScriptService.Server.services.economy.currency)

--| Constants |--
local CURRENCY_ALIASES = {
	credit = "Credits",
	credits = "Credits",
	cred = "Credits",
	creds = "Credits",
	money = "Credits",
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
local function normalizeCurrency(currencyName: string): string?
	return CURRENCY_ALIASES[string.lower(currencyName)]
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

--| Module Functions |--
local CurrencyCommands = {}

function CurrencyCommands.Apply(context: any, target: Player?, currencyName: string, operation: string, amount: number?): string
	local player = target or context.Executor
	if not player then
		return "Error: No target player."
	end

	local resolvedCurrency = normalizeCurrency(currencyName)
	if not resolvedCurrency then
		return ("Error: Unknown currency '%s'."):format(tostring(currencyName))
	end

	local rawOperation, resolvedAmount = splitOperationAndAmount(operation, amount)
	local resolvedOperation = normalizeOperation(rawOperation)
	if not resolvedOperation then
		return ("Error: Unknown operation '%s'. Use set, add, subtract, or multiply."):format(tostring(rawOperation))
	end
	if typeof(resolvedAmount) ~= "number" then
		return "Error: Missing amount. Example: currency credits set 500 or currency credits add:25"
	end

	local before = CurrencyService:GetCredits(player)
	local after = before

	if resolvedCurrency == "Credits" then
		if resolvedOperation == "set" then
			CurrencyService:SetCredits(player, math.max(0, math.floor(resolvedAmount)), "CmdrSet")
			after = CurrencyService:GetCredits(player)
		elseif resolvedOperation == "add" then
			CurrencyService:AddCredits(player, math.max(0, math.floor(resolvedAmount)), "CmdrAdd")
			after = CurrencyService:GetCredits(player)
		elseif resolvedOperation == "subtract" then
			CurrencyService:RemoveCredits(player, math.max(0, math.floor(resolvedAmount)), "CmdrSubtract")
			after = CurrencyService:GetCredits(player)
		elseif resolvedOperation == "multiply" then
			CurrencyService:SetCredits(player, math.max(0, math.floor(before * resolvedAmount)), "CmdrMultiply")
			after = CurrencyService:GetCredits(player)
		end
	end

	return ("%s %s changed for %s: %s -> %s"):format(
		resolvedCurrency,
		resolvedOperation,
		player.Name,
		tostring(before),
		tostring(after)
	)
end

return CurrencyCommands
