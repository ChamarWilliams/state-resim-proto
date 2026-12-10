local FormInfo = {}

-- Let BaseDamage = 10
-- Base Saber Damage has been made 10, yes.

FormInfo = {
	[2] = {
		Name = "Duelist",
		DamageMultiplier = 1.4,
		MaxPosture = 100,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0, -3.75},
				HitboxSize = {6, 6, 15.5},
				StartHitboxFrame = 18
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 11.5},
				StartHitboxFrame = 19
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 11.5},
				StartHitboxFrame = 19
			},
			Swing4 = {
				HitboxOffset = {0,0,-3.75},
				HitboxSize = {6, 6, 15.5},
				StartHitboxFrame = 19
			},
			Heavy = {
				HitboxOffset = {0,0,-3.75},
				HitboxSize = {6, 6, 15.5},
				StartHitboxFrame = 28
			},
			PreHeavy = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 6, 14},
				StartHitboxFrame = 33
			},
		}
	},
	[4] = {
		Name = "Acrobat",
		DamageMultiplier = 1.2,
		MaxPosture = 90,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {7, 8, 12},
				StartHitboxFrame = 15
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {7, 8, 12},
				StartHitboxFrame = 16
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {7, 8, 12},
				StartHitboxFrame = 16
			},
			Swing4 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {7, 8, 12},
				StartHitboxFrame = 19
			},
			Heavy = {
				HitboxOffset = {0,0,-9},
				HitboxSize = {7, 6, 14},
				StartHitboxFrame = 33
			},
		}
	},
	["Baton"] = {
		Name = "Baton",
		DamageMultiplier = 1.5,
		MaxPosture = 80,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 20
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 50
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 16
			},
			Swing4 = {
				HitboxOffset = {0,0,-7},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 16
			},
			Heavy = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {14, 8, 14},
				StartHitboxFrame = 28
			},
			Aerial = {
				HitboxOffset = {0, -2, -10},
				HitboxSize = {8, 10, 14},
				StartHitboxFrame = 0,
			}
		}
	},
	["Knife"] = {
		Name = "Knife",
		DamageMultiplier = 1.15,
		MaxPosture = 60,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {6, 8, 10},
				StartHitboxFrame = 20
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {6, 8, 10},
				StartHitboxFrame = 50
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {6, 8, 10},
				StartHitboxFrame = 16
			},
			Swing4 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {6, 8, 10},
				StartHitboxFrame = 16
			},
			Heavy = {
				HitboxOffset = {0,0,-9},
				HitboxSize = {6, 8, 10},
				StartHitboxFrame = 28
			},
			Aerial = {
				HitboxOffset = {0, -3, -5},
				HitboxSize = {6, 14, 8},
				StartHitboxFrame = 0,
			}
		}
	},
	[7] = {
		Name = "Tempest",
		DamageMultiplier = 1.5,
		MaxPosture = 100,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {12, 6, 13},
				StartHitboxFrame = 20
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {12, 6, 13},
				StartHitboxFrame = 50
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {12, 6, 13},
				StartHitboxFrame = 16
			},
			Swing4 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {12, 6, 13},
				StartHitboxFrame = 16
			},
			Heavy = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {5, 15, 12},
				StartHitboxFrame = 28
			},
		}
	},
	[6] = {
		Name = "Equilibrium",
		DamageMultiplier = 1.3,
		MaxPosture = 100,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 8, 12.5},
				StartHitboxFrame = 15
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 8, 12.5},
				StartHitboxFrame = 16
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 8, 12.5},
				StartHitboxFrame = 16
			},
			Swing4 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 8, 12.5},
				StartHitboxFrame = 19
			},
			Heavy = {
				HitboxOffset = {0,0,-4.5},
				HitboxSize = {10, 6, 13},
				StartHitboxFrame = 33
			},
			PreHeavy = {
				HitboxOffset = {0,0,-4.5},
				HitboxSize = {10, 6, 13},
				StartHitboxFrame = 33
			},
		}
	},
	[5] = {
		Name = "Bulwark",
		DamageMultiplier = 1.5,
		MaxPosture = 100,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 13},
				StartHitboxFrame = 15
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 13},
				StartHitboxFrame = 16
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 13},
				StartHitboxFrame = 16
			},
			Swing4 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 13},
				StartHitboxFrame = 19
			},
			Heavy = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 8, 14},
				StartHitboxFrame = 33
			},
			PreHeavy = {
				HitboxOffset = {0,0,-4.5},
				HitboxSize = {10, 8, 14},
				StartHitboxFrame = 33
			},
		}
	},
	[1] = {
		Name = "Vanguard",
		DamageMultiplier = 1.6,
		MaxPosture = 100,
		Timing = {
			Swing1 = {
				StartupSeconds = 28 / 60,
				ActiveSeconds = 0.1,
				RecoverySeconds = 0.22,
				Parryable = true,
				AttackInstanceKind = "Light",
			},
			Swing2 = {
				StartupSeconds = 28 / 60,
				ActiveSeconds = 0.1,
				RecoverySeconds = 0.22,
				Parryable = true,
				AttackInstanceKind = "Light",
			},
			Swing3 = {
				StartupSeconds = 28 / 60,
				ActiveSeconds = 0.1,
				RecoverySeconds = 0.24,
				Parryable = true,
				AttackInstanceKind = "Light",
			},
			Swing4 = {
				StartupSeconds = 28 / 60,
				ActiveSeconds = 0.1,
				RecoverySeconds = 0.28,
				Parryable = true,
				GuardBreakable = true,
				AttackInstanceKind = "Light",
			},
			Heavy = {
				StartupSeconds = 50 / 60,
				ActiveSeconds = 0.12,
				RecoverySeconds = 0.35,
				Parryable = true,
				GuardBreakable = true,
				AttackInstanceKind = "Heavy",
			},
			Heavy2 = {
				StartupSeconds = 28 / 60,
				ActiveSeconds = 0.12,
				RecoverySeconds = 0.3,
				Parryable = true,
				GuardBreakable = true,
				AttackInstanceKind = "Heavy",
			},
			Aerial = {
				StartupSeconds = 0,
				ActiveSeconds = 0.12,
				RecoverySeconds = 0.28,
				Parryable = true,
				AttackInstanceKind = "Aerial",
			},
			Parry = {
				StartupSeconds = 0,
				ActiveSeconds = 0.1,
				PerfectWindowSeconds = 0.033,
				RecoverySeconds = 0.25,
				RiposteBufferSeconds = 0.15,
			},
		},
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 28,
				WindUpHoldAtN = 0.22,
				WindUpHoldDuration = 0.11,
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 28,
				WindUpHoldAtN = 0.22,
				WindUpHoldDuration = 0.11,
			},
			Swing3 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 28,
				WindUpHoldAtN = 0.22,
				WindUpHoldDuration = 0.11,
			},
			Swing4 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 28,
				WindUpHoldAtN = 0.2,
				WindUpHoldDuration = 0.11,
			},
			Heavy = {
				HitboxOffset = {0,0,-9},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 50,
				WindUpHoldAtN = 0.45,
				WindUpHoldDuration = 0.11,
				BlockBreak = {
					PostureMultiplier = 1
				}
			},
			Heavy2 = {
				HitboxOffset = {0,0,-9},
				HitboxSize = {8, 8, 12},
				StartHitboxFrame = 28,
				BlockBreak = {
					PostureMultiplier = 1
				}
			},
			Aerial = {
				HitboxOffset = {0, -2, -10},
				HitboxSize = {8, 8, 14},
				StartHitboxFrame = 0,
			}
		}
	},
	[3] = {
		Name = "Bastion",
		DamageMultiplier = 1.5,
		MaxPosture = 120,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 8, 10},
				StartHitboxFrame = 18
			},
			Swing2 = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {10, 8, 10},
				StartHitboxFrame = 18
			},
			Swing3 = {
				HitboxOffset = {0,0,-3.25},
				HitboxSize = {10, 8, 11},
				StartHitboxFrame = 18
			},
			Swing4 = {
				HitboxOffset = {0,0,-3.25},
				HitboxSize = {10, 8, 11},
				StartHitboxFrame = 19
			},
			Heavy = {
				HitboxOffset = {0,0,0},
				HitboxSize = {17, 10, 17},
				StartHitboxFrame = 33
			},
		}
	},
	["Staff"] = {
		Name = "Staff",
		DamageMultiplier = 1.2,
		MaxPosture = 80,
		Hitboxes = {
			Swing1 = {
				HitboxOffset = 0,0,3,
				HitboxSize = 8, 6, 11.5,
				StartHitboxFrame = 18
			},
			Swing2 = {
				HitboxOffset = 0,0,3,
				HitboxSize = 8, 6, 11.5,
				StartHitboxFrame = 20
			},
			Swing3 = {
				HitboxOffset = 0,0,3,
				HitboxSize = 8, 6, 11.5,
				StartHitboxFrame = 19
			},
			Swing4 = {
				HitboxOffset = 0,0,3,
				HitboxSize = 8, 6, 11.5,
				StartHitboxFrame = 19
			},
			Heavy = {
				HitboxOffset = 0,0,3,
				HitboxSize = 8, 6, 11.5,
				StartHitboxFrame = 33
			},
		}
	},
	["Handgun"] = {
		MaxPosture = 100,
		Name = "Handgun",
		DamageMultiplier = 1,
		Hitboxes = {
			Heavy = {
				HitboxOffset = {0,0,-3},
				HitboxSize = {8, 6, 11.5},
				StartHitboxFrame = 33
			}
		}
	},
}


local FORM_COMBAT_PROFILES = {
	["Vanguard"] = {
		PostureDamageMultiplier = 1.0,
		HeavyPostureMultiplier = 1.1,
		AerialPostureMultiplier = 0.95,
		ParryPostureRestoreMultiplier = 1.0,
		ParriedAttackerPostureMultiplier = 1.0,
		HeavyGuardBreak = true,
	},
	["Duelist"] = {
		PostureDamageMultiplier = 0.95,
		HeavyPostureMultiplier = 1.05,
		AerialPostureMultiplier = 0.9,
		ParryPostureRestoreMultiplier = 1.1,
		ParriedAttackerPostureMultiplier = 0.9,
		HeavyGuardBreak = false,
	},
	["Bastion"] = {
		PostureDamageMultiplier = 0.8,
		HeavyPostureMultiplier = 0.9,
		AerialPostureMultiplier = 0.85,
		ParryPostureRestoreMultiplier = 1.3,
		ParriedAttackerPostureMultiplier = 0.75,
		HeavyGuardBreak = false,
	},
	["Acrobat"] = {
		PostureDamageMultiplier = 0.9,
		HeavyPostureMultiplier = 1.0,
		AerialPostureMultiplier = 1.25,
		ParryPostureRestoreMultiplier = 0.9,
		ParriedAttackerPostureMultiplier = 1.05,
		HeavyGuardBreak = false,
	},
	["Bulwark"] = {
		PostureDamageMultiplier = 1.18,
		HeavyPostureMultiplier = 1.35,
		AerialPostureMultiplier = 0.9,
		ParryPostureRestoreMultiplier = 0.9,
		ParriedAttackerPostureMultiplier = 1.15,
		HeavyGuardBreak = true,
	},
	["Equilibrium"] = {
		PostureDamageMultiplier = 0.95,
		HeavyPostureMultiplier = 1.0,
		AerialPostureMultiplier = 1.0,
		ParryPostureRestoreMultiplier = 1.05,
		ParriedAttackerPostureMultiplier = 0.95,
		HeavyGuardBreak = false,
	},
	["Tempest"] = {
		PostureDamageMultiplier = 1.15,
		HeavyPostureMultiplier = 1.25,
		AerialPostureMultiplier = 1.05,
		ParryPostureRestoreMultiplier = 0.85,
		ParriedAttackerPostureMultiplier = 1.2,
		HeavyGuardBreak = true,
	},
	["Baton"] = {
		PostureDamageMultiplier = 1.15,
		HeavyPostureMultiplier = 1.2,
		ParryPostureRestoreMultiplier = 0.95,
		ParriedAttackerPostureMultiplier = 1.1,
		HeavyGuardBreak = false,
	},
	["Knife"] = {
		PostureDamageMultiplier = 0.75,
		HeavyPostureMultiplier = 0.85,
		AerialPostureMultiplier = 1.1,
		ParryPostureRestoreMultiplier = 1.0,
		ParriedAttackerPostureMultiplier = 0.85,
		HeavyGuardBreak = false,
	},
	["Staff"] = {
		PostureDamageMultiplier = 1.0,
		HeavyPostureMultiplier = 1.1,
		ParryPostureRestoreMultiplier = 1.1,
		ParriedAttackerPostureMultiplier = 0.95,
		HeavyGuardBreak = false,
	},
	["Handgun"] = {
		PostureDamageMultiplier = 0.45,
		HeavyPostureMultiplier = 0.6,
		ParryPostureRestoreMultiplier = 0.7,
		ParriedAttackerPostureMultiplier = 0.35,
		HeavyGuardBreak = false,
	},
}

local FormNameIndex = {}

for _, form in pairs(FormInfo) do
	local combat = form.Name and FORM_COMBAT_PROFILES[form.Name]
	if combat then
		form.Combat = form.Combat or {}
		for key, value in pairs(combat) do
			if form.Combat[key] == nil then
				form.Combat[key] = value
			end
		end
	end
end

local function GetWindupHold(formKeyOrName, attackName)
	local form = FormInfo[formKeyOrName] or FormNameIndex[formKeyOrName]
	if not form or not form.Hitboxes then return nil end

	local atk = form.Hitboxes[attackName]
	if not atk then return nil end

	local atN = tonumber(atk.WindUpHoldAtN)
	local dur = tonumber(atk.WindUpHoldDuration)

	if not atN or not dur or dur <= 0 then return nil end
	return atN, dur
end

for key, data in pairs(FormInfo) do
	if data.Name then
		FormNameIndex[data.Name] = FormInfo[key]
	end
end

return {
	FormInfo = FormInfo,
	FormNameIndex = FormNameIndex,
	GetWindupHold = GetWindupHold,
}
