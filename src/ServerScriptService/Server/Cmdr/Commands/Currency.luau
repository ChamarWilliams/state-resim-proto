return {
	Name = "Currency";
	Aliases = {"cur", "money", "credits"};
	Description = "Set, add, subtract, or multiply a player's persistent currency. Examples: currency credits set 500, currency credits add:25.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "currencyName";
			Name = "Currency";
			Description = "Credits.";
		},
		{
			Type = "string";
			Name = "Operation";
			Description = "set, add, subtract, multiply, or operation:amount.";
		},
		{
			Type = "number";
			Name = "Amount";
			Description = "Amount to set/add/subtract/multiply by.";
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
