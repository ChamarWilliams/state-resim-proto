--!strict
local AnimationSetHelper = {}

export type AnimationInput = Animation | string

local VALID_STATES = {
	Idle = true,
	Walk = true,
	Run = true,
	Jump = true,
	Fall = true,
	Climb = true,
}

local DEFAULTS = {
	Idle = "rbxassetid://140274267083281",
	Walk = "rbxassetid://14769651830",
	Run = "rbxassetid://14769651830",
	Jump = "rbxassetid://13664111518",
	Fall = "rbxassetid://13664107348",
	Climb = "rbxassetid://180436334",
}

local CharacterStacks: {[Model]: {[string]: {Priority: number, [string]: string}}} = {}

local function normalizeAnimationId(value: any): string?
	if typeof(value) == "Instance" and value:IsA("Animation") then
		value = value.AnimationId
	end
	if typeof(value) ~= "string" then return nil end
	if string.find(value, "rbxassetid://", 1, true) then return value end

	local id = string.match(value, "%d+")
	return id and ("rbxassetid://" .. id) or nil
end

function AnimationSetHelper:PushSet(character: Model, key: string, priority: number, animations: {[string]: AnimationInput})
	if not CharacterStacks[character] then
		CharacterStacks[character] = {}

		character.AncestryChanged:Connect(function(_, parent)
			if not parent then CharacterStacks[character] = nil end
		end)
	end

	local normalizedAnims = { Priority = priority }
	for state, anim in pairs(animations) do
		if VALID_STATES[state] then
			normalizedAnims[state] = normalizeAnimationId(anim)
		end
	end

	CharacterStacks[character][key] = normalizedAnims
end

function AnimationSetHelper:PopSet(character: Model, key: string)
	local stack = CharacterStacks[character]
	if stack then
		stack[key] = nil
	end
end

function AnimationSetHelper:Resolve(character: Model, stateName: string): string
	local stack = CharacterStacks[character]
	if not stack then return DEFAULTS[stateName] end

	local bestId = DEFAULTS[stateName]
	local highestPrio = -1

	for _, data in pairs(stack) do
		if data.Priority > highestPrio and data[stateName] then
			highestPrio = data.Priority
			bestId = data[stateName]
		end
	end

	return bestId
end

return AnimationSetHelper