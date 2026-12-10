return {
	Name = "server-create";
	Aliases = {"createserver"};
	Description = "Create a reserved game server and send players to it.";
	Group = "DefaultAdmin";
	Args = {
		{
			Type = "players";
			Name = "Players";
			Description = "Players sent to the new server. Defaults to yourself.";
			Optional = true;
		},
	};
}
