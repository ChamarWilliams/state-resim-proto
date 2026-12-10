local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DataStore = require(script.Parent.Parent.Parent.data.data)

local AnimationPermissions = {
	AnimationCategory = {
		MOVEMENT = "Movement",
		IDLE = "Idle", 
		COMBAT = "Combat",
		EMOTE = "Emote",
		ENVIRONMENT = "Environment",
		FORM = "Form"
	}
}

local RegistryModules = {}
local FormsDirectory = script.Parent.forms
local FormModules = {} 

local function InitializeRegistry()
	for _, module in ipairs(script:GetChildren()) do
		if module:IsA("ModuleScript") and module.Name ~= "forms" then
			RegistryModules[module.Name] = require(module)
		end
	end
end

InitializeRegistry()

local function ExtractAnimId(animId)
	if typeof(animId) == "string" then
		local num = string.match(animId, "%d+")
		return tonumber(num) or 0
	end
	return 0
end

local function GetPlayerWeaponInfo(player)
	local profile = DataStore:GetActiveCharacterData(player)
	if not profile or not profile.Weapons then return nil end

	local character = player.Character
	local equippedSlot = character and character:GetAttribute("EquippedWeaponSlot")
	if equippedSlot ~= "Primary" and equippedSlot ~= "Secondary" then
		return nil
	end

	local slot = profile.Weapons[equippedSlot]
	if slot and slot.Name and slot.Name ~= "None" then
		local weaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
		for _, weaponData in pairs(weaponInfo) do
			if weaponData.Name == slot.Name then
				return weaponData
			end
		end
	end

	return nil
end

local function GetPlayerActiveForm(player)
	local profile = DataStore:GetActiveCharacterData(player)
	if not profile or not profile.Cosmetics then return nil end

	return profile.Cosmetics.SaberForm
end

function AnimationPermissions.GetAnimationPermissions(player, animationId)
	local activeForm = GetPlayerActiveForm(player)
	if activeForm then
		if not FormModules[activeForm] then
			local module = FormsDirectory:FindFirstChild(activeForm)
			if module then FormModules[activeForm] = require(module) end
		end

		local form = FormModules[activeForm]
		if form and form.GetPermissions then
			local formPerm = form.GetPermissions(animationId)
			if formPerm then return formPerm end
		end
	end

	for _, module in pairs(RegistryModules) do
		local perm = module.GetPermissions(animationId)
		if perm then return perm end
	end

	return nil
end

function AnimationPermissions.ValidateAnimation(player, animData, isServerAuthorized)
	local character = player.Character
	if not character then return false end

	local numericId = ExtractAnimId(animData.AnimationId)
	local permissions = AnimationPermissions.GetAnimationPermissions(player, numericId)

	if not permissions then
		warn("[Animation] Validation failed: ID not in Registry", numericId)
		return false
	end

	if not isServerAuthorized then
		warn("[Animation] Security Block: Client-initiated request denied for Critical animation.")
		return false
	end

	if permissions.RequiresWeapon then
		local weaponInfo = GetPlayerWeaponInfo(player)
		if not weaponInfo then return false end

		if permissions.RequiresForm and not weaponInfo.FormCompatible then
			return false
		end
	end

	if permissions.RequiresForm then
		local playerActiveForm = GetPlayerActiveForm(player)
		if playerActiveForm ~= permissions.RequiresForm then
			return false
		end
	end

	return true
end

function AnimationPermissions.TryBroadcast(player, animData, broadcastFunction)
	local success = AnimationPermissions.ValidateAnimation(player, animData, true)

	if success then
		if broadcastFunction then
			broadcastFunction(player, animData)
		end
		return true
	end

	return false
end

function AnimationPermissions.RequestFormAnimation(player, animData, broadcastFunction)
	animData.Category = AnimationPermissions.AnimationCategory.FORM
	return AnimationPermissions.TryBroadcast(player, animData, broadcastFunction)
end

return AnimationPermissions
