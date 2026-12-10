return {
	Name = "ParryCurve";
	Aliases = { "ParrySettle", "SetParryCurve" };
	Description = "Set a parry visual/contact shift curve point. Values are milliseconds. Example: ParryCurve 200 150";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "number";
			Name = "PingMs";
			Description = "Ping/RTT breakpoint in milliseconds.";
		},
		{
			Type = "number";
			Name = "ShiftMs";
			Description = "Parry contact shift at this ping in milliseconds.";
		},
	};
}
