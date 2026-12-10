--!strict

--| Services |--
local Players = game:GetService("Players")

--| Tables |--
local UIRegistry = {}

--| Types |--
export type Registry = {
	PlayerGui: PlayerGui,
	FindPrimaryUI: (self: Registry, timeout: number?) -> ScreenGui?,
	FindMenuUI: (self: Registry, timeout: number?) -> ScreenGui?,
	FindSystem: (self: Registry, timeout: number?) -> Instance?,
	FindSystemFrame: (self: Registry, timeout: number?) -> Frame?,
	FindDescendant: (self: Registry, root: Instance?, name: string, className: string?) -> Instance?,
}

--| Local Functions |--
local function waitForChildOfClass(parent: Instance, name: string, className: string, timeout: number?): Instance?
	local child = parent:FindFirstChild(name)
	if child and child.ClassName == className then
		return child
	end

	child = parent:WaitForChild(name, timeout or 0)
	if child and child.ClassName == className then
		return child
	end

	return nil
end

local function findDescendant(root: Instance?, name: string, className: string?): Instance?
	if not root then
		return nil
	end

	local direct = root:FindFirstChild(name)
	if direct and (not className or direct.ClassName == className) then
		return direct
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant.Name == name and (not className or descendant.ClassName == className) then
			return descendant
		end
	end

	return nil
end

--| Module Functions |--
function UIRegistry.new(playerGui: PlayerGui?): Registry
	local resolvedGui = playerGui or Players.LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local registry = {} :: any
	registry.PlayerGui = resolvedGui

	function registry:FindPrimaryUI(timeout: number?): ScreenGui?
		return waitForChildOfClass(self.PlayerGui, "PrimaryUI", "ScreenGui", timeout) :: ScreenGui?
	end

	function registry:FindMenuUI(timeout: number?): ScreenGui?
		return waitForChildOfClass(self.PlayerGui, "MenuUI", "ScreenGui", timeout) :: ScreenGui?
	end

	function registry:FindSystem(timeout: number?): Instance?
		local primaryUI = self:FindPrimaryUI(timeout)
		if not primaryUI then
			return nil
		end

		return primaryUI:FindFirstChild("System") or primaryUI:WaitForChild("System", timeout or 0)
	end

	function registry:FindSystemFrame(timeout: number?): Frame?
		local system = self:FindSystem(timeout)
		if not system then
			return nil
		end

		if system:IsA("Frame") then
			return system
		end

		local frame = system:FindFirstChild("Frame") or system:WaitForChild("Frame", timeout or 0)
		return if frame and frame:IsA("Frame") then frame else nil
	end

	function registry:FindDescendant(root: Instance?, name: string, className: string?): Instance?
		return findDescendant(root, name, className)
	end

	return registry
end

return UIRegistry
