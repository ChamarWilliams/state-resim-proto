--!strict

local MovementAnimations = {}

local AnimationCategory = {
    COMBAT = "Combat"
}

local CombatDatabase = {
	[15136359435] = { 
		Name = "GettingGripped",
		AllowedCategories = { AnimationCategory.COMBAT },
		RequiresWeapon = true,
		RequiresForm = false,
		RequiresState = {"Knocked"},
		Priority = "Action"
	},
    
}

function MovementAnimations.GetMovementAnimationPermissions(animationId: number)
    return CombatDatabase[animationId]
end

return MovementAnimations
