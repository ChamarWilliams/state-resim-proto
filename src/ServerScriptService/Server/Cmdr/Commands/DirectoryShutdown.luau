return {
	Name = "server-shutdown";
	Aliases = {"shutdownserver"};
	Description = "Shut down the current server or another listed server.";
	Group = "DefaultAdmin";
	Args = {
		{
			Type = "string";
			Name = "Server";
			Description = "Server name, JobId, or 'current'.";
			Optional = true;
		},
		{
			Type = "string";
			Name = "Reason";
			Description = "Shutdown reason shown to players.";
			Optional = true;
		},
	};
}
