--!strict

--| Services |--
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

--| Modules |--
local NPCProfiles = require(ServerScriptService.Server.npc.NPCProfiles)
local NPCConfig = require(ServerScriptService.Server.npc.NPCConfig)

--| Module |--
local NPCBootstrap = {}

--| Variables |--
local initialized = false
local initializedModels: {[Model]: boolean} = {}

--| Local Functions |--
local function resolveProfile(profileName: any)
	local requested = tostring(profileName or "Passive")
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

local function initNPC(model: Model)
	if initializedModels[model] then return end

	local profileName, profileModule = resolveProfile(model:GetAttribute("NPCProfile") or "Passive")
	if not profileModule then
		warn(("NPC profile '%s' not found for %s"):format(profileName, model.Name))
		return
	end

	initializedModels[model] = true
	local combatProfile = profileName == "Attack"
		or profileName == "Parry"
		or profileName == "Trainer"
		or profileName == "True"
		or profileName == "TrueState"
		or profileName == "Adaptive"
		or profileName == "AdaptiveDuelist"
	local config = NPCConfig.Resolve({
		Name = model.Name,
		Form = model:GetAttribute("Form") or "Vanguard",
		DashType = model:GetAttribute("DashType") or "NormalDash",
		ForceAbilities = {},
		DataPreset = model:GetAttribute("DataPreset") or (combatProfile and "Order" or nil),
	})
	local ok, err = pcall(function()
		local npc = profileModule.new(model, config)
		npc:Start()
	end)
	if not ok then
		initializedModels[model] = nil
		warn(("[NPCBootstrap] Failed to initialize %s: %s"):format(model:GetFullName(), tostring(err)))
	end
end

--| Module Functions |--
function NPCBootstrap.Init()
	if initialized then return end
	initialized = true

	local npcFolder = Workspace:FindFirstChild("NPCs")
	if not npcFolder then
		npcFolder = Instance.new("Folder")
		npcFolder.Name = "NPCs"
		npcFolder.Parent = Workspace
	end

	for _, child in ipairs(npcFolder:GetChildren()) do
		if child:IsA("Model") and child:FindFirstChildOfClass("Humanoid") then
			task.defer(initNPC, child)
		end
	end

	npcFolder.ChildAdded:Connect(function(child)
		if not child:IsA("Model") then return end
		task.defer(function()
			if child:FindFirstChildOfClass("Humanoid") then
				initNPC(child)
			end
		end)
	end)
end

return NPCBootstrap
