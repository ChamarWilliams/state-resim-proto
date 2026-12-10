local GrantService = require(script.Parent.Parent.GrantService)

return function(context, player: Player, weaponId: string, slot: string): string
	return GrantService.GrantWeapon(context, player, weaponId, slot)
end
