--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local AbilityInfo = require(ReplicatedStorage.Shared.metaData.data.abilities)
local ArmorInfo = require(ReplicatedStorage.Shared.metaData.data.armors)
local RaceInfo = require(ReplicatedStorage.Shared.metaData.data.races)
local Util = require(script.Parent.Parent.Shared.Util)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)

--| Local Functions |--
local function buildGrantItems(): {string}
	local items = {}

	for weaponId in pairs(WeaponInfo) do
		table.insert(items, "weapon:" .. weaponId)
	end

	for abilityName in pairs(AbilityInfo) do
		table.insert(items, "ability:" .. abilityName)
	end

	for _, race in ipairs(RaceInfo.List) do
		local raceName = race.Name or race.RaceName
		if raceName then
			table.insert(items, "race:" .. raceName)
		end
	end

	for armorId in pairs(ArmorInfo.Definitions) do
		table.insert(items, "armor:" .. armorId)
	end

	table.sort(items, function(a, b)
		return a:lower() < b:lower()
	end)

	return items
end

local function matchesSearch(item: string, search: string): boolean
	if search == "" then
		return true
	end

	local lowerItem = item:lower()
	local separator = string.find(lowerItem, ":", 1, true)
	local itemName = separator and string.sub(lowerItem, separator + 1) or lowerItem

	return string.sub(lowerItem, 1, #search) == search
		or string.sub(itemName, 1, #search) == search
		or string.find(itemName, search, 1, true) ~= nil
end

local function makeNamedType(values: {string}, errorMessage: string)
	return {
		Transform = function(text: string)
			local results = {}
			local search = text:lower()

			for _, value in ipairs(values) do
				local lowerValue = value:lower()
				if string.sub(lowerValue, 1, #search) == search
					or string.find(lowerValue, search, 1, true) ~= nil then
					table.insert(results, value)
				end
			end

			return results
		end,

		Validate = function(results: {string})
			return #results > 0, errorMessage
		end,

		Autocomplete = function(results: {string})
			return results
		end,

		Parse = function(results: {string})
			return results[1]
		end,
	}
end

local function getWeaponIds(): {string}
	local values = {}
	for weaponId in pairs(WeaponInfo) do
		table.insert(values, weaponId)
	end
	table.sort(values)
	return values
end

local function getArmorIds(): {string}
	local values = {}
	for armorId in pairs(ArmorInfo.Definitions) do
		table.insert(values, armorId)
	end
	table.sort(values)
	return values
end

local function getRaceNames(): {string}
	return RaceInfo.GetAllRaceNames()
end

local grantItemType = {
	Transform = function(text: string)
		local results = {}
		local search = text:lower()

		for _, item in ipairs(buildGrantItems()) do
			if matchesSearch(item, search) then
				table.insert(results, item)
			end
		end

		return results
	end,

	Validate = function(items: {string})
		return #items > 0, "No matching weapon, ability, race, or armor was found."
	end,

	Autocomplete = function(items: {string})
		return items
	end,

	Parse = function(items: {string})
		return items[1]
	end,
}

--| Module |--
return function(registry)
	registry:RegisterType("grantItem", grantItemType)
	registry:RegisterType("grantItems", Util.MakeListableType(grantItemType))
	registry:RegisterType("weaponId", makeNamedType(getWeaponIds(), "No matching weapon was found."))
	registry:RegisterType("armorId", makeNamedType(getArmorIds(), "No matching armor was found."))
	registry:RegisterType("raceName", makeNamedType(getRaceNames(), "No matching race was found."))
end
