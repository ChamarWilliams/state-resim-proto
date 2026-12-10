local AnimStack = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CharacterOverrides = setmetatable({}, { __mode = "k" })

local DEFAULTS = {
	idle = "rbxassetid://140274267083281",
	walk = "rbxassetid://14769651830",
	run = "rbxassetid://14769651830",
}

local function getAnimationId(name: string, fallback: string): string
	local animations = ReplicatedStorage:FindFirstChild("Animations")
	local animation = animations and animations:FindFirstChild(name)
	if animation and animation:IsA("Animation") and animation.AnimationId ~= "" then
		return animation.AnimationId
	end
	return fallback
end

local function getDefaults()
	return {
		idle = getAnimationId("IdleAnim", DEFAULTS.idle),
		walk = getAnimationId("WalkAnim", DEFAULTS.walk),
		run = getAnimationId("RunAnim", DEFAULTS.run),
	}
end

local function getOverrides(character: Model)
	local overrides = CharacterOverrides[character]
	if not overrides then
		overrides = {}
		CharacterOverrides[character] = overrides

		character.AncestryChanged:Connect(function(_, parent)
			if not parent then
				CharacterOverrides[character] = nil
			end
		end)
	end
	return overrides
end

function AnimStack.Update(character: Model)
	local animate = character:FindFirstChild("Animate")
	if not animate then return end

	local currentWinner = nil
	local highestPriority = -1
	local activeOverrides = getOverrides(character)

	for _, data in pairs(activeOverrides) do
		if data.Priority > highestPriority then
			highestPriority = data.Priority
			currentWinner = data
		end
	end

	local target = currentWinner or getDefaults()

	for name, id in pairs(target) do
		if name == "Priority" then continue end
		local folder = animate:FindFirstChild(name)
		if folder then
			local animObj = folder:FindFirstChildWhichIsA("Animation")
			if animObj and typeof(id) == "string" and id ~= "" and animObj.AnimationId ~= id then
				animObj.AnimationId = id
			end
		end
	end
end

function AnimStack.Push(character: Model, key: string, data)
	local activeOverrides = getOverrides(character)
	activeOverrides[key] = data
	AnimStack.Update(character)
end

function AnimStack.Pop(character: Model, key: string)
	local activeOverrides = getOverrides(character)
	activeOverrides[key] = nil
	AnimStack.Update(character)
end

return AnimStack
