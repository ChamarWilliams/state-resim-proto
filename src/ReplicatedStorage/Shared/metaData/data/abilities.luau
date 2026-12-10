--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ACTION_PATH = ReplicatedStorage.Shared.actionModules

local Abilities = {
	["Force Dash"] = {
		Type = "Passive",
		Category = "Dash", 
		ClientModule = ACTION_PATH.movement.dash.forceDash,
		ServerStyle = "forceDash",
		StatModifiers = {
			DashCount = 1,
		}
	},

	["Wall Run"] = {
		Type = "Passive",
		Category = "Jump",
		ClientModule = ACTION_PATH.movement.wallrun.wallrun,
		ServerStyle = "wallRun",
		IsCustomJump = true, 
	},

	["Force Jump"] = {
		Type = "Passive", 
		Category = "ForceJump",
		ClientModule = ACTION_PATH.movement.other.forceJump,
		ServerStyle = "forceJump",
		OverrideKey = Enum.KeyCode.X,
	},

	["Single Stance"] = {
		Type = "Passive",
		Category = "StanceUnlock",
		UnlockKey = "Single",
	},

	["Dual Stance"] = {
		Type = "Passive",
		Category = "StanceUnlock",
		UnlockKey = "Dual",
	},

	["Cross Stance"] = {
		Type = "Passive",
		Category = "StanceUnlock",
		UnlockKey = "Cross",
	},

	["Double Blade Stance"] = {
		Type = "Passive",
		Category = "StanceUnlock",
		UnlockKey = "DoubleBlade",
	},

	["Two Handed Stance"] = {
		Type = "Passive",
		Category = "StanceUnlock",
		UnlockKey = "TwoHanded",
	},

	["Stance Swap"] = {
		Type = "Passive",
		Category = "StanceSwapUnlock",
		UnlockKey = "CanSwapStance",
		Hidden = true,
		Unobtainable = true,
	},

	["Trained Carry"] = {
		Type = "Passive",
		Category = "CarryActionBypass",
		Hidden = true,
	},

	["Force Push"] = {
		Type = "Active",
		Category = "Ability",
	},

	["Vanguard"] = {
		Type = "Combat",
		Category = "SaberForm",
	}
}

return Abilities
