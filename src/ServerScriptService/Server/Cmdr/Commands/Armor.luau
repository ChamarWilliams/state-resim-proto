return {
	Name = "Armor";
	Aliases = {"givearmor"};
	Description = "Grant and equip armor on a player.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "player";
			Name = "Player";
			Description = "Player receiving the armor.";
		},
		{
			Type = "armorId";
			Name = "Armor";
			Description = "Armor to grant.";
		},
	};
}
