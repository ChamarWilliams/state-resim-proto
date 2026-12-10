return {
	["Emoting"] = {
		StartTime = os.clock(),
		Duration = 0,

		Type = "NormalInteger",
	},
	["Frozen"] = {
		StartTime = os.clock(),
		Duration = 0,
		
		Type = "NormalInteger",
	},
	["Guardbroken"] = {
		StartTime = os.clock(),
		Duration =  0,

		Type = "NormalInteger"
	},
	["PerfectBlocked"] = {
		StartTime = os.clock(),
		Duration =  0,

		Type = "NormalInteger"
	},
	["InAir"] = {
		StartTime = os.clock(),
		Duration =  0,

		Type = "NormalInteger"
	},
	["Dashing"] = {
		StartTime = os.clock(),
		Duration =  0,

		Type = "NormalInteger"
	},
	["IFrame"] = {
		StartTime = os.clock(),
		Duration =  0,
		
		IFrameType = "",
		
		Type = "NormalInteger"
	},
	["DamageMultiplier"] = {
		StartTime = os.clock(),
		Duration =  0,
		
		DamageBooster = 1,

		Type = "NormalInteger"
	},
	["Action"] = {
		StartTime = os.clock(),
		Duration =  0,

		AllowedSkills = {}, --[SkillName] = true

		Type = "Boolean"
	},
	["Swinging"] = {
		StartTime = os.clock(),
		Duration =  0,
	
		AllowedSkills = {}, --[SkillName] = true
		
		Type = "Boolean"
	},
	
	["Blocking"] = {
		StartTime = os.clock(),
		Duration = 0,
		
		AllowedSkills = {}, --[SkillName] = true
		
		Public = true,
		Type = "Boolean"
	},
	
	["Parrying"] = {
		StartTime = os.clock(),
		Duration = 0,

		AllowedSkills = {}, --[SkillName] = true

		Public = true,
		Type = "Boolean"
	},
	
	["Equipped"] = {
		StartTime = os.clock(),
		Duration = 0,

		EquipType = "Fist",
		IsEquiped = false,

		Type = "Boolean"
	},
	
	["Ignited"] = {
		StartTime = os.clock(),
		Duration = 0,

		IsIgnited = false,

		Type = "Boolean"
	},
		
	["Running"] = {
		StartTime = os.clock(),
		Duration = 0,

		Type = "Boolean"
	},
	["Stunned"] = {
		StartTime = os.clock(),
		Duration = 0,

		Type = "SpecialInteger"
	},
	["Speed"] = {
		StartTime = os.clock(),
		Duration =  0,
		
		DefaultSpeed = 14,
		Priority = 1,
		
		Type = "NormalInteger"
	},	
	["LastAbility"] = {
		StartTime = os.clock(),
		Duration = 0,

		Skill = "",

		Type = "SpecialInteger"
	},
	["LastSkill"] = {
		StartTime = os.clock(),
		Duration = 0,
		
		Skill = "",

		Type = "SpecialInteger"
	},
	["LastHit"] = {
		StartTime = os.clock(),
		Duration =  .5,
		
		LastTarget = "",
		LastDamaged = 0,
		
		Type = "SpecialInteger"
	},
	["Knocked"] = {
		StartTime = os.clock(),
		Duration = 15,
		NoLean = true,
		Action = true,
		Type = "Boolean"
	},
	["BlockBroken"] = {
		StartTime = os.clock(),
		Duration = 2,
		Action = true,
		NoLean = true,
		Locked = true,
		Type = "Boolean"
	},
	["NoPostureRegen"] = {
		StartTime = os.clock(),
		Duration = 2,
		NoLean = true,
		Type = "Boolean"
	},
	["Stun"] = {
		StartTime = os.clock(),
		Duration = 1,
		Action = true,
		SetSpeed = 5,
		CannotJump = true,
		NoLean = true,
		Type = "Boolean"
	},
	["DeathBlowState"] = {
		StartTime = os.clock(),
		Duration = 2,
		Action = true,
		NoLean = true,
		Locked = true,
		Type = "Boolean"
	},
	["NoHeal"] = {
		StartTime = os.clock(),
		Duration = 2,
		NoLean = true,
		Type = "Boolean"
	},
	["NoForceRegen"] = {
		StartTime = os.clock(),
		Duration = 2,
		NoLean = true,
		Type = "Boolean"
	},
	["Parried"] = {
		StartTime = os.clock(),
		Duration = 0.5,
		SetSpeed = 0,
		Locked = true,
		Type = "Boolean"
	},
}
