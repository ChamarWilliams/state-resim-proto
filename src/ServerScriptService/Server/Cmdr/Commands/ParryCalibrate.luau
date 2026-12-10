return {
	Name = "ParryCalibrate";
	Aliases = { "CalibrateParry", "AutoTuneParry" };
	Description = "Spawn a test dummy and ramp CombatPing upward in 20ms steps, having your own client genuinely react to each swing and parry through the real input path, adjusting ParryCurve until it converges or gives up.";
	Group = "DefaultDebug";
	Args = {};
}
