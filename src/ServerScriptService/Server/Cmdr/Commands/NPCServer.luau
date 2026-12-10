--!strict
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local NPCProfiles = require(ServerScriptService.Server.npc.NPCProfiles)
local NPCConfig = require(ServerScriptService.Server.npc.NPCConfig)
local NPCDataPresets = require(ServerScriptService.Server.npc.NPCDataPresets)

local COMBAT_PROFILES = {
	Adaptive = true,
	AdaptiveDuelist = true,
	Attack = true,
	Parry = true,
	Trainer = true,
	True = true,
	["true"] = true,
	TRUE = true,
	Truth = true,
	["truth"] = true,
	TrueState = true,
}

local function resolveProfile(profileName: string?): (string, any?)
	local requested = profileName or "Adaptive"
	local exact = NPCProfiles[requested]
	if exact then
		return requested, exact
	end

	local trimmed = string.match(requested, "^%s*(.-)%s*$") or requested
	exact = NPCProfiles[trimmed]
	if exact then
		return trimmed, exact
	end

	local normalized = string.lower(trimmed)
	for registeredName, profileModule in pairs(NPCProfiles) do
		if string.lower(tostring(registeredName)) == normalized then
			return tostring(registeredName), profileModule
		end
	end

	return requested, nil
end

return function(context, profileName: string?, dataPreset: string?, amount: number?)
	local executor = context.Executor
	if not executor then
		return "Error: No executor found."
	end

	local character = executor.Character
	if not character then
		return "Error: Your character is not loaded."
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return "Error: Your HumanoidRootPart was not found."
	end

	local aliveFolder = Workspace:FindFirstChild("Alive")
	if not aliveFolder then
		return "Error: Workspace.Alive folder not found."
	end

	local assetsFolder = ServerStorage:FindFirstChild("Assets")
	if not assetsFolder then
		return "Error: ServerStorage.Assets folder not found."
	end

	local template = assetsFolder:FindFirstChild("NPC")
	if not template or not template:IsA("Model") then
		return "Error: NPC model 'NPC' not found in ServerStorage.Assets."
	end

	local resolvedProfileName, profileModule = resolveProfile(profileName)
	if not profileModule then
		return ("Error: NPC profile '%s' not found."):format(resolvedProfileName)
	end

	local combatProfile = COMBAT_PROFILES[resolvedProfileName] == true
	local resolvedDataPreset = dataPreset or (combatProfile and "Order" or "PassiveDummy")
	if not NPCDataPresets[resolvedDataPreset] then
		return ("Error: NPC data preset '%s' not found."):format(resolvedDataPreset)
	end

	local spawnAmount = math.max(1, math.floor(amount or 1))
	local spawned = 0

	for i = 1, spawnAmount do
		local model = template:Clone()
		model.Name = resolvedProfileName .. "_" .. resolvedDataPreset .. "_" .. i

		local row = math.floor((i - 1) / 3)
		local col = (i - 1) % 3
		local xOffset = (col - 1) * 5
		local zOffset = -8 - (row * 6)

		local spawnCFrame = root.CFrame * CFrame.new(xOffset, 0, zOffset)
		model:PivotTo(spawnCFrame)
		model.Parent = aliveFolder

		local rawConfig = {
			Name = model.Name,
			Form = "Vanguard",
			DashType = "NormalDash",
			ForceAbilities = {},
			DataPreset = resolvedDataPreset,
		}

		local config = NPCConfig.Resolve(rawConfig)
		local npc = profileModule.new(model, config)
		npc:Start()
		spawned += 1
	end

	return ("Spawned %d NPC(s) using profile '%s' with data preset '%s'."):format(
		spawned,
		resolvedProfileName,
		resolvedDataPreset
	)
end
