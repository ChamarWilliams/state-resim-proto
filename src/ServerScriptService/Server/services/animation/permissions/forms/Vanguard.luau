--!strict

local VanguardAnimations = {}

local AnimationCategory = {
    FORM = "Form"
}

local VanguardDatabase = {
    [138706922117067] = { 
        Name = "EquipBack",
        AllowedCategories = { AnimationCategory.FORM },
        RequiresWeapon = false,
        RequiresForm = "Vanguard",
        RequiresState = {},
        Priority = "Action"
    },
    [140705069671763] = { 
        Name = "EquipSide",
        AllowedCategories = { AnimationCategory.FORM },
        RequiresWeapon = false,
        RequiresForm = "Vanguard",
        RequiresState = {},
        Priority = "Action"
    },
    [137719298972113] = { 
        Name = "Ignite",
        AllowedCategories = { AnimationCategory.FORM },
        RequiresWeapon = false,
        RequiresForm = "Vanguard",
        RequiresState = {},
        Priority = "Action"
    },
    [14687072738] = { 
        Name = "Idle",
        AllowedCategories = { AnimationCategory.FORM },
        RequiresWeapon = false,
        RequiresForm = "Vanguard",
        RequiresState = {},
        Priority = "Action"
    },
    [78606582451404] = { 
        Name = "SaberWalk",
        AllowedCategories = { AnimationCategory.FORM },
        RequiresWeapon = false,
        RequiresForm = "Vanguard",
        RequiresState = {},
        Priority = "Action"
    },
}

function VanguardAnimations.GetFormAnimationPermissions(animationId: number)
    return VanguardDatabase[animationId]
end

return VanguardAnimations
