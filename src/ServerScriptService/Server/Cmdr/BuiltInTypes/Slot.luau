--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Util = require(script.Parent.Parent.Shared.Util)

local slotType = {
	Transform = function(text: string)
		local results = {}
		local lower = text:lower()
		for _, slot in ipairs({"Primary", "Secondary"}) do
			if slot:lower():sub(1, #lower) == lower then
				table.insert(results, slot)
			end
		end
		return results
	end,

	Validate = function(slots: {string})
		return #slots > 0, "Slot must be 'Primary' or 'Secondary'."
	end,

	Autocomplete = function(slots: {string})
		return slots
	end,

	Parse = function(slots: {string})
		return slots[1]
	end,
}

return function(registry)
	registry:RegisterType("slot", slotType)
	registry:RegisterType("slots", Util.MakeListableType(slotType))
end