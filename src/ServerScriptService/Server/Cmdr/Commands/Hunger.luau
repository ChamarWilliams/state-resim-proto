return {
	Name = "Hunger";
	Aliases = {"food"};
	Description = "Set, add, or multiply hunger. Examples: hunger set 100, hunger add:-5.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "string";
			Name = "Operation";
			Description = "set, add, multiply, or operation:amount.";
		},
		{
			Type = "number";
			Name = "Amount";
			Description = "Amount to set/add/multiply by.";
			Optional = true;
		},
		{
			Type = "player";
			Name = "Player";
			Description = "Optional target. Defaults to yourself.";
			Optional = true;
		},
	};
}
