local GrantService = require(script.Parent.Parent.GrantService)

return function(context, player: Player, armorId: string): string
	return GrantService.GrantArmor(context, player, armorId)
end
