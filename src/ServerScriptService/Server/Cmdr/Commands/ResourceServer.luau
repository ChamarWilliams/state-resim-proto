--!strict

--| Modules |--
local ResourceCommands = require(script.Parent.Parent.ResourceCommands)

--| Command |--
return function(context, resourceName: string, operation: string, amount: number?, player: Player?): string
	return ResourceCommands.Apply(context, player, resourceName, operation, amount)
end
