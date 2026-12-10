--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

--| Modules |--
local AbilityInfo = require(ReplicatedStorage.Shared.metaData.data.abilities)
local AbilityManager = require(ReplicatedStorage.Shared.metaData.abilityData)
local ArmorInfo = require(ReplicatedStorage.Shared.metaData.data.armors)
local ArmorManager = require(ReplicatedStorage.Shared.metaData.armorData)
local DataService = require(ServerScriptService.Server.services.data.data)
local RaceData = require(ReplicatedStorage.Shared.metaData.raceData)
local RaceInfo = require(ReplicatedStorage.Shared.metaData.data.races)
local WeaponData = require(ReplicatedStorage.Shared.metaData.weaponData)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)

--| Types |--
export type CommandContext = {
	Executor: Player,
}

--| Module |--
local GrantService = {}

--| Local Functions |--
local function notify(player: Player, title: string, body: string)
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and (remotes:FindFirstChild("Notify") or remotes:FindFirstChild("GameNotification"))

	if remote and remote:IsA("RemoteEvent") then
		remote:FireClient(player, title, body)
	end
end

local function savePlayerData(player: Player)
	DataService:MarkDirty(player)
	DataService:Replicate(player)
end

local function notifyGrant(context: CommandContext, player: Player, title: string, body: string)
	notify(player, title, body)

	if context.Executor ~= player then
		notify(context.Executor, "Grant Complete", body .. " Recipient: " .. player.Name .. ".")
	end
end

local function buildRaceState(race: any, variant: number): any
	return {
		ID = race.ID,
		Name = race.Name or race.RaceName,
		Variant = variant,
		SelectedSkinColor = variant,
		SelectedHairColor = 0,
		Face = {
			Eyebrow = 0,
			Mouth = 0,
			Eyes = 0,
			Hair = 0,
			Pupil = 0,
			Socket = 0,
			SkinColor = variant,
			Variant = 0,
		},
	}
end

--| Module Functions |--
function GrantService.SplitGrantItem(grantItem: string): (string?, string?)
	local category, item = string.match(grantItem, "^([^:]+):(.+)$")
	return category and category:lower() or nil, item
end

function GrantService.GrantWeapon(
	context: CommandContext,
	player: Player,
	weaponId: string,
	slot: string?
): string
	local weapon = WeaponInfo[weaponId]
	if not weapon then
		return ("Error: Weapon '%s' does not exist."):format(weaponId)
	end

	local resolvedSlot = slot or "Primary"
	if resolvedSlot ~= "Primary" and resolvedSlot ~= "Secondary" then
		return "Error: Weapon slot must be Primary or Secondary."
	end

	local charData = DataService:GetActiveCharacterData(player)
	if not charData then
		return "Error: Player data not found."
	end

	charData.Weapons = charData.Weapons or {
		Primary = {},
		Secondary = {},
	}
	charData.Weapons[resolvedSlot] = {
		Name = weapon.Name,
		ID = weaponId,
		Equipped = false,
		Position = resolvedSlot == "Secondary" and "Left" or "Right",
	}

	local character = player.Character
	if character then
		character:SetAttribute(resolvedSlot .. "WeaponID", weaponId)
		WeaponData.LoadAllWeapons(charData.Weapons, character)
	end

	savePlayerData(player)
	notifyGrant(
		context,
		player,
		"Weapon Granted",
		("You have been given %s in your %s slot."):format(weapon.Name, resolvedSlot)
	)

	return ("Granted weapon %s to %s in %s."):format(weaponId, player.Name, resolvedSlot)
end

function GrantService.GrantAbility(
	context: CommandContext,
	player: Player,
	abilityName: string
): string
	if not AbilityInfo[abilityName] then
		return ("Error: Ability '%s' does not exist."):format(abilityName)
	end

	local charData = DataService:GetActiveCharacterData(player)
	if not charData then
		return "Error: Player data not found."
	end

	charData.Abilities = charData.Abilities or {}
	if table.find(charData.Abilities, abilityName) then
		return ("%s already has ability %s."):format(player.Name, abilityName)
	end

	table.insert(charData.Abilities, abilityName)
	AbilityManager.LoadPlayer(player)
	savePlayerData(player)
	notifyGrant(context, player, "Ability Granted", ("You have learned %s."):format(abilityName))

	if player.Parent then
		player:LoadCharacter()
	end

	return ("Granted ability %s to %s."):format(abilityName, player.Name)
end

function GrantService.GrantRace(
	context: CommandContext,
	player: Player,
	raceName: string,
	variant: number?
): string
	local race = RaceInfo.GetRace(raceName)
	if not race then
		return ("Error: Race '%s' does not exist."):format(raceName)
	end

	local variants = RaceData.GetVariants(race)
	if #variants == 0 then
		return ("Error: Race '%s' has no configured variants."):format(raceName)
	end

	local resolvedVariant = variant and math.floor(variant) or math.random(1, #variants)
	if resolvedVariant < 1 or resolvedVariant > #variants then
		return ("Error: %s variant must be between 1 and %d."):format(raceName, #variants)
	end

	local charData = DataService:GetActiveCharacterData(player)
	if not charData then
		return "Error: Player data not found."
	end

	charData.Race = buildRaceState(race, resolvedVariant)
	savePlayerData(player)
	notifyGrant(
		context,
		player,
		"Race Granted",
		("Your race is now %s, variant %d."):format(charData.Race.Name, resolvedVariant)
	)

	if player.Parent then
		player:LoadCharacter()
	end

	return ("Granted race %s variant %d to %s."):format(charData.Race.Name, resolvedVariant, player.Name)
end

function GrantService.GrantArmor(
	context: CommandContext,
	player: Player,
	armorId: string
): string
	local armor = ArmorInfo.Definitions[armorId]
	if not armor then
		return ("Error: Armor '%s' does not exist."):format(armorId)
	end

	if not ArmorManager.EquipArmorForPlayer(player, armorId) then
		return ("Error: Failed to equip armor '%s'."):format(armorId)
	end

	savePlayerData(player)
	notifyGrant(context, player, "Armor Granted", ("You have been given %s."):format(armor.Name))

	return ("Granted armor %s to %s."):format(armorId, player.Name)
end

function GrantService.Grant(
	context: CommandContext,
	player: Player,
	grantItem: string,
	option: any?
): string
	local category, item = GrantService.SplitGrantItem(grantItem)
	if not category or not item then
		return "Error: Select an autocomplete item such as weapon:LIGHTSABER."
	end

	if category == "weapon" then
		return GrantService.GrantWeapon(context, player, item, option)
	elseif category == "ability" then
		return GrantService.GrantAbility(context, player, item)
	elseif category == "race" then
		return GrantService.GrantRace(context, player, item, option)
	elseif category == "armor" then
		return GrantService.GrantArmor(context, player, item)
	end

	return ("Error: Unsupported grant category '%s'."):format(category)
end

return GrantService
