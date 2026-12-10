--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local Network = require(Players.LocalPlayer.PlayerScripts.Client.services.NetworkService.client)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)

local Dual = {}

local FORCE_AUTO_IGNITE = true

local function changeCoreAnim(character, name, animObj)
	if character and character:FindFirstChild("Animate") then
		local Animate = character.Animate
		local animFolder = Animate:FindFirstChild(name)
		if animFolder then
			local currentAnim = animFolder:FindFirstChildWhichIsA("Animation")
			if currentAnim then currentAnim:Destroy() end
			
			if animObj then
				local newAnim = animObj:Clone()
				newAnim.Parent = animFolder
			end
		end
	end
end

local function restoreDefaults(character)
	local Animate = character:FindFirstChild("Animate")
	if not Animate then return end
	
	local idleAnim = Animate:FindFirstChild("idle") and Animate.idle:FindFirstChildWhichIsA("Animation")
	
	if idleAnim and idleAnim.AnimationId == "rbxassetid://87451318096210" then
		return
	else
		local Animations = ReplicatedStorage:FindFirstChild("Animations")
		if Animations then
			changeCoreAnim(character, "idle", Animations:FindFirstChild("IdleAnim"))
			changeCoreAnim(character, "run", Animations:FindFirstChild("RunAnim"))
			changeCoreAnim(character, "walk", Animations:FindFirstChild("WalkAnim"))
		end
	end
end

local function setDualIdles(character, weaponStats, form)
	local Animations = ReplicatedStorage:FindFirstChild("Animations")
	if not Animations then return end
	
	local Forms = Animations:FindFirstChild("Forms")
	local formFolder = Forms and Forms:FindFirstChild(form)
	
	local EquipIdle = formFolder and formFolder:FindFirstChild("Idle")
	local EquipWalk = formFolder and formFolder:FindFirstChild("SaberWalk")
	local EquipRun = Animations:FindFirstChild("SaberRun")

	if weaponStats.WeaponType == "Blaster" then
		local blasterAnims = Animations:FindFirstChild("Blaster")
		local typeFolder = blasterAnims and blasterAnims:FindFirstChild("Handgun")
		if typeFolder then
			EquipIdle = typeFolder:FindFirstChild("RestIdle")
			EquipWalk = typeFolder:FindFirstChild("Walk")
			EquipRun = typeFolder:FindFirstChild("Run")
		end
	end

	local Animate = character:FindFirstChild("Animate")
	if not Animate then return end
	
	if EquipIdle then changeCoreAnim(character, "idle", EquipIdle) end
	if EquipRun then changeCoreAnim(character, "run", EquipRun) end
	if EquipWalk then changeCoreAnim(character, "walk", EquipWalk) end
end

local function GetEquipData(meta)
	if meta.SheathType == "Back" then
		return "EquipBack", "EquipBackCrux" 
	end
	return "EquipSide", "EquipSideCrux" 
end


function Dual:Equip(character, slotName, weaponID)
	if StateManager:GetClientState("Equipped") then return end
	if StateManager:GetClientState("Action") then return end

	local meta = WeaponInfo[weaponID]
	local animName, markerName = GetEquipData(meta) 
	local fxName = (meta.Name or "Weapon") .. "FX" 

	StateManager:SetClientState("Action", true)
	StateManager:SetClientState("Equipping", true)

	local AnimHandler = AnimationHandler.GetShared()

	AnimHandler:LoadAnimation(animName, {markerName})

	AnimHandler:ConnectToMarker(animName, markerName, function()
		FXManager.Play(fxName, character, {
			Type = "AttachWeapon",
			Slot = slotName,
			WeaponModelName = meta.Name,
			Stance = "Dual",
			SheathType = meta.SheathType,
			Color = character:GetAttribute("SaberColor") or "Blue",
			WeaponID = weaponID 
		})
		
		StateManager:SetClientState("Equipped", true)

		if meta.WeaponType == "Blaster" then
			StateManager:SetClientState("Action", nil) 
			StateManager:SetClientState("Equipping", nil)
			setDualIdles(character, meta, meta.DefaultForm or "Marksman")
			
		elseif FORCE_AUTO_IGNITE or meta.WeaponType == "Saber" then
			StateManager:SetClientState("Action", nil) 
			StateManager:SetClientState("Equipping", nil)
			self:Ignite(character, slotName, true)
		else
			StateManager:SetClientState("Action", nil)
			StateManager:SetClientState("Equipping", nil)
		end
	end)

	AnimHandler:PlayAnimation(animName)
end

function Dual:Unequip(character, slotName, weaponID)
	if not StateManager:GetClientState("Equipped") then return end
	if StateManager:GetClientState("Action") then return end

	local meta = WeaponInfo[weaponID]
	local fxName = (meta.Name or "Weapon") .. "FX"
	local animName, markerName = GetEquipData(meta)

	StateManager:SetClientState("Action", "Unequipping")
	StateManager:SetClientState("Unequipping", true)

	local AnimHandler = AnimationHandler.GetShared()

	local function runDetach()
		AnimHandler:LoadAnimation(animName, {markerName})
		
		AnimHandler:ConnectToMarker(animName, markerName, function()
			FXManager.Play(fxName, character, {
				Type = "DetachWeapon",
				Slot = slotName,
				WeaponModelName = meta.Name,
				Stance = "Dual",
				SheathType = meta.SheathType,
				WeaponID = weaponID
			})

			restoreDefaults(character)

			StateManager:SetClientState("Equipped", nil)
			StateManager:SetClientState("Action", nil)
			StateManager:SetClientState("Unequipping", nil)
			
			Network:SendAction("Combat", "RequestUnequip", { Slot = slotName })
		end)

		local track = AnimHandler:PlayAnimation(animName, -1, 0.1, 1)
		if track then track.TimePosition = track.Length * 0.99 end
	end

	if StateManager:GetClientState("Ignited") then
		StateManager:SetClientState("Action", "DeIgnitingForUnequip")
		
		self:Ignite(character, slotName, false, function()
			StateManager:SetClientState("Action", "Unequipping")
			runDetach()
		end, true)
	else
		runDetach()
	end
end

function Dual:Ignite(character, slotName, active, callback, skipActionCheck)
	local weaponID = character:GetAttribute(slotName .. "WeaponID")
	local meta = WeaponInfo[weaponID]
	
	if meta and meta.WeaponType == "Blaster" then
		if callback then callback() end
		return
	end

	if active and StateManager:GetClientState("Ignited") then return end
	if not active and not StateManager:GetClientState("Ignited") then 
		if callback then callback() end 
		return 
	end

	if not skipActionCheck and StateManager:GetClientState("Action") then return end

	if not StateManager:GetClientState("Action") then
		StateManager:SetClientState("Action", active and "Igniting" or "DeIgniting")
	end

	if active then
		StateManager:SetClientState("Ignited", true)
	else
		StateManager:SetClientState("Ignited", nil)
	end

	local fxName = (meta.Name or "Saber") .. "FX"
	local animHandler = AnimationHandler.GetShared()

	if active then
		local actualForm = character:GetAttribute("ActiveForm") or "Vanguard"
		local formsFolder = ReplicatedStorage:FindFirstChild("Animations") and ReplicatedStorage.Animations:FindFirstChild("Forms")
		
		if formsFolder and formsFolder:FindFirstChild(actualForm) then
			local animData = formsFolder[actualForm]
			if animData:FindFirstChild("Ignite") then
				animHandler:LoadAnimation(animData.Ignite, {"Ignite"}, Enum.AnimationPriority.Action)
				animHandler:PlayAnimation("Ignite")
			end
		end

		setDualIdles(character, meta, actualForm)
	else
		animHandler:StopAnimation("Ignite")
	end

	FXManager.Play(fxName, character, { 
		Type = (active and "Ignite" or "DeIgnite"), 
		Slot = slotName,
		WeaponModelName = meta.Name,
		Stance = "Dual", 
		Color = character:GetAttribute("SaberColor") or "Blue"
	})

	Network:SendAction("Combat", "RequestIgnite", { 
		Slot = slotName, 
		Active = active 
	})

	local function onComplete()
		if not active then
			restoreDefaults(character)
		end
		
		local currentAction = StateManager:GetClientState("Action")
		if currentAction ~= "DeIgnitingForUnequip" then
			StateManager:SetClientState("Action", nil)
		end
		
		if callback then callback() end
	end

	if active then
		animHandler:ConnectToStopped("Ignite", onComplete)
	else
		task.delay(0.3, onComplete)
	end
end

return Dual
