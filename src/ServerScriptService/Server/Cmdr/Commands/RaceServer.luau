local GrantService = require(script.Parent.Parent.GrantService)

return function(context, player: Player, raceName: string, variant: number?): string
	return GrantService.GrantRace(context, player, raceName, variant)
end
