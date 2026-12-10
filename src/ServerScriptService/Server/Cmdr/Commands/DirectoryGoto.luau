return {
	Name = "server-goto";
	Aliases = {"gotoserver", "joinserver"};
	Description = "Force yourself into a listed server by name or JobId.";
	Group = "DefaultAdmin";
	Args = {
		{
			Type = "string";
			Name = "Server";
			Description = "Server name or JobId.";
		},
	};
}
