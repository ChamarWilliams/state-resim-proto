local DefaultAnimations = {
	[140274267083281] = {
		Name = "Idle_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
	[0] = {
		Name = "Idle_Default2", 
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
	[14769651830] = {
		Name = "Walk_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
	[14769651830] = {
		Name = "Run_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
	[13664111518] = {
		Name = "Jump_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
	[13664107348] = {
		Name = "Fall_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
	[180436334] = {
		Name = "Climb_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {"Climbing"},
		Priority = "Gameplay"
	},
	[178130996] = {
		Name = "Sit_Default",
		AllowedCategories = {"Emote", "Idle"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
	[507784897] = {
		Name = "Swim_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {"Swimming"},
		Priority = "Gameplay"
	},
	[507785072] = {
		Name = "SwimIdle_Default",
		AllowedCategories = {"Idle", "Movement"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {"Swimming"},
		Priority = "Action"
	},
	
	[182393478] = {
		Name = "Tool_None",
		AllowedCategories = {"Combat"},
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {},
		Priority = "Action"
	},
}

function DefaultAnimations.GetDefaultAnimationPermissions(animationId)
	return DefaultAnimations[animationId]
end

return DefaultAnimations