--!strict

local NPCTemplate = require(script.Parent.NPCTemplate)
local NPCDataUtil = require(script.Parent.NPCDataUtil)

local function makePreset(overrides)
	return NPCDataUtil.DeepMerge(NPCTemplate, overrides)
end

local NPCDataPresets = {

	PassiveDummy = makePreset({
		Info = {
			Name = "Passive Dummy",
		},
	}),

	StaticDummy = makePreset({
		Info = {
			Name = "Static Dummy",
		},
	}),

	Order = {
		PresetChoices = { "OrderKnight", "OrderSentinel", "OrderMaster" },
	},

	Shadow = {
		PresetChoices = { "ShadowAcolyte", "ShadowKnight", "ShadowLord" },
	},

	OrderKnight = {
		Overrides = makePreset({
			Info = {
				Faction = "Order",
			},

			Cosmetics = {
				SaberForm = "Vanguard",
				SaberColor = {
					Color = "Blue",
				},
			},

			Weapons = {
				ActiveStance = "Single",
				Primary = {
					ID = "LIGHTSABER",
				},
			},
		}),

		Randomize = {
			RaceNames = { "Human", "Verdant", "Sylvan", "Tideborn", "Hornkin", "Sightless" },
			ArmorNameIncludes = { "Order", "Robe", "Initiate" },
			SaberColors = { "Blue", "Green" },
		},
	},

	OrderSentinel = {
		Overrides = makePreset({
			Info = {
				Faction = "Order",
			},

			Cosmetics = {
				SaberForm = "Vanguard",
				SaberColor = {
					Color = "Green",
				},
			},

			Weapons = {
				ActiveStance = "Single",
				Primary = {
					ID = "LIGHTSABER",
				},
			},
		}),

		Randomize = {
			RaceNames = { "Human", "Verdant", "Sylvan", "Tideborn", "Hornkin" },
			ArmorNameIncludes = { "Order", "Sentinel", "Robe" },
			SaberColors = { "Green", "Yellow", "Blue" },
		},
	},

	OrderMaster = {
		Overrides = makePreset({
			Info = {
				Faction = "Order",
			},

			Cosmetics = {
				SaberForm = "Vanguard",
				SaberColor = {
					Color = "Blue",
				},
			},

			Weapons = {
				ActiveStance = "Single",
				Primary = {
					ID = "LIGHTSABER",
				},
			},
		}),

		Randomize = {
			RaceNames = { "Human", "Verdant", "Sylvan", "Tideborn", "Elderkin", "Sightless" },
			ArmorNameIncludes = { "Order", "Master", "Grand master", "Robe" },
			SaberColors = { "Blue", "Green", "Yellow" },
		},
	},

	ShadowAcolyte = {
		Overrides = makePreset({
			Info = {
				Faction = "Shadowborn",
			},

			Cosmetics = {
				SaberForm = "Vanguard",
				SaberColor = {
					Color = "Crimson",
				},
			},

			Weapons = {
				ActiveStance = "Single",
				Primary = {
					ID = "LIGHTSABER",
				},
			},
		}),

		Randomize = {
			RaceNames = { "Shadowborn", "Human", "Hornkin", "Frostkin", "Avian" },
			ArmorNameIncludes = { "Shadowborn", "Acolyte", "Robe" },
			SaberColors = { "Crimson", "Ember" },
		},
	},

	ShadowKnight = {
		Overrides = makePreset({
			Info = {
				Faction = "Shadowborn",
			},

			Cosmetics = {
				SaberForm = "Vanguard",
				SaberColor = {
					Color = "Crimson",
				},
			},

			Weapons = {
				ActiveStance = "Single",
				Primary = {
					ID = "LIGHTSABER",
				},
			},
		}),

		Randomize = {
			RaceNames = { "Shadowborn", "Human", "Hornkin", "Frostkin", "Avian" },
			ArmorNameIncludes = { "Shadowborn", "Knight", "Dark", "Robe" },
			SaberColors = { "Crimson", "Violet", "Ember" },
		},
	},

	ShadowLord = {
		Overrides = makePreset({
			Info = {
				Faction = "Shadowborn",
			},

			Cosmetics = {
				SaberForm = "Vanguard",
				SaberColor = {
					Color = "Crimson",
				},
			},

			Weapons = {
				ActiveStance = "Single",
				Primary = {
					ID = "LIGHTSABER",
				},
			},
		}),

		Randomize = {
			RaceNames = { "Shadowborn", "Human", "Hornkin", "Frostkin" },
			ArmorNameIncludes = { "Shadowborn", "Lord", "Dark", "Grand", "Robe" },
			SaberColors = { "Crimson", "Violet" },
		},
	},
}

return NPCDataPresets
