--!strict

--| Modules |--
local ResourceCommands = require(script.Parent.Parent.ResourceCommands)

--| Command |--
return function(context, operation: string, amount: number?, player: Player?): string
	return ResourceCommands.Apply(context, player, "Posture", operation, amount)
end
