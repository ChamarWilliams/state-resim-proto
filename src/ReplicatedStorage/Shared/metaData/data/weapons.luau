local WeaponInfo = {
	LIGHTSABER = {
		ID = "LIGHTSABER",
		Name = "EnergyBlade",

		StanceCombatType = "Saber",
		AllowedStances = {"Single", "Dual", "Cross"}, 

		DefaultForm = "Vanguard",
		FormCompatible = true,

		CanUseAerial = true,
		GuardCapacity = 60,
		SwingDamage = 10,
		WeaponSlot = "Primary",
		WeaponType = "Saber",
		RangeType = "Melee",
		DamageType = "Saber",
		Combat = {
			PostureProfile = {
				BasePercent = 0.11,
				DamageScalar = 0.48,
				RestorePercent = 0.14,
				RestoreDamageScalar = 0.24,
				AttackerPercent = 0.06,
				AttackerDamageScalar = 0.28,
			},
			PostureDamageMultiplier = 1.0,
			HeavyPostureMultiplier = 1.15,
			AerialPostureMultiplier = 0.9,
			ParryPostureRestoreMultiplier = 1.0,
			ParriedAttackerPostureMultiplier = 1.0,
			HeavyGuardBreak = false,
		},

		WeldLocation = "Side",
		SheathType = "Side",
		SheathOffsets = {
			Left = CFrame.new(-1, -1, -.2) * CFrame.Angles(math.rad(-30),0,math.rad(270)),
			Right = CFrame.new(1,-1,-.2) * CFrame.Angles(math.rad(-30),0,math.rad(270))
		},
		UnsheathOffsets = {
			Right = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(270), 0, math.rad(270)),
			Left = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(270), 0, math.rad(270))
		}
	},
	DUALLIGHTSABER = {
		ID = "LIGHTSABER",
		Name = "EnergyBlade",

		StanceCombatType = "Saber",
		AllowedStances = {"Dual"}, 

		DefaultForm = "Vanguard",
		FormCompatible = true,

		CanUseAerial = true,
		GuardCapacity = 60,
		SwingDamage = 10,
		WeaponSlot = "Primary",
		WeaponType = "Saber",
		RangeType = "Melee",
		DamageType = "Saber",
		Combat = {
			PostureProfile = {
				BasePercent = 0.10,
				DamageScalar = 0.44,
				RestorePercent = 0.13,
				RestoreDamageScalar = 0.22,
				AttackerPercent = 0.055,
				AttackerDamageScalar = 0.25,
			},
			PostureDamageMultiplier = 0.9,
			HeavyPostureMultiplier = 1.05,
			AerialPostureMultiplier = 0.95,
			ParryPostureRestoreMultiplier = 0.95,
			ParriedAttackerPostureMultiplier = 0.9,
			HeavyGuardBreak = false,
		},

		WeldLocation = "Side",
		SheathType = "Side",
		SheathOffsets = {
			Left = CFrame.new(-1, -1, -.2) * CFrame.Angles(math.rad(-30),0,math.rad(270)),
			Right = CFrame.new(1,-1,-.2) * CFrame.Angles(math.rad(-30),0,math.rad(270))
		},
		UnsheathOffsets = {
			Right = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(-90), 0, 0),
			Left = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(-90), 0, 0)
		}
	},
	WOOKIEE_RYYK_BLADES = {
		ID = "WOOKIEE_RYYK_BLADES",
		Name = "TwinBlade_Main",
		OffhandName = "TwinBlade_Off",

		StanceCombatType = "Blade",
		AllowedStances = {"Dual"}, 

		DefaultForm = "Vanguard",
		FormCompatible = false,

		CanUseAerial = true,
		GuardCapacity = 45,
		SwingDamage = 11,
		WeaponSlot = "Primary",
		WeaponType = "Slash",
		RangeType = "Melee",
		DamageType = "Slash",
		Combat = {
			PostureProfile = {
				BasePercent = 0.10,
				DamageScalar = 0.46,
				RestorePercent = 0.11,
				RestoreDamageScalar = 0.20,
				AttackerPercent = 0.055,
				AttackerDamageScalar = 0.26,
			},
			PostureDamageMultiplier = 1.05,
			HeavyPostureMultiplier = 1.18,
			AerialPostureMultiplier = 1.0,
			ParryPostureRestoreMultiplier = 0.95,
			ParriedAttackerPostureMultiplier = 1.05,
			HeavyGuardBreak = false,
		},

		WeldLocation = "Back",
		SheathType = "Back",

		SheathOffsets = {
			Right = CFrame.new(0.6, 0.6, 0.6) * CFrame.Angles(0, math.rad(90), math.rad(45)),
			Left = CFrame.new(-0.6, 0.6, 0.6) * CFrame.Angles(0, math.rad(-90), math.rad(-45))
		},

		UnsheathOffsets = {
			Right = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(-90), 0, 0),
			Left = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(-90), 0, 0)
		}
	},
	DL_44 = {
		ID = "DL_44",
		Name = "HeavyBlaster",

		StanceCombatType = "Blaster",
		AllowedStances = {"Single", "Cross", "Dual"}, 

		DefaultForm = "Marksman", 
		FormCompatible = false,

		AdvanceReloadCompatible = true,
		BlasterType = "Handgun",
		BoltDamage = 30,
		BoltSpeed = 300,
		BoltSpread = 0.5,
		BurstCount = 3,
		CoolTime = 6,
		CurrentFireMode = 1,
		CycleDuration = 1.1,
		Falloff = 250,
		FireModes = {1},
		GasType = "Ionic",
		HeatCapacity = 50,
		HeatGain = 10,
		IsAutomatic = false,
		Recoil = 16,

		CanUseAerial = true,
		GuardCapacity = 0, 
		SwingDamage = 10,
		WeaponSlot = "Secondary",
		WeaponType = "Blaster",
		RangeType = "Ranged",
		DamageType = "Energy",
		Combat = {
			PostureProfile = {
				BasePercent = 0.055,
				DamageScalar = 0.28,
				RestorePercent = 0.08,
				RestoreDamageScalar = 0.12,
				AttackerPercent = 0.025,
				AttackerDamageScalar = 0.10,
			},
			PostureDamageMultiplier = 0.65,
			HeavyPostureMultiplier = 0.75,
			AerialPostureMultiplier = 0.9,
			ParryPostureRestoreMultiplier = 0.75,
			ParriedAttackerPostureMultiplier = 0.45,
			HeavyGuardBreak = false,
		},

		WeldLocation = "Side",
		SheathType = "Side",

		SheathOffsets = {
			Left = CFrame.new(-1, -1, .5) * CFrame.Angles(math.rad(-60), math.rad(-90), math.rad(270)),
			Right = CFrame.new(1, -1, .5) * CFrame.Angles(math.rad(-60), math.rad(-90), math.rad(270))
		},

		UnsheathOffsets = {
			Right = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(-0), math.rad(270), 0),
			Left = CFrame.new(0, -1, 0) * CFrame.Angles(math.rad(-0), 0, 0)
		}
	}
}

return WeaponInfo
