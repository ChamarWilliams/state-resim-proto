return {
	Name = "Weapon";
	Aliases = {"giveweapon", "wep", "sword"};
	Description = "Grant a weapon to a player's Primary or Secondary slot.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "player";
			Name = "Player";
			Description = "Player receiving the weapon.";
		},
		{
			Type = "weaponId";
			Name = "Weapon";
			Description = "Weapon to grant.";
		},
		{
			Type = "slot";
			Name = "Slot";
			Description = "Primary or Secondary.";
			Default = "Primary";
		},
	};
}
