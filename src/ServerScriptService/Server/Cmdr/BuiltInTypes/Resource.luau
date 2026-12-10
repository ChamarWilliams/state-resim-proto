--!strict

--| Modules |--
local Util = require(script.Parent.Parent.Shared.Util)

--| Constants |--
local RESOURCE_NAMES = {"Health", "Force", "Hunger", "Thirst", "Posture"}
local RESOURCE_OPERATIONS = {"set", "add", "multiply", "mult"}

--| Local Functions |--
local function makeNamedType(values: {string}, errorMessage: string)
	return {
		Transform = function(text: string)
			local results = {}
			local search = string.lower(text)

			for _, value in ipairs(values) do
				local lower = string.lower(value)
				if string.sub(lower, 1, #search) == search then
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
	local resourceNameType = makeNamedType(RESOURCE_NAMES, "Resource must be Health, Force, Hunger, Thirst, or Posture.")
	local resourceOperationType = makeNamedType(RESOURCE_OPERATIONS, "Operation must be set, add, multiply, or mult.")

	registry:RegisterType("resourceName", resourceNameType)
	registry:RegisterType("resourceNames", Util.MakeListableType(resourceNameType))
	registry:RegisterType("resourceOperation", resourceOperationType)
end
