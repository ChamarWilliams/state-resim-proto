--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local ArmorManager = require(ReplicatedStorage.Shared.metaData.armorData)
local RaceManager = require(ReplicatedStorage.Shared.metaData.raceData)
local AbilityProfiles = require(ReplicatedStorage.Shared.metaData.data.abilities)

--| Tables |--
local StatResolver = {}

--| Types |--
export type StatTable = {[string]: number}
export type CategoryTable = {[string]: StatTable}

--| Constants |--
local STAT_ALIASES = {
	MaxHealth = "Health",
	ForceCapacity = "Force",
	MaxPosture = "Posture",
	MaxHunger = "Hunger",
	MaxThirst = "Thirst",
	MaxDashCount = "DashCount",
}

local MULTIPLIER_STATS = {
	ColdResistance = true,
	Force = true,
	ForceRegeneration = true,
	HeatResistance = true,
	Speed = true,
}

local DEFAULT_PASSIVE_STATS = {
	Posture = 50,
	HealthRegenRate = 1,
	PostureRegenRate = 1,
}

--| Local Functions |--
local function normalizeKey(key: string): string
	return STAT_ALIASES[key] or key
end

local function sortedKeys(source: {[string]: any}): {string}
	local keys = {}
	for key in pairs(source) do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

--| Module Functions |--
function StatResolver.NormalizeStats(source: any): StatTable
	local normalized: StatTable = {}
	if typeof(source) ~= "table" then
		return normalized
	end

	for key, value in pairs(source) do
		if typeof(key) == "string" and typeof(value) == "number" then
			local cleanKey = normalizeKey(key)
			normalized[cleanKey] = (normalized[cleanKey] or 0) + value
		end
	end

	return normalized
end

function StatResolver.GetArmorStats(equipment: any): StatTable
	return StatResolver.NormalizeStats(ArmorManager.GetEquippedStats(equipment))
end

function StatResolver.GetRaceStats(raceData: any): StatTable
	return StatResolver.NormalizeStats(RaceManager.GetRaceStats(raceData))
end

function StatResolver.GetPassiveStats(): StatTable
	return StatResolver.NormalizeStats(DEFAULT_PASSIVE_STATS)
end

function StatResolver.GetAbilityStats(abilities: any): StatTable
	local stats: StatTable = {}
	if typeof(abilities) ~= "table" then
		return stats
	end

	for _, abilityName in pairs(abilities) do
		local profile = AbilityProfiles[abilityName]
		local modifiers = profile and profile.StatModifiers
		if typeof(modifiers) == "table" then
			for statName, value in pairs(modifiers) do
				if typeof(statName) == "string" and typeof(value) == "number" then
					stats[statName] = (stats[statName] or 0) + value
				end
			end
		end
	end

	return StatResolver.NormalizeStats(stats)
end

function StatResolver.BuildCategories(characterData: any): CategoryTable
	local categories: CategoryTable = {}
	if typeof(characterData) ~= "table" then
		return categories
	end

	local armorStats = StatResolver.GetArmorStats(characterData.Equipment)
	if next(armorStats) then
		categories.Armor = armorStats
	end

	local raceStats = StatResolver.GetRaceStats(characterData.Race)
	if next(raceStats) then
		categories.Race = raceStats
	end

	local abilityStats = StatResolver.GetAbilityStats(characterData.Abilities)
	if next(abilityStats) then
		categories.Abilities = abilityStats
	end

	categories.Passive = StatResolver.GetPassiveStats()
	return categories
end

function StatResolver.CalculateFinal(baseStats: any, categories: CategoryTable?): StatTable
	local base = StatResolver.NormalizeStats(baseStats)
	local final: StatTable = {}
	local multiplierBonuses: StatTable = {}

	for _, key in ipairs(sortedKeys(base)) do
		final[key] = base[key]
	end

	if categories then
		for _, categoryName in ipairs(sortedKeys(categories)) do
			local category = categories[categoryName]
			for _, statName in ipairs(sortedKeys(category)) do
				local value = category[statName]
				if MULTIPLIER_STATS[statName] then
					multiplierBonuses[statName] = (multiplierBonuses[statName] or 0) + value
				else
					final[statName] = (final[statName] or 0) + value
				end
			end
		end
	end

	for statName, totalBonus in pairs(multiplierBonuses) do
		local baseValue = base[statName] or 0
		final[statName] = baseValue * (1 + totalBonus)
	end

	return final
end

return StatResolver
