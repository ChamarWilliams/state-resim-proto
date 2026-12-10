--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local AbilityProfiles = require(ReplicatedStorage.Shared.metaData.data.abilities)
local DataService = require(ServerScriptService.Server.services.data.data)
local StatsService = require(ServerScriptService.Server.services.stats.stats)

--| Tables |--
local AbilityManager = {}
local PlayerStyles = {}
local PlayerActives = {}
local PlayerCombat = {}

--| Module Functions |--
function AbilityManager.LoadPlayer(player: Player)
	local characterData = DataService:GetActiveCharacterData(player)
	if not characterData then
		return
	end

	local character = player.Character
	if character then
		character:SetAttribute("CarryDoesNotUseAction", false)
	end

	PlayerStyles[player] = {}
	PlayerActives[player] = {}
	PlayerCombat[player] = {}

	local combinedStats: {[string]: number} = {}
	for _, abilityName in pairs(characterData.Abilities or {}) do
		local profile = AbilityProfiles[abilityName]
		if not profile then
			continue
		end

		if profile.StatModifiers then
			for stat, value in pairs(profile.StatModifiers) do
				combinedStats[stat] = (combinedStats[stat] or 0) + value
			end
		end

		if profile.Type == "Passive" then
			PlayerStyles[player][profile.Category] = profile.ServerStyle
			if profile.Category == "CarryActionBypass" and character then
				character:SetAttribute("CarryDoesNotUseAction", true)
			end
		elseif profile.Type == "Active" then
			PlayerActives[player][profile.Category] = profile.ServerStyle
		elseif profile.Type == "Combat" then
			PlayerCombat[player][profile.Category] = profile.ServerStyle
		end
	end

	StatsService.RemoveCategory(player, "Abilities")
	if next(combinedStats) then
		StatsService.SetCategory(player, "Abilities", combinedStats)
	end
end

function AbilityManager.Cleanup(player: Player)
	PlayerStyles[player] = nil
	PlayerActives[player] = nil
	PlayerCombat[player] = nil

	local character = player.Character
	if character then
		character:SetAttribute("CarryDoesNotUseAction", false)
	end
end

function AbilityManager.GetMovementStyle(player: Player, category: string)
	local styles = PlayerStyles[player]
	return (styles and styles[category]) or ("base" .. category)
end

function AbilityManager.GetCombatStyle(player: Player, category: string)
	local styles = PlayerCombat[player]
	return (styles and styles[category]) or "baseCombat"
end

function AbilityManager.GetActiveAbility(player: Player, slot: string)
	local actives = PlayerActives[player]
	return actives and actives[slot]
end

return AbilityManager
