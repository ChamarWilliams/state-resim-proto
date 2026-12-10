return {
	Name = "UnifiedRollback";
	Aliases = {"rollback", "rbstate", "rewindstate", "setstate"};
	Description = "Restore or rewind a player using ServerNetworkService unified state history.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "player";
			Name = "Player";
			Description = "Player to restore or rewind.";
		},
		{
			Type = "string";
			Name = "Mode";
			Description = "restoreticks, restoreseconds, restoretick, restoretime, rewindticks, rewindseconds, rewindtick, or rewindtime.";
		},
		{
			Type = "number";
			Name = "Value";
			Description = "Ticks/seconds ago, or an exact server tick/server time depending on Mode.";
		},
		{
			Type = "number";
			Name = "StepDelay";
			Description = "Optional delay between rewind steps. Defaults to the server tick delta.";
			Optional = true;
		},
		{
			Type = "boolean";
			Name = "RestoreGameplayStates";
			Description = "Whether to restore gameplay states. Defaults to true.";
			Optional = true;
		},
	}
}
