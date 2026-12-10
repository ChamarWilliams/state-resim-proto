return {
	Name = "Thirst";
	Aliases = {"water"};
	Description = "Set, add, or multiply thirst. Examples: thirst set 100, thirst add:-5.";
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
