--!strict

--| Modules |--
local Util = require(script.Parent.Parent.Shared.Util)

--| Constants |--
local NPC_PROFILES = {
	"Adaptive",
	"AdaptiveDuelist",
	"Attack",
	"Dodge",
	"Parry",
	"Passive",
	"Static",
	"Trainer",
	"True",
	"TrueState",
}

local NPC_DATA_PRESETS = {
	"Order",
	"OrderKnight",
	"OrderMaster",
	"OrderSentinel",
	"PassiveDummy",
	"Shadowborn",
	"ShadowAcolyte",
	"ShadowKnight",
	"ShadowLord",
	"StaticDummy",
}

--| Local Functions |--
local function makeNamedType(values: {string}, errorMessage: string)
	return {
		Transform = function(text: string)
			local results = {}
			local search = string.lower(text)

			for _, value in ipairs(values) do
				local lower = string.lower(value)
				if string.sub(lower, 1, #search) == search or string.find(lower, search, 1, true) ~= nil then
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

--| Module |--
return function(registry)
	local profileType = makeNamedType(NPC_PROFILES, "No matching NPC profile was found.")
	local dataPresetType = makeNamedType(NPC_DATA_PRESETS, "No matching NPC data preset was found.")

	registry:RegisterType("npcProfile", profileType)
	registry:RegisterType("npcProfiles", Util.MakeListableType(profileType))
	registry:RegisterType("npcDataPreset", dataPresetType)
	registry:RegisterType("npcDataPresets", Util.MakeListableType(dataPresetType))
end
