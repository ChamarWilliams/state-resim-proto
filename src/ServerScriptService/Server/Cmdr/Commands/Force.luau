return {
	Name = "Force";
	Aliases = {"fp"};
	Description = "Set, add, or multiply force. Examples: force set 100, force add:-20.";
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
