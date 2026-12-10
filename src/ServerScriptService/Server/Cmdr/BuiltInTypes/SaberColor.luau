--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Util = require(script.Parent.Parent.Shared.Util)
local SaberColorInfo = require(ReplicatedStorage.Shared.metaData.data.sabercolor)

local function GetSaberColorList()
	local list = {}
	for id in pairs(SaberColorInfo) do
		table.insert(list, id)
	end
	return list
end

local saberColorType = {
	Transform = function(text: string)
		local results = {}
		local lower = text:lower()
		for _, id in ipairs(GetSaberColorList()) do
			if id:lower():sub(1, #lower) == lower then
				table.insert(results, id)
			end
		end
		return results
	end,

	Validate = function(colors: {string})
		return #colors > 0, "No saber color with that name could be found."
	end,

	Autocomplete = function(colors: {string})
		return colors
	end,

	Parse = function(colors: {string})
		return colors[1]
	end,
}

return function(registry)
	registry:RegisterType("saberColor", saberColorType)
	registry:RegisterType("saberColors", Util.MakeListableType(saberColorType))
end