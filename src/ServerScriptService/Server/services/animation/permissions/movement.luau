--!strict

local MovementAnimations = {}

local AnimationCategory = {
    MOVEMENT = "Movement"
}

local MovementDatabase = {
    [14777020421] = { 
        Name = "RunAnim",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Sprinting"},
        Priority = "Action"
    },
    [119808303676220] = { 
        Name = "FrontDash",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },
    
    [89509433435550] = { 
        Name = "BackDash",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },
    
    [15996478313] = { 
        Name = "LeftDash",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },
    
    [15996475816] = { 
        Name = "RightDash",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },
	[16623302565] = { 
        Name = "FrontRoll",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },
    
    [16623290603] = { 
        Name = "BackRoll",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },
    
    [16623323174] = { 
        Name = "LeftRoll",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },
    
    [16623318496] = { 
        Name = "RightRoll",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Dashing"},
        Priority = "Action"
    },

    [122470063944192] = { 
        Name = "InitialSlide",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Sliding"},
        Priority = "Action"
    },
    [138459505404605] = { 
        Name = "SlideLoop",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Sliding"},
        Priority = "Action"
    },
    [127475871962726] = { 
        Name = "SlideJump",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Sliding"},
        Priority = "Action"
    },
    [138155360812642] = { 
        Name = "WallrunLeft",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Wallrun"},
        Priority = "Action"
    },
    [92337880440228] = { 
        Name = "WallrunRight",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Wallrun"},
        Priority = "Action"
    },
    [129852381296210] = { 
        Name = "WallJumpLeft",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Wallrun"},
        Priority = "Action"
    },
    [95753485106236] = { 
        Name = "WallJumpRight",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"Wallrun"},
        Priority = "Action"
    },
    [115357034595493] = { 
        Name = "ForceJumpFront",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"ForceJumping"},
        Priority = "Action"
    },
    [131775451445353] = { 
        Name = "ForceJumpBack",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"ForceJumping"},
        Priority = "Action"
    },
    [96305074008289] = { 
        Name = "ForceJumpLeft",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"ForceJumping"},
        Priority = "Action"
    },
    [117046736755249] = { 
        Name = "ForceJumpRight",
        AllowedCategories = { AnimationCategory.MOVEMENT },
        RequiresWeapon = false,
        RequiresForm = false,
        RequiresState = {"ForceJumping"},
        Priority = "Action"
	},
	[85818660506522] = { 
		Name = "SaberRunArm",
		AllowedCategories = { AnimationCategory.MOVEMENT },
		RequiresWeapon = false,
		RequiresForm = false,
		RequiresState = {"Sprinting"},
		Priority = "Action"
	},
}

function MovementAnimations.GetMovementAnimationPermissions(animationId: number)
    return MovementDatabase[animationId]
end

return MovementAnimations
