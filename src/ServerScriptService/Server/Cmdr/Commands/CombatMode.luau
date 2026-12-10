return {
	Name = "CombatMode";
	Aliases = { "Fairness", "Sidedness" };
	Description = "Set combat fairness mode: Balanced, DefenderSided, or AttackerSided.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "string";
			Name = "Mode";
			Description = "Balanced, DefenderSided, or AttackerSided.";
			Optional = true;
		},
	};
}
