--!strict

--| Services |--
local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

--| Module |--
local AnimationWarmup = {}

--| Variables |--
local warmedAnimators: {[Animator]: boolean} = setmetatable({}, { __mode = "k" }) :: any
local cachedAnimations: {Animation}? = nil
local didPreloadDefaultAnimations = false

--| Local Functions |--
local function collectFrom(root: Instance?, output: {Animation}, seen: {[string]: boolean})
	if not root then
		return
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("Animation") then
			local id = descendant.AnimationId
			if id ~= "" and not seen[id] then
				seen[id] = true
				table.insert(output, descendant)
			end
		end
	end
end

local function getDefaultRoots(): {Instance}
	local roots = {}
	local animations = ReplicatedStorage:FindFirstChild("Animations")
	if animations then
		table.insert(roots, animations)
	end
	return roots
end

--| Module Functions |--
function AnimationWarmup.CollectAnimations(roots: {Instance}?): {Animation}
	local animations = {}
	local seen = {}

	for _, root in ipairs(roots or getDefaultRoots()) do
		collectFrom(root, animations, seen)
	end

	return animations
end

function AnimationWarmup.GetCachedAnimations(): {Animation}
	if not cachedAnimations then
		cachedAnimations = AnimationWarmup.CollectAnimations()
	end
	return cachedAnimations
end

function AnimationWarmup.PreloadAnimations(animations: {Animation}?, label: string?): boolean
	local list = animations or AnimationWarmup.GetCachedAnimations()
	if #list == 0 then
		return true
	end
	if not animations and didPreloadDefaultAnimations then
		return true
	end

	local ok, err = pcall(function()
		ContentProvider:PreloadAsync(list)
	end)
	if not ok then
		warn(("[AnimationWarmup] %s preload failed: %s"):format(label or "Animation", tostring(err)))
	elseif not animations then
		didPreloadDefaultAnimations = true
	end
	return ok
end

function AnimationWarmup.WarmAnimator(animator: Animator?, animations: {Animation}?, label: string?): boolean
	if not animator then
		return false
	end
	if warmedAnimators[animator] then
		return true
	end

	warmedAnimators[animator] = true
	local ok = AnimationWarmup.PreloadAnimations(animations, label)
	if ok and label and GameConfig.Framework.Network.Debug.AnimationWarmup == true then
		print(("[AnimationWarmup] Preloaded animations for %s"):format(label))
	end
	return ok
end

function AnimationWarmup.WarmCharacter(character: Model?, label: string?): boolean
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and (humanoid:FindFirstChild("ClientAnimator") or humanoid:FindFirstChildOfClass("Animator"))
	return AnimationWarmup.WarmAnimator(animator :: Animator?, nil, label or (character and character.Name))
end

return AnimationWarmup
