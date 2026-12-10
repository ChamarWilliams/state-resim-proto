--!strict

--| Modules |--
local CurrencyCommands = require(script.Parent.Parent.CurrencyCommands)

--| Command |--
return function(context, currencyName: string, operation: string, amount: number?, player: Player?): string
	return CurrencyCommands.Apply(context, player, currencyName, operation, amount)
end
