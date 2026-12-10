--| Modules |--
local GrantService = require(script.Parent.Parent.GrantService)

--| Command |--
return function(context, player: Player, grantItem: string, option: any?): string
	return GrantService.Grant(context, player, grantItem, option)
end
