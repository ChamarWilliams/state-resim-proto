--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local WeaponModule = require(ReplicatedStorage.Shared.metaData.data.weapons)
local DataStore = require(ServerScriptService.Server.services.data.data)

local RunController = {}
local SPRINT_MULTIPLIER = GameConfig.Movement.Run.SprintMultiplier

local RUN_STYLES = {
	Base = { Animation = "RunAnim", Priority = Enum.AnimationPriority.Movement },
	Saber = { Animation = "SaberRun", Priority = Enum.AnimationPriority.Movement },
}

local function makeResult(accepted: boolean, reason: string?, extra: {[string]: any}?)
	local result = extra or {}
	result.accepted = accepted
	result.reason = reason
	return result
end

local function getCharacterGuid(char: Model): string
	return char:GetAttribute("NPC_GUID") or char.Name
end

local function getResolvedRunStyle(player: Player, character: Model): string
	local profile = DataStore:GetActiveCharacterData(player)
	if not profile then return "Base" end

	local weapons = profile.Weapons
	if not weapons then return "Base" end

	local slot = character:GetAttribute("EquippedWeaponSlot")

	if typeof(slot) ~= "string" or slot == "" or slot == "None" then return "Base" end

	local weaponData = weapons[slot]
	if not weaponData or not weaponData.ID then return "Base" end

	local meta = WeaponModule[weaponData.ID]
	if not meta then return "Base" end

	if meta.WeaponType == "Saber" or meta.RangeType == "Melee" then
		return "Saber"
	end

	return "Base"
end

local function getAnimationId(animName: string): string?
	local anims = ReplicatedStorage:FindFirstChild("Animations")
	local animObj = anims and anims:FindFirstChild(animName)
	if not animObj then return nil end

	local id = ""
	if animObj:IsA("Animation") then
		id = animObj.AnimationId
	else
		local child = animObj:FindFirstChildWhichIsA("Animation")
		if child then
			id = child.AnimationId
		end
	end

	if id == "" then return nil end
	if string.find(id, "rbxassetid://", 1, true) then
		return id
	end

	local num = string.match(id, "%d+")
	if not num then return nil end
	return "rbxassetid://" .. num
end

local function getNetwork(context: any?): any
	if context and context.network then
		return context.network
	end

	return require(ServerScriptService.Server.services.NetworkService.server)
end

local function broadcastAnim(
	networkService: any,
	player: Player,
	char: Model,
	trackId: string,
	animName: string,
	priority: Enum.AnimationPriority,
	action: string,
	transitionTime: number?
): {[string]: any}?
	if action == "Stop" then
		local payload = {
			Action = "Stop",
			TrackId = trackId,
			Character = char,
			TransitionTime = transitionTime or 0.3,
		}
		networkService.remotes.AnimationBroadcast:FireAllClients(payload)
		return payload
	end

	local animId = getAnimationId(animName)
	if not animId then return nil end

	local payload = {
		Action = action,
		AnimationId = animId,
		TrackId = trackId,
		Character = char,
		StartServerTime = Workspace:GetServerTimeNow(),
		Looped = true,
		Priority = priority,
		TransitionTime = transitionTime or 0.3,
	}

	networkService.remotes.AnimationBroadcast:FireAllClients(payload)
	return payload
end

function RunController.RunStart(player: Player, data: any?, tick: number?, context: any?)
	local char = player.Character
	if not char then
		return makeResult(false, "CharacterNotLoaded")
	end

	local guid = getCharacterGuid(char)
	if StateManager:GetServerState(guid, "Stunned") then
		return makeResult(false, "Stunned")
	end

	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local beforeCFrame = root and root.CFrame or nil

	SpeedService:AddModifier(char, "Sprinting", "Mult", SPRINT_MULTIPLIER)
	StateManager:AddState(guid, "Sprinting", true, {
		ReplicateToClient = true,
	})

	local styleKey = getResolvedRunStyle(player, char)
	local config = RUN_STYLES[styleKey] or RUN_STYLES.Base
	local trackId = "Run_" .. player.UserId
	local animPayload = broadcastAnim(getNetwork(context), player, char, trackId, config.Animation, config.Priority, "Play")

	return makeResult(true, nil, {
		movement = "RunStart",
		style = styleKey,
		trackId = trackId,
		animation = animPayload,
		statesApplied = {
			Sprinting = true,
		},
		speedModifiers = {
			Sprinting = {
				operation = "Mult",
				value = SPRINT_MULTIPLIER,
			},
		},
		cframeBefore = beforeCFrame,
		cframeAfter = root and root.CFrame or nil,
		clientTick = tick,
	})
end

function RunController.RunStyleSwap(player: Player, data: any?, tick: number?, context: any?)
	local char = player.Character
	if not char then
		return makeResult(false, "CharacterNotLoaded")
	end

	local guid = getCharacterGuid(char)
	if not StateManager:GetServerState(guid, "Sprinting") then
		return makeResult(false, "NotSprinting")
	end

	local styleKey = getResolvedRunStyle(player, char)
	local config = RUN_STYLES[styleKey]
	if not config then
		return makeResult(false, "RunStyleNotFound", {
			style = styleKey,
		})
	end

	local animId = getAnimationId(config.Animation)
	if not animId then
		return makeResult(false, "AnimationNotFound", {
			style = styleKey,
			animationName = config.Animation,
		})
	end

	local trackId = "Run_" .. player.UserId
	local payload = {
		Action = "Swap",
		TrackId = trackId,
		Character = char,
		AnimationId = animId,
		Priority = config.Priority,
		TransitionTime = 0.15,
		Looped = true,
		StartServerTime = Workspace:GetServerTimeNow(),
	}

	getNetwork(context).remotes.AnimationBroadcast:FireAllClients(payload)

	return makeResult(true, nil, {
		movement = "RunStyleSwap",
		style = styleKey,
		trackId = trackId,
		animation = payload,
		clientTick = tick,
	})
end

function RunController.RunEnd(player: Player, data: any?, tick: number?, context: any?)
	local char = player.Character
	if not char then
		return makeResult(false, "CharacterNotLoaded")
	end

	local root = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local beforeCFrame = root and root.CFrame or nil
	local guid = getCharacterGuid(char)
	local trackId = "Run_" .. player.UserId
	local animPayload = broadcastAnim(getNetwork(context), player, char, trackId, "", Enum.AnimationPriority.Movement, "Stop")

	SpeedService:RemoveModifier(char, "Sprinting")
	StateManager:AddState(guid, "Sprinting", nil)

	return makeResult(true, nil, {
		movement = "RunEnd",
		trackId = trackId,
		animation = animPayload,
		statesCleared = {
			Sprinting = true,
		},
		speedModifiersRemoved = {
			"Sprinting",
		},
		cframeBefore = beforeCFrame,
		cframeAfter = root and root.CFrame or nil,
		clientTick = tick,
	})
end

return RunController
