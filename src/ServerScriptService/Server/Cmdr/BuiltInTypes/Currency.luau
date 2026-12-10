--!strict

--| Modules |--
local Util = require(script.Parent.Parent.Shared.Util)

--| Constants |--
local CURRENCY_NAMES = {"Credits"}
local CURRENCY_OPERATIONS = {"set", "add", "subtract", "multiply", "mult"}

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
	local currencyNameType = makeNamedType(CURRENCY_NAMES, "Currency must be Credits.")
	local currencyOperationType = makeNamedType(CURRENCY_OPERATIONS, "Operation must be set, add, subtract, multiply, or mult.")

	registry:RegisterType("currencyName", currencyNameType)
	registry:RegisterType("currencyNames", Util.MakeListableType(currencyNameType))
	registry:RegisterType("currencyOperation", currencyOperationType)
end
