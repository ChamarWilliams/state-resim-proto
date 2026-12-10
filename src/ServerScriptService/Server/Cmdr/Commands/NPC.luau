return {
	Name = "NPC";
	Aliases = {"Spawnnpc"};
	Description = "Spawn NPCs with a behavior profile and data preset.";
	Group = "DefaultDebug";
	Args = {
		{
			Type = "npcProfile";
			Name = "Profile";
			Description = "NPC behavior profile. Defaults to Adaptive.";
			Optional = true;
		},
		{
			Type = "npcDataPreset";
			Name = "DataPreset";
			Description = "Data preset to use. Order and Shadow randomize faction looks.";
			Optional = true;
		},
		{
			Type = "number";
			Name = "Amount";
			Description = "Number of NPCs to spawn.";
			Optional = true;
		}
	}
}
