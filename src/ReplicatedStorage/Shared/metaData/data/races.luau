local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceInfo = {
	[1] = {
		RaceName = "Human",
		Description = "True Son of the Empire",
		Rarity = 0.1,
		HasHair = true,
		SkinColor = {
			[1] = {["R"] = 255,["G"] = 225,["B"] = 190,},
			[2] = {["R"] = 255,["G"] = 241,["B"] = 192,},
			[3] = {["R"] = 215,["G"] = 197,["B"] = 154,},
			[4] = {["R"] = 255,["G"] = 211,["B"] = 149,},
			[5] = {["R"] = 255,["G"] = 204,["B"] = 153,},
			[6] = {["R"] = 185,["G"] = 150,["B"] = 96,},
			[7] = {["R"] = 180,["G"] = 144,["B"] = 108,},
			[8] = {["R"] = 150,["G"] = 120,["B"] = 90,},
			[9] = {["R"] = 113,["G"] = 90,["B"] = 68,},
			[10] = {["R"] = 84,["G"] = 67,["B"] = 50,},
			[11] = {["R"] = 68,["G"] = 54,["B"] = 41,},
			[12] = {["R"] = 199,["G"] = 148,["B"] = 87,},
		},
		HairColors = {
			[1] = {["R"] = 150,["G"] = 143,["B"] = 137,},
			[2] = {["R"] = 163,["G"] = 144,["B"] = 110,},
			[3] = {["R"] = 29,["G"] = 32,["B"] = 33,},
			[4] = {["R"] = 112,["G"] = 63,["B"] = 47,},
			[5] = {["R"] = 71,["G"] = 57,["B"] = 42,},
			[6] = {["R"] = 77,["G"] = 56,["B"] = 46,},
			[7] = {["R"] = 49,["G"] = 41,["B"] = 32,},
			[8] = {["R"] = 190,["G"] = 167,["B"] = 128,},
			[9] = {["R"] = 121,["G"] = 108,["B"] = 63,},
		},
		PupilColors = {
			[1] = {["R"] = 80,["G"] = 122,["B"] = 176,},
			[2] = {["R"] = 80,["G"] = 150,["B"] = 176,},
			[3] = {["R"] = 147,["G"] = 162,["B"] = 71,},
			[4] = {["R"] = 118,["G"] = 162,["B"] = 68,},
			[5] = {["R"] = 191,["G"] = 122,["B"] = 65,},
			[6] = {["R"] = 232,["G"] = 134,["B"] = 64,},
			[7] = {["R"] = 108,["G"] = 62,["B"] = 30,},
			[8] = {["R"] = 76,["G"] = 53,["B"] = 53,},
			[9] = {["R"] = 34,["G"] = 34,["B"] = 34,},
			[10] = {["R"] = 112,["G"] = 73,["B"] = 109,},
			[11] = {["R"] = 94,["G"] = 72,["B"] = 112,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Human"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0.2
		}
	},
	[2] = {
		RaceName = "Sylvan",
		Description = "Traitors of Ryloth...those dirty scum",
		Rarity = 0.1,
		SkinColor = {
			[1] = {["R"] = 79,["G"] = 108,["B"] = 140,},
			[2] = {["R"] = 71,["G"] = 121,["B"] = 68,},
			[3] = {["R"] = 63,["G"] = 87,["B"] = 106,},
			[4] = {["R"] = 101,["G"] = 135,["B"] = 95,},
			[5] = {["R"] = 124,["G"] = 93,["B"] = 140,},
			[6] = {["R"] = 123,["G"] = 135,["B"] = 73,},
			[7] = {["R"] = 163,["G"] = 75,["B"] = 75,},
			[8] = {["R"] = 163,["G"] = 126,["B"] = 63,},
			[9] = {["R"] = 124,["G"] = 45,["B"] = 45,},
			[10] = {["R"] = 217,["G"] = 189,["B"] = 95,},
			[11] = {["R"] = 213,["G"] = 124,["B"] = 73,},
			[12] = {["R"] = 94,["G"] = 72,["B"] = 112,},
			[13] = {["R"] = 73,["G"] = 66,["B"] = 112,},
			[14] = {["R"] = 120,["G"] = 167,["B"] = 213,},
			[15] = {["R"] = 160,["G"] = 123,["B"] = 191,},
			[16] = {["R"] = 146,["G"] = 176,["B"] = 121,},
			[17] = {["R"] = 255,["G"] = 148,["B"] = 148,},
		},
		PupilColors = {
			[1] = {["R"] = 80,["G"] = 122,["B"] = 176,},
			[2] = {["R"] = 80,["G"] = 150,["B"] = 176,},
			[3] = {["R"] = 147,["G"] = 162,["B"] = 71,},
			[4] = {["R"] = 118,["G"] = 162,["B"] = 68,},
			[5] = {["R"] = 191,["G"] = 122,["B"] = 65,},
			[6] = {["R"] = 232,["G"] = 134,["B"] = 64,},
			[7] = {["R"] = 108,["G"] = 62,["B"] = 30,},
			[8] = {["R"] = 76,["3"] = 53,["B"] = 53,},
			[9] = {["R"] = 34,["G"] = 34,["B"] = 34,},
			[10] = {["R"] = 112,["G"] = 73,["B"] = 109,},
			[11] = {["R"] = 94,["G"] = 72,["B"] = 112,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Sylvan"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 1,
			ForceRegeneration = 0.1
		}
	},
	[3] = {
		RaceName = "Ocularis",
		Description = "Enslaved millenia ago by the bunnies of Palp",
		Rarity = 0.05,
		HasFace = true,
		SkinColor = {
			[1] = {["R"] = 176,["G"] = 143,["B"] = 89,},
			[2] = {["R"] = 130,["G"] = 105,["B"] = 66,},
			[3] = {["R"] = 158,["G"] = 111,["B"] = 77,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Ocularis"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 1,
			ForceRegeneration = 0
		}
	},
	[4] = {
		RaceName = "Frostkin",
		Description = "Blue-skinned inferior species to the glorious EMPIRE",
		Rarity = 0.05,
		HasHair = true,
		HasPupil = false,
		SkinColor = {
			[1] = {["R"] = 50,["G"] = 98,["B"] = 186,},
			[2] = {["R"] = 109,["G"] = 157,["B"] = 234,},
			[3] = {["R"] = 63,["G"] = 92,["B"] = 135,},
			[4] = {["R"] = 38,["G"] = 76,["B"] = 141,},
			[5] = {["R"] = 77,["G"] = 94,["B"] = 247,},
			[6] = {["R"] = 74,["G"] = 77,["B"] = 121,},
			[7] = {["R"] = 37,["G"] = 73,["B"] = 136,},
		},
		HairColors = {
			[1] = {["R"] = 20,["G"] = 25,["B"] = 33,},
			[2] = {["R"] = 27,["G"] = 37,["B"] = 58,},
			[3] = {["R"] = 25,["G"] = 28,["B"] = 45,},
			[4] = {["R"] = 38,["G"] = 36,["B"] = 65,},
			[5] = {["R"] = 27,["G"] = 28,["B"] = 44,},
		},
		PupilColors = {
			[1] = {["R"] = 255,["G"] = 61,["B"] = 35,},
			[2] = {["R"] = 255,["G"] = 75,["B"] = 75,},
			[3] = {["R"] = 255,["G"] = 43,["B"] = 43,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 11,["B"] = 11,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Frostkin"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 1,
			ForceRegeneration = 0
		}
	},
	[5] = {
		RaceName = "Tideborn",
		Description = "Kit Fisto's species",
		Rarity = 0.1,
		SkinColor = {
			[1] = {["R"] = 0,["G"] = 0,["B"] = 150,},
			[2] = {["R"] = 0,["G"] = 80,["B"] = 0,},
			[3] = {["R"] = 80,["G"] = 0,["B"] = 80,},
			[4] = {["R"] = 80,["G"] = 80,["B"] = 80,},
			[5] = {["R"] = 150,["G"] = 150,["B"] = 0,},
			[6] = {["R"] = 150,["G"] = 90,["B"] = 0,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Tideborn"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0.1
		}
	},
	[6] = {
		RaceName = "Hornkin",
		Description = "Kindness-spreading warriors of Dathomir who love flowers and sunshine",
		Rarity = 0.1,
		SkinColor = {
			[1] = {["R"] = 190,["G"] = 150,["B"] = 118,},
			[2] = {["R"] = 190,["G"] = 150,["B"] = 82,},
			[3] = {["R"] = 172,["G"] = 119,["B"] = 65,},
			[4] = {["R"] = 131,["G"] = 60,["B"] = 60,},
			[5] = {["R"] = 106,["G"] = 30,["B"] = 30,},
		},
		PupilColors = {
			[1] = {["R"] = 162,["G"] = 106,["B"] = 28,},
			[2] = {["R"] = 255,["G"] = 164,["B"] = 44,},
			[3] = {["R"] = 161,["G"] = 89,["B"] = 56,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Hornkin"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0.1
		}
	},
	[7] = {
		RaceName = "Verdant",
		Description = "The Traitor Luminara's species...",
		Rarity = 0.1,
		HasHair = true,
		SkinColor = {
			[1] = {["R"] = 140,["G"] = 171,["B"] = 99,},
			[2] = {["R"] = 109,["G"] = 132,["B"] = 77,},
			[3] = {["R"] = 138,["G"] = 150,["B"] = 96,},
			[4] = {["R"] = 153,["G"] = 166,["B"] = 87,},
			[5] = {["R"] = 201,["G"] = 238,["B"] = 126,},
		},
		HairColors = {
			[1] = {["R"] = 26,["G"] = 26,["B"] = 24,},
			[2] = {["R"] = 43,["G"] = 44,["B"] = 39,},
			[3] = {["R"] = 32,["G"] = 33,["B"] = 29,},
		},
		PupilColors = {
			[1] = {["R"] = 80,["G"] = 122,["B"] = 176,},
			[2] = {["R"] = 80,["G"] = 150,["B"] = 176,},
			[3] = {["R"] = 147,["G"] = 162,["B"] = 71,},
			[4] = {["R"] = 118,["G"] = 162,["B"] = 68,},
			[5] = {["R"] = 191,["G"] = 122,["B"] = 65,},
			[6] = {["R"] = 232,["G"] = 134,["B"] = 64,},
			[7] = {["R"] = 108,["G"] = 62,["B"] = 30,},
			[8] = {["R"] = 76,["G"] = 53,["B"] = 53,},
			[9] = {["R"] = 34,["G"] = 34,["B"] = 34,},
			[10] = {["R"] = 112,["G"] = 73,["B"] = 109,},
			[11] = {["R"] = 94,["G"] = 72,["B"] = 112,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Verdant"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 1,
			ForceRegeneration = 0.1
		}
	},
	[8] = {
		RaceName = "Elderkin",
		Description = "Small tiny evil creatures of doom",
		Rarity = 0.1,
		SkinColor = {
			[1] = {["R"] = 93,["G"] = 104,["B"] = 55,},
			[2] = {["R"] = 73,["G"] = 104,["B"] = 73,},
			[3] = {["R"] = 94,["G"] = 104,["B"] = 79,},
		},
		PupilColors = {
			[1] = {["R"] = 80,["G"] = 122,["B"] = 176,},
			[2] = {["R"] = 80,["G"] = 150,["B"] = 176,},
			[3] = {["R"] = 147,["G"] = 162,["B"] = 71,},
			[4] = {["R"] = 118,["G"] = 162,["B"] = 68,},
			[5] = {["R"] = 191,["G"] = 122,["B"] = 65,},
			[6] = {["R"] = 232,["G"] = 134,["B"] = 64,},
			[7] = {["R"] = 108,["G"] = 62,["B"] = 30,},
			[8] = {["R"] = 76,["G"] = 53,["B"] = 53,},
			[9] = {["R"] = 34,["G"] = 34,["B"] = 34,},
			[10] = {["R"] = 112,["G"] = 73,["B"] = 109,},
			[11] = {["R"] = 94,["G"] = 72,["B"] = 112,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Elderkin"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 2,
			ForceRegeneration = 0.3
		}
	},
	[9] = {
		RaceName = "Scalekin",
		Description = "Bug pit of despair",
		Rarity = 0.1,
		HasFace = false,
		SkinColor = {
			[1] = {["R"] = 47,["G"] = 93,["B"] = 66,},
			[2] = {["R"] = 96,["G"] = 93,["B"] = 171,},
			[3] = {["R"] = 108,["G"] = 140,["B"] = 86,},
			[4] = {["R"] = 62,["G"] = 124,["B"] = 131,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Scalekin"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0
		}
	},
	[10] = {
		RaceName = "Shadowborn",
		Description = "True kindness spreaders",
		Rarity = 0.1,
		HasHair = true,
		SkinColor = {
			[1] = {["R"] = 80,["G"] = 31,["B"] = 31,},
			[2] = {["R"] = 108,["G"] = 42,["B"] = 42,},
			[3] = {["R"] = 163,["G"] = 63,["B"] = 63,},
		},
		HairColors = {
			[1] = {["R"] = 150,["G"] = 143,["B"] = 137,},
			[2] = {["R"] = 163,["G"] = 144,["B"] = 110,},
			[3] = {["R"] = 29,["G"] = 32,["B"] = 33,},
			[4] = {["R"] = 27,["G"] = 19,["B"] = 19,},
		},
		PupilColors = {
			[1] = {["R"] = 255,["G"] = 141,["B"] = 65,},
			[2] = {["R"] = 255,["G"] = 197,["B"] = 61,},
			[3] = {["R"] = 255,["G"] = 65,["B"] = 65,},
			[4] = {["R"] = 162,["G"] = 41,["B"] = 41,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Shadowborn"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0.1
		}
	},
	[11] = {
		RaceName = "Avian",
		Description = "Clanker Slaves to the true Shadow Race",
		Rarity = 0.05,
		HasFace = false,
		SkinColor = {
			[1] = {["R"] = 90,["G"] = 76,["B"] = 72,},
			[2] = {["R"] = 83,["G"] = 86,["B"] = 90,},
		},
		PupilColors = {
			[1] = {["R"] = 255,["G"] = 167,["B"] = 60,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Avian"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 3,
			ForceRegeneration = 0
		}
	},
	[12] = {
		RaceName = "Ursine",
		Description = "CHEWYYY",
		Rarity = 0.05,
		SkinColor = {
			[1] = {["R"] = 80,["G"] = 40,["B"] = 10,},
			[2] = {["R"] = 10,["G"] = 10,["B"] = 10,},
			[3] = {["R"] = 80,["G"] = 80,["B"] = 80,},
			[4] = {["R"] = 200,["G"] = 200,["B"] = 200,},
		},
		PupilColors = {
			[1] = {["R"] = 255,["G"] = 167,["B"] = 60,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Ursine"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0
		}
	},
	[13] = {
		RaceName = "Ironclad",
		Description = "Irrelevant Mask Race, PLEASE SPIN THIS",
		Rarity = 0.1,
		SkinColor = {
			[1] = {["R"] = 90,["G"] = 95,["B"] = 70,},
			[2] = {["R"] = 97,["G"] = 102,["B"] = 75,},
			[3] = {["R"] = 85,["G"] = 86,["B"] = 68,},
		},
		PupilColors = {
			[1] = {["R"] = 255,["G"] = 167,["B"] = 60,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Ironclad"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0
		}
	},
	[14] = {
		RaceName = "Boneward",
		Description = "Glorified bot wookies",
		Rarity = 0.1,
		SkinColor = {
			[1] = {["R"] = 76,["G"] = 44,["B"] = 44,},
			[2] = {["R"] = 76,["G"] = 32,["B"] = 32,},
			[3] = {["R"] = 57,["G"] = 33,["B"] = 33,},
		},
		PupilColors = {
			[1] = {["R"] = 255,["G"] = 167,["B"] = 60,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Boneward"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0
		}
	},
	[15] = {
		RaceName = "Saurian",
		Description = "W bounty hunter regen race",
		Rarity = 0.1,
		SkinColor = {
			[1] = {["R"] = 74,["G"] = 77,["B"] = 48,},
			[2] = {["R"] = 104,["G"] = 108,["B"] = 67,},
			[3] = {["R"] = 108,["G"] = 97,["B"] = 69,},
			[4] = {["R"] = 156,["G"] = 131,["B"] = 110,},
		},
		PupilColors = {
			[1] = {["R"] = 0,["G"] = 0,["B"] = 0,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Saurian"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0,
			ForceRegeneration = 0
		}
	},
	[16] = {
		RaceName = "Sightless",
		Description = "INSANE AURA WITH THE BLINDFOLD",
		Rarity = 0.1,
		HasHair = true,
		HasFace = false,
		SkinColor = {
			[1] = {["R"] = 255,["G"] = 225,["B"] = 190,},
			[2] = {["R"] = 255,["G"] = 241,["B"] = 192,},
			[3] = {["R"] = 215,["G"] = 197,["B"] = 154,},
			[4] = {["R"] = 255,["G"] = 211,["B"] = 149,},
			[5] = {["R"] = 255,["G"] = 204,["B"] = 153,},
			[6] = {["R"] = 185,["G"] = 150,["B"] = 96,},
			[7] = {["R"] = 180,["G"] = 144,["B"] = 108,},
			[8] = {["R"] = 150,["G"] = 120,["B"] = 90,},
			[9] = {["R"] = 113,["G"] = 90,["B"] = 68,},
			[10] = {["R"] = 84,["G"] = 67,["B"] = 50,},
			[11] = {["R"] = 68,["G"] = 54,["B"] = 41,},
			[12] = {["R"] = 199,["G"] = 148,["B"] = 87,},
		},
		HairColors = {
			[1] = {["R"] = 150,["G"] = 143,["B"] = 137,},
			[2] = {["R"] = 163,["G"] = 144,["B"] = 110,},
			[3] = {["R"] = 29,["G"] = 30,["B"] = 33,},
			[4] = {["R"] = 112,["G"] = 63,["B"] = 47,},
			[5] = {["R"] = 71,["G"] = 57,["B"] = 42,},
			[6] = {["R"] = 77,["G"] = 56,["B"] = 46,},
			[7] = {["R"] = 49,["G"] = 41,["B"] = 32,},
			[8] = {["R"] = 190,["G"] = 167,["B"] = 128,},
			[9] = {["R"] = 121,["G"] = 108,["B"] = 63,},
		},
		PupilColors = {
			[1] = {["R"] = 80,["G"] = 122,["B"] = 176,},
			[2] = {["R"] = 80,["G"] = 150,["B"] = 176,},
			[3] = {["R"] = 147,["G"] = 162,["B"] = 71,},
			[4] = {["R"] = 118,["G"] = 162,["B"] = 68,},
			[5] = {["R"] = 191,["G"] = 122,["B"] = 65,},
			[6] = {["R"] = 232,["G"] = 134,["B"] = 64,},
			[7] = {["R"] = 108,["G"] = 62,["B"] = 30,},
			[8] = {["R"] = 76,["G"] = 53,["B"] = 53,},
			[9] = {["R"] = 34,["G"] = 34,["B"] = 34,},
			[10] = {["R"] = 112,["G"] = 73,["B"] = 109,},
			[11] = {["R"] = 94,["G"] = 72,["B"] = 112,},
		},
		SocketColors = {
			[1] = {["R"] = 255,["G"] = 255,["B"] = 255,},
		},
		Cosmetics = ReplicatedStorage.Assets.Races["Sightless"].Cosmetics:GetChildren(),
		Buffs = {
			Regeneration = 0.1,
			ForceRegeneration = 3
		}
	},
}

RaceInfo.List = {}
RaceInfo.NameIndex = {}

for id, race in pairs(RaceInfo) do
	if typeof(id) == "number" and typeof(race) == "table" then
		race.ID = race.ID or id
		race.Name = race.Name or race.RaceName
		table.insert(RaceInfo.List, race)

		if race.Name then
			RaceInfo.NameIndex[race.Name] = race
		end

		if race.RaceName then
			RaceInfo.NameIndex[race.RaceName] = race
		end
	end
end

table.sort(RaceInfo.List, function(a, b)
	return (a.ID or 0) < (b.ID or 0)
end)

function RaceInfo.GetByID(id)
	local numericId = tonumber(id)
	for _, race in ipairs(RaceInfo.List) do
		if race.ID == numericId then
			return race
		end
	end
	return nil
end

function RaceInfo.GetByName(name)
	return RaceInfo.NameIndex[name]
end

function RaceInfo.GetRace(idOrName)
	if tonumber(idOrName) then
		return RaceInfo.GetByID(tonumber(idOrName))
	end
	return RaceInfo.GetByName(idOrName)
end

function RaceInfo.GetRandomRace()
	if #RaceInfo.List == 0 then
		return nil
	end
	return RaceInfo.List[math.random(1, #RaceInfo.List)]
end

function RaceInfo.RaceVector(race)
	local raceName = typeof(race) == "table" and (race.Name or race.RaceName) or race

	if raceName == "Sylvan" or raceName == "Elderkin" then
		return Vector3.new(-1, 0, 0)
	end

	return Vector3.new(0, 0, 1)
end

function RaceInfo.GetRandomRaceByRarity()
	local totalWeight = 0

	for _, race in ipairs(RaceInfo.List) do
		totalWeight += race.Rarity or 1
	end

	if totalWeight <= 0 then
		return RaceInfo.GetRandomRace()
	end

	local pick = math.random() * totalWeight
	local running = 0

	for _, race in ipairs(RaceInfo.List) do
		running += race.Rarity or 1
		if pick <= running then
			return race
		end
	end

	return RaceInfo.List[#RaceInfo.List]
end

function RaceInfo.GetAllRaceNames()
	local names = {}

	for _, race in ipairs(RaceInfo.List) do
		table.insert(names, race.Name or race.RaceName)
	end

	table.sort(names)
	return names
end

function RaceInfo.GetCosmetics(race)
	if typeof(race) ~= "table" then
		race = RaceInfo.GetRace(race)
	end

	if race and typeof(race.Cosmetics) == "function" then
		return race.Cosmetics()
	end

	if race and typeof(race.Cosmetics) == "table" then
		return race.Cosmetics
	end

	return {}
end

function RaceInfo.PrintAllRaceInfo()
	for _, race in ipairs(RaceInfo.List) do
		print(
			string.format(
				"Race: %s | Rarity: %s | HasHair: %s | HasFace: %s",
				tostring(race.Name or race.RaceName),
				tostring(race.Rarity),
				race.HasHair and "true" or "false",
				race.HasFace and "true" or "false"
			)
		)
	end
end

return RaceInfo