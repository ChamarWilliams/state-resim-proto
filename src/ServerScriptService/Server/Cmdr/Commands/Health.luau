return {
	Name = "Health";
	Aliases = {"hp"};
	Description = "Set, add, or multiply health. Examples: health set 50, health add:-10.";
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
