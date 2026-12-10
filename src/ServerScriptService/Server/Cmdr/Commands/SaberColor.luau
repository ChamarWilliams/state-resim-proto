return {
	Name = "sabercolor";
	Aliases = {"sabercolour", "scolor"};
	Description = "Set a player's saber color.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "player";
			Name = "Player";
			Description = "Player to set the saber color for.";
		},
		{
			Type = "saberColor";
			Name = "Color";
			Description = "Color to set the saber to.";
		}
	}
}