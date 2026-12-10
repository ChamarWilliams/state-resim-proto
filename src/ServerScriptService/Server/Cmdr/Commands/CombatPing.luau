return {
	Name = "CombatPing";
	Aliases = { "CombatRTT", "ParryPing" };
	Description = "Override combat RTT in milliseconds for parry tuning. Use 0 to clear.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "number";
			Name = "PingMs";
			Description = "RTT in milliseconds. 0 clears the override.";
		},
	};
}
