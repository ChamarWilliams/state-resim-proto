return {
	Name = "Resource";
	Aliases = {"res", "resources"};
	Description = "Set, add, or multiply a player's resource. Examples: resource posture set 20, resource health add:-10.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "resourceName";
			Name = "Resource";
			Description = "Health, Force, Hunger, or Posture.";
		},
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
