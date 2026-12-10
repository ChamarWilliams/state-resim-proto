--!strict
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Players = game:GetService("Players")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
local FXManager = require(ReplicatedStorage.Shared.fx.fxManager)
local DataService = require(ServerScriptService.Server.services.data.data)
local AnimationSetHelper = require(ServerScriptService.Server.services.animation.AnimationSetHelper)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)


local ServerNetworkService

local SingleEquip = {}
local MarkerDelayCache = {}

local EQUIP_COOLDOWN = 0.45
local IGNITION_COOLDOWN = 0.45

local function GetServerNetworkService()
	if not ServerNetworkService then
		ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)
	end
	return ServerNetworkService
end

local function FirePredictedOwnerFX(player: Player, fxName: string, character: Model, payload: {[string]: any})
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("FXRemote")
	if not remote or not remote:IsA("RemoteEvent") then
		return
	end

	local clientFX = table.clone(payload)
	clientFX.ExcludePlayer = nil
	remote:FireClient(player, fxName, character, clientFX)
end

local function reject(reason: string)
	return {
		accepted = false,
		error = reason,
	}
end

local function accepted(payload: {[string]: any})
	payload.accepted = true
	return payload
end

local function resolveEquippedWeapon(char: Model, charData: any): (string?, any?)
	local equippedSlot = char:GetAttribute("EquippedWeaponSlot")
	local equippedWeaponId = char:GetAttribute("EquippedWeaponID")

	if typeof(equippedSlot) == "string" and equippedSlot ~= "" and equippedSlot ~= "None"
		and equippedWeaponId and equippedWeaponId ~= "None"
	then
		return equippedSlot, equippedWeaponId
	end

	return nil, nil
end

local function normalizeAnimationId(animationId: any): string?
	if typeof(animationId) ~= "string" or animationId == "" then
		return nil
	end

	if string.find(animationId, "rbxassetid://", 1, true) then
		return animationId
	end

	local id = string.match(animationId, "%d+")
	return id and ("rbxassetid://" .. id) or nil
end

local function getAnimationObjectForSheath(sheathType: any): Instance?
	local normalizedSheath = string.lower(tostring(sheathType or ""))
	if normalizedSheath == "side" then
		return ReplicatedStorage.Animations:FindFirstChild("EquipSide")
	elseif normalizedSheath == "back" then
		return ReplicatedStorage.Animations:FindFirstChild("EquipBack")
	end
	return nil
end

local function getAnimationIdFromObject(animationObject: Instance?): string?
	if not animationObject then return nil end

	if animationObject:IsA("Animation") then
		return normalizeAnimationId(animationObject.AnimationId)
	end

	local nestedAnim = animationObject:FindFirstChildWhichIsA("Animation")
	return nestedAnim and normalizeAnimationId(nestedAnim.AnimationId) or nil
end

local function getMarkerDelay(animationObject: Instance?, animationId: string?, fallbackMarkerName: string?): number?
	if not animationObject or not animationId then return nil end

	local markerNames = {
		(tostring(animationObject.Name) .. "Crux"),
		fallbackMarkerName or "Crux",
		"Crux",
	}
	local cacheKey = animationId .. "|" .. table.concat(markerNames, ":")
	if MarkerDelayCache[cacheKey] ~= nil then
		local cached = MarkerDelayCache[cacheKey]
		return cached >= 0 and cached or nil
	end

	local markerDelay = nil
	local ok, sequence = pcall(function()
		return KeyframeSequenceProvider:GetKeyframeSequenceAsync(animationId)
	end)

	if ok and sequence then
		for _, keyframe in ipairs(sequence:GetKeyframes()) do
			for _, marker in ipairs(keyframe:GetMarkers()) do
				for _, wantedName in ipairs(markerNames) do
					if marker.Name == wantedName then
						markerDelay = keyframe.Time
						break
					end
				end

				if markerDelay then
					break
				end
			end

			if markerDelay then
				break
			end
		end

		sequence:Destroy()
	end

	MarkerDelayCache[cacheKey] = markerDelay or -1
	return markerDelay
end

local function buildAnimationPayload(player: Player, character: Model, animationId: string?, prefix: string, priority: Enum.AnimationPriority?): {[string]: any}?
	if not animationId then return nil end

	return {
		Action = "Play",
		AnimationId = animationId,
		Name = prefix,
		TrackId = prefix .. "_" .. tostring(player.UserId),
		Character = character,
		StartServerTime = Workspace:GetServerTimeNow(),
		Speed = 1,
		BaseSpeed = 1,
		Looped = false,
		Priority = priority or Enum.AnimationPriority.Action,
		TransitionTime = 0.1,
	}
end

local function broadcastAnimation(network: any, animationPayload: {[string]: any}?, owner: Player?, includeOwner: boolean?)
	if not animationPayload then
		return
	end

	for _, target in ipairs(Players:GetPlayers()) do
		if includeOwner or target ~= owner then
			network.remotes.AnimationBroadcast:FireClient(target, animationPayload, owner)
		end
	end
end

local function addTimedEquipState(network: any, guid: string, stateName: string, duration: number, data: {[string]: any}?)
	local startTick = network and network.GetTick and network:GetTick() or 0
	local tickDt = network and network.TICK_DT or (1 / 30)
	local durationTicks = math.max(1, math.floor((math.max(duration, tickDt) / tickDt) + 0.5))
	local endTick = startTick + durationTicks
	local stateData = data and table.clone(data) or {}

	stateData.StartTick = startTick
	stateData.EndTick = endTick
	stateData.Public = false
	if stateData.ReplicateToClient == nil then
		stateData.ReplicateToClient = true
	end

	StateManager:AddState(guid, stateName, true, stateData)
	task.delay(duration, function()
		local allStates = StateManager.GetAllStates and StateManager.GetAllStates() or nil
		local liveRecord = allStates and allStates[guid] and allStates[guid][stateName]
		if typeof(liveRecord) ~= "table" or liveRecord.StartTick == startTick then
			StateManager:AddState(guid, stateName, nil)
		end
	end)

	return startTick, endTick
end

local function isLiveTimedState(guid: string, stateName: string, tokenName: string, token: string): boolean
	local allStates = StateManager.GetAllStates and StateManager.GetAllStates() or nil
	local liveRecord = allStates and allStates[guid] and allStates[guid][stateName]

	return typeof(liveRecord) == "table"
		and liveRecord[tokenName] == token
end

local function getSaberColor(charData: any): string
	if charData.Cosmetics and charData.Cosmetics.SaberColor then
		return charData.Cosmetics.SaberColor.Color or "Blue"
	end

	return "Blue"
end

local function commitPendingEquipForIgnite(player: Player, char: Model, guid: string, data: any, charData: any, network: any): boolean
	local allStates = StateManager.GetAllStates and StateManager.GetAllStates() or nil
	local pendingEquip = allStates and allStates[guid] and allStates[guid].Equipping
	if typeof(pendingEquip) ~= "table" or typeof(pendingEquip.Equipment) ~= "table" then
		return false
	end

	local equipment = pendingEquip.Equipment
	local slot = equipment.Slot
	local weaponID = equipment.WeaponID
	if typeof(slot) ~= "string" or typeof(weaponID) ~= "string" then
		return false
	end

	if data then
		if data.Slot and data.Slot ~= "" and data.Slot ~= slot then
			return false
		end
		if data.WeaponID and data.WeaponID ~= "" and data.WeaponID ~= "None" and data.WeaponID ~= weaponID then
			return false
		end
	end

	local weaponData = charData.Weapons and charData.Weapons[slot]
	if not weaponData or weaponData.ID ~= weaponID then
		return false
	end

	local meta = WeaponInfo[weaponID]
	if not meta then
		return false
	end

	if charData.Weapons.Primary then charData.Weapons.Primary.Equipped = false end
	if charData.Weapons.Secondary then charData.Weapons.Secondary.Equipped = false end
	weaponData.Equipped = true
	charData.Weapons.ActiveStance = "Single"

	char:SetAttribute("EquippedWeaponSlot", slot)
	char:SetAttribute("EquippedWeaponID", weaponID)
	StateManager:AddState(guid, "Equipped", true, {
		Public = false,
		ReplicateToClient = true,
		RestoreHandler = "Equipment",
		Equipment = {
			Slot = slot,
			WeaponID = weaponID,
			Stance = "Single",
		},
	})
	StateManager:AddState(guid, "Equipping", nil)

	local fxPayload = {
		Type = "AttachWeapon",
		Slot = slot,
		WeaponModelName = meta.Name,
		Stance = "Single",
		SheathType = meta.SheathType,
		Color = getSaberColor(charData),
		WeaponID = weaponID,
		FXName = (meta.Name or "Weapon") .. "FX",
		ExcludePlayer = player,
	}

	network:AddPersistentAction(player, "WeaponAttachment", fxPayload, nil, nil, player)
	FirePredictedOwnerFX(player, fxPayload.FXName, char, fxPayload)
	return true
end

local function CleanupEquipState(player: Player, character: Model?)
	Cooldowns:Clear(player, "Equip")
	Cooldowns:Clear(player, "Ignition")

	local char = character or player.Character
	if not char then return end

	local guid = char:GetAttribute("NPC_GUID") or char.Name

	char:SetAttribute("EquippedWeaponSlot", "None")
	char:SetAttribute("EquippedWeaponID", "None")

	StateManager:AddState(guid, "Equipped", nil)
	StateManager:AddState(guid, "Ignited", nil)

	local network = GetServerNetworkService()
	network:RemovePersistentAction(player, "WeaponAttachment")
	network:RemovePersistentAction(player, "IgnitionState")

	local charData = DataService:GetActiveCharacterData(player)
	if charData and charData.Weapons then
		if charData.Weapons.Primary then charData.Weapons.Primary.Equipped = false end
		if charData.Weapons.Secondary then charData.Weapons.Secondary.Equipped = false end
	end
end

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(character)
		local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid")

		humanoid.Died:Connect(function()
			if character:GetAttribute("InCustomization") == true then
				return
			end
			CleanupEquipState(player, character)
		end)
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	CleanupEquipState(player, player.Character)
end)

function SingleEquip.RequestEquip(player: Player, data: any)
	local char = player.Character
	if not char then return reject("Missing character.") end

	local network = GetServerNetworkService()

	local guid = char:GetAttribute("NPC_GUID") or char.Name
	if StateManager:GetServerState(guid, "Action") then return reject("Player is already in an action.") end
	if Cooldowns:Has(player, "Equip") then return reject("Equip is on cooldown.") end

	local slot = data and data.Slot
	local weaponID = data and data.WeaponID

	local charData = DataService:GetActiveCharacterData(player)
	if not charData then return reject("Missing character data.") end

	local restoredSlot, restoredWeaponId = resolveEquippedWeapon(char, charData)
	if not slot or slot == "" then
		slot = restoredSlot
	end
	if not weaponID or weaponID == "" or weaponID == "None" then
		weaponID = restoredWeaponId
	end

	local weaponData = charData.Weapons and charData.Weapons[slot]
	if (not weaponData or weaponData.ID ~= weaponID) and restoredSlot and restoredWeaponId then
		slot = restoredSlot
		weaponID = restoredWeaponId
		weaponData = charData.Weapons and charData.Weapons[slot]
	end
	if not weaponData or weaponData.ID ~= weaponID then return reject("Requested weapon does not match character data.") end

	local meta = WeaponInfo[weaponID]
	if not meta then return reject("Missing weapon metadata.") end

	Cooldowns:Start(player, "Equip", EQUIP_COOLDOWN)

	local equipAnimationObject = getAnimationObjectForSheath(meta.SheathType)
	local animationId = getAnimationIdFromObject(equipAnimationObject)
	local markerDelay = getMarkerDelay(equipAnimationObject, animationId)
	local animationPayload = buildAnimationPayload(player, char, animationId, "Equip", Enum.AnimationPriority.Action)
	local equipToken = tostring(player.UserId) .. ":" .. tostring(network:GetTick()) .. ":" .. tostring(slot) .. ":" .. tostring(weaponID)

	broadcastAnimation(network, animationPayload, player)
	addTimedEquipState(network, guid, "Equipping", (markerDelay or 0.35) + 0.2, {
		Equipment = {
			Slot = slot,
			WeaponID = weaponID,
			Stance = "Single",
			SheathType = meta.SheathType,
		},
		Animation = animationPayload,
		RestoreHandler = "Equipment",
		EquipToken = equipToken,
		CommitOnMarker = true,
	})

	local fxPayload = {
		Type = "AttachWeapon",
		Slot = slot,
		WeaponModelName = meta.Name,
		Stance = "Single",
		SheathType = meta.SheathType,
		Color = getSaberColor(charData),
		WeaponID = weaponID,
		FXName = (meta.Name or "Weapon") .. "FX",
		ExcludePlayer = player,
	}

	local function doEquipFX()
		if not char.Parent then
			return
		end
		if not isLiveTimedState(guid, "Equipping", "EquipToken", equipToken) then
			return
		end

		local latestCharData = DataService:GetActiveCharacterData(player)
		if latestCharData and latestCharData.Weapons then
			if latestCharData.Weapons.Primary then latestCharData.Weapons.Primary.Equipped = false end
			if latestCharData.Weapons.Secondary then latestCharData.Weapons.Secondary.Equipped = false end
			latestCharData.Weapons.ActiveStance = "Single"
		end

		char:SetAttribute("EquippedWeaponSlot", slot)
		char:SetAttribute("EquippedWeaponID", weaponID)
		StateManager:AddState(guid, "Equipped", true, {
			Public = false,
			ReplicateToClient = true,
			RestoreHandler = "Equipment",
			Equipment = {
				Slot = slot,
				WeaponID = weaponID,
				Stance = "Single",
			},
		})
		StateManager:AddState(guid, "Equipping", nil)

		network:AddPersistentAction(player, "WeaponAttachment", fxPayload, nil, nil, player)
		FirePredictedOwnerFX(player, fxPayload.FXName, char, fxPayload)
	end

	if markerDelay and markerDelay >= 0 then
		task.delay(markerDelay, doEquipFX)
	else
		doEquipFX()
	end

	return accepted({
		action = "Equip",
		animation = animationPayload,
		equipment = {
			Slot = slot,
			WeaponID = weaponID,
			Stance = "Single",
			SheathType = meta.SheathType,
		},
		fx = fxPayload,
	})
end

function SingleEquip.RequestUnequip(player: Player, data: any)
	local char = player.Character
	if not char then return reject("Missing character.") end

	local network = GetServerNetworkService()

	local guid = char:GetAttribute("NPC_GUID") or char.Name
	local force = data and data.Force == true

	if not force and StateManager:GetServerState(guid, "Action") then
		return reject("Player is already in an action.")
	end
	if not force and Cooldowns:Has(player, "Equip") then return reject("Equip is on cooldown.") end

	local slot = data and data.Slot
	local weaponID = data and data.WeaponID

	local charData = DataService:GetActiveCharacterData(player)
	if not charData then return reject("Missing character data.") end

	local restoredSlot, restoredWeaponId = resolveEquippedWeapon(char, charData)
	if not slot or slot == "" then
		slot = restoredSlot
	end
	if not weaponID or weaponID == "" or weaponID == "None" then
		weaponID = restoredWeaponId
	end

	local weaponData = charData.Weapons and charData.Weapons[slot]
	if (not weaponData or weaponData.ID ~= weaponID) and restoredSlot and restoredWeaponId then
		slot = restoredSlot
		weaponID = restoredWeaponId
		weaponData = charData.Weapons and charData.Weapons[slot]
	end
	if not weaponData or weaponData.ID ~= weaponID then return reject("Requested weapon does not match character data.") end

	local meta = WeaponInfo[weaponID]
	if not meta then return reject("Missing weapon metadata.") end

	if not force then
		Cooldowns:Start(player, "Equip", EQUIP_COOLDOWN)
	end

	local equipAnimationObject = getAnimationObjectForSheath(meta.SheathType)
	local animationId = getAnimationIdFromObject(equipAnimationObject)
	local markerDelay = getMarkerDelay(equipAnimationObject, animationId)
	local animationPayload = buildAnimationPayload(player, char, animationId, "Equip", Enum.AnimationPriority.Action)
	local unequipToken = tostring(player.UserId) .. ":" .. tostring(network:GetTick()) .. ":" .. tostring(slot) .. ":" .. tostring(weaponID)

	broadcastAnimation(network, animationPayload, player)
	addTimedEquipState(network, guid, "Unequipping", (markerDelay or 0.35) + 0.2, {
		Equipment = {
			Slot = slot,
			WeaponID = weaponID,
			Stance = "Single",
			SheathType = meta.SheathType,
		},
		Animation = animationPayload,
		RestoreHandler = "Equipment",
		UnequipToken = unequipToken,
		CommitOnMarker = true,
	})

	local fxName = (meta.Name or "Weapon") .. "FX"
	local fxPayload = {
		Type = "DetachWeapon",
		Slot = slot,
		WeaponModelName = meta.Name,
		Stance = "Single",
		SheathType = meta.SheathType,
		WeaponID = weaponID,
		FXName = fxName,
		ExcludePlayer = player,
	}

	local function doUnequipFX()
		if not char.Parent then
			return
		end
		if not isLiveTimedState(guid, "Unequipping", "UnequipToken", unequipToken) then
			return
		end

		local latestCharData = DataService:GetActiveCharacterData(player)
		if latestCharData and latestCharData.Weapons then
			if latestCharData.Weapons.Primary then latestCharData.Weapons.Primary.Equipped = false end
			if latestCharData.Weapons.Secondary then latestCharData.Weapons.Secondary.Equipped = false end
		end

		char:SetAttribute("EquippedWeaponSlot", "None")
		char:SetAttribute("EquippedWeaponID", "None")
		StateManager:AddState(guid, "Equipped", nil)
		StateManager:AddState(guid, "Unequipping", nil)

		network:RemovePersistentAction(player, "WeaponAttachment")
		network:RemovePersistentAction(player, "IgnitionState")
		StateManager:AddState(guid, "Ignited", nil)

		FXManager.Play(fxName, char, fxPayload)
	end

	if markerDelay and markerDelay >= 0 then
		task.delay(markerDelay, doUnequipFX)
	else
		doUnequipFX()
	end

	return accepted({
		action = "Unequip",
		animation = animationPayload,
		equipment = {
			Slot = slot,
			WeaponID = weaponID,
			Stance = "Single",
			SheathType = meta.SheathType,
		},
		fx = fxPayload,
	})
end

function SingleEquip.RequestIgnite(player: Player, data: any)
	local char = player.Character
	if not char then return reject("Missing character.") end

	local network = GetServerNetworkService()

	local guid = char:GetAttribute("NPC_GUID") or char.Name
	local charData = DataService:GetActiveCharacterData(player)
	if not charData or not charData.Weapons then return reject("Missing character weapon data.") end

	if not StateManager:GetServerState(guid, "Equipped")
		and not commitPendingEquipForIgnite(player, char, guid, data, charData, network)
	then
		return reject("Weapon is not equipped.")
	end
	if StateManager:GetServerState(guid, "Ignited") then return reject("Weapon is already ignited.") end
	if StateManager:GetServerState(guid, "Action") then return reject("Player is already in an action.") end
	if Cooldowns:Has(player, "Ignition") then return reject("Ignition is on cooldown.") end

	local equippedSlot, weaponID = resolveEquippedWeapon(char, charData)
	if not equippedSlot or not weaponID then return reject("No equipped weapon found.") end

	local equippedWeaponData = charData.Weapons[equippedSlot]
	if not equippedWeaponData or equippedWeaponData.ID ~= weaponID then return reject("No equipped weapon found.") end

	local meta = WeaponInfo[weaponID]
	if not meta then return reject("Missing weapon metadata.") end

	Cooldowns:Start(player, "Ignition", IGNITION_COOLDOWN)
	StateManager:AddState(guid, "Ignited", true, {
		Public = false,
		ReplicateToClient = true,
		RestoreHandler = "Equipment",
		Equipment = {
			Slot = equippedSlot,
			WeaponID = weaponID,
			Stance = "Single",
		},
	})

	local form = (charData.Cosmetics and charData.Cosmetics.SaberForm) or "Vanguard"
	local formsFolder = ReplicatedStorage.Animations:FindFirstChild("Forms")
	local formFolder = formsFolder and formsFolder:FindFirstChild(form)
	if not formFolder then
		return reject("Missing animation form folder.")
	end

	local igniteAnimationObject = formFolder:FindFirstChild("Ignite")
	local igniteAnimationId = getAnimationIdFromObject(igniteAnimationObject)
	local animationPayload = buildAnimationPayload(player, char, igniteAnimationId, "Ignite", Enum.AnimationPriority.Action)
	broadcastAnimation(network, animationPayload, player)
	addTimedEquipState(network, guid, "Igniting", 0.45, {
		Equipment = {
			Slot = equippedSlot,
			WeaponID = weaponID,
			Stance = "Single",
		},
		Animation = animationPayload,
		RestoreHandler = "Equipment",
	})

	local fxPayload = {
		Type = "Ignite",
		WeaponModelName = meta.Name,
		Slot = equippedSlot,
		Stance = "Single",
		Color = getSaberColor(charData),
		FXName = (meta.Name or "Weapon") .. "FX",
		ExcludePlayer = player,
	}

	network:AddPersistentAction(player, "IgnitionState", fxPayload, nil, nil, player)
	FirePredictedOwnerFX(player, fxPayload.FXName, char, fxPayload)

	AnimationSetHelper:PushSet(char, "WeaponState", 5, {
		Idle = formFolder:FindFirstChild("Idle"),
		Walk = formFolder:FindFirstChild("Walk"),
		Run = formFolder:FindFirstChild("Walk"),
	})

	return accepted({
		action = "Ignite",
		animation = animationPayload,
		equipment = {
			Slot = equippedSlot,
			WeaponID = weaponID,
			Stance = "Single",
		},
		fx = fxPayload,
	})
end

function SingleEquip.RequestDeIgnite(player: Player, data: any)
	local char = player.Character
	if not char then return reject("Missing character.") end

	local network = GetServerNetworkService()

	local guid = char:GetAttribute("NPC_GUID") or char.Name
	local force = data and data.Force == true

	if not StateManager:GetServerState(guid, "Equipped") then return reject("Weapon is not equipped.") end
	if not StateManager:GetServerState(guid, "Ignited") then return reject("Weapon is not ignited.") end
	if not force and StateManager:GetServerState(guid, "Action") then return reject("Player is already in an action.") end
	if not force and Cooldowns:Has(player, "Ignition") then return reject("Ignition is on cooldown.") end

	local charData = DataService:GetActiveCharacterData(player)
	if not charData or not charData.Weapons then return reject("Missing character weapon data.") end

	local equippedSlot, weaponID = resolveEquippedWeapon(char, charData)
	if not equippedSlot or not weaponID then return reject("No equipped weapon found.") end

	local equippedWeaponData = charData.Weapons[equippedSlot]
	if not equippedWeaponData or equippedWeaponData.ID ~= weaponID then return reject("No equipped weapon found.") end

	local meta = WeaponInfo[weaponID]
	if not meta then return reject("Missing weapon metadata.") end

	if not force then
		Cooldowns:Start(player, "Ignition", IGNITION_COOLDOWN)
	end

	local form = (charData.Cosmetics and charData.Cosmetics.SaberForm) or "Vanguard"
	local formsFolder = ReplicatedStorage.Animations:FindFirstChild("Forms")
	local formFolder = formsFolder and formsFolder:FindFirstChild(form)
	local igniteAnimationObject = formFolder and formFolder:FindFirstChild("Ignite")
	local igniteAnimationId = getAnimationIdFromObject(igniteAnimationObject)
	local animationPayload = buildAnimationPayload(player, char, igniteAnimationId, "Ignite", Enum.AnimationPriority.Action)
	if animationPayload then
		animationPayload.Action = "Stop"
		animationPayload.TransitionTime = 0.08
		broadcastAnimation(network, animationPayload, player, true)
	end

	StateManager:AddState(guid, "Ignited", nil)
	addTimedEquipState(network, guid, "DeIgniting", 0.3, {
		Equipment = {
			Slot = equippedSlot,
			WeaponID = weaponID,
			Stance = "Single",
		},
		RestoreHandler = "Equipment",
	})
	network:RemovePersistentAction(player, "IgnitionState")

	local fxName = (meta.Name or "Weapon") .. "FX"
	local fxPayload = {
		Type = "DeIgnite",
		WeaponModelName = meta.Name,
		Slot = equippedSlot,
		Stance = "Single",
		Color = getSaberColor(charData),
		FXName = fxName,
		ExcludePlayer = player,
	}
	FXManager.Play(fxName, char, fxPayload)

	AnimationSetHelper:PopSet(char, "WeaponState")

	return accepted({
		action = "DeIgnite",
		equipment = {
			Slot = equippedSlot,
			WeaponID = weaponID,
			Stance = "Single",
		},
		fx = fxPayload,
	})
end

return SingleEquip
