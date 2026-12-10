--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

export type NPCConfig = {
	Name: string?,
	Form: string?,
	DashType: string?,
	ForceAbilities: {string}?,
	ReactionTime: number?,
	MaxHealth: number?,
	DamageMultiplier: number?,
	DefenseMultiplier: number?,
	PhaseThresholds: {number}?,
	TurnSpeed: number?,

	DataPreset: string?,
	DataOverrides: {[string]: any}?,
}

local DEFAULT_CONFIG: NPCConfig = table.clone(GameConfig.NPC.DefaultConfig)

local NPCConfig = {}

function NPCConfig.Resolve(raw)
	local config = table.clone(DEFAULT_CONFIG)

	if raw then
		for k,v in pairs(raw) do
			config[k] = v
		end
	end

	return config
end

return NPCConfig
