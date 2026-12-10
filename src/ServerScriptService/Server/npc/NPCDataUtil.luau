--!strict

local NPCDataUtil = {}

function NPCDataUtil.DeepClone(value)
	if type(value) ~= "table" then
		return value
	end

	local cloned = {}
	for k, v in pairs(value) do
		cloned[k] = NPCDataUtil.DeepClone(v)
	end
	return cloned
end

function NPCDataUtil.DeepMerge(base, overrides)
	local result = NPCDataUtil.DeepClone(base)

	if type(overrides) ~= "table" then
		return result
	end

	for k, v in pairs(overrides) do
		if type(v) == "table" and type(result[k]) == "table" then
			result[k] = NPCDataUtil.DeepMerge(result[k], v)
		else
			result[k] = NPCDataUtil.DeepClone(v)
		end
	end

	return result
end

return NPCDataUtil