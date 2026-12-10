return {
	Name = "ReplicatedPing";
	Aliases = { "SetReplicatedPing", "TestPing", "PingOverride" };
	Description = "Set the explicit replicated combat ping/RTT value in milliseconds. Use 0 to clear.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "number";
			Name = "PingMs";
			Description = "Explicit RTT in milliseconds. 0 clears the override.";
		},
	};
}
