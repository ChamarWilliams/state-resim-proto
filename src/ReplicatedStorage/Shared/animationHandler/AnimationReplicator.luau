--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AnimationHandler = require(script.Parent.animations)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local AnimationReplicator = {}
local RuntimeCharacterIds = setmetatable({}, { __mode = "k" })
local NextRuntimeCharacterId = 0

local DEFAULT_SYNC = {
	SmallDriftSeconds = 0.035,
	HardSnapSeconds = 0.12,
	SoftCorrectionAlpha = 0.25,
}
local LOCOMOTION_SYNC = {
	SmallDriftSeconds = 0.08,
	HardSnapSeconds = 0.35,
	SoftCorrectionAlpha = 0.12,
}
-- Cap for the ONE-TIME seek applied to a brand-new track in applyInitialTiming. That seek
-- jumps TimePosition straight to "how far behind server time are we" with no clamp -- under
-- any real latency, a synced animation (SyncTime = true, e.g. NPC swings) starts already
-- partway through, which looks like the animation skipping its opening frames. Capping how
-- far it's allowed to jump on first play trades a small amount of sync accuracy for never
-- visibly skipping; ongoing drift correction for reused tracks is unaffected since that
-- path already uses softSyncTrack's gradual correction, not a hard snap.
local MAX_INITIAL_SYNC_SEEK_SECONDS = 0.15
local MAX_SYNC_PING_MS = GameConfig.Framework.Network.AnimationSync.MaxPingMs or 250

local function debugPrint(context: any, ...)
	if context and typeof(context.AnimDebug) == "function" then
		context:AnimDebug(...)
	end
end

local function normalizeAnimationId(context: any, animationId: any): string?
	if context and typeof(context.NormalizeAnimationId) == "function" then
		return context:NormalizeAnimationId(animationId)
	end

	if animationId == nil then return nil end
	local cleanId = tostring(animationId)
	if cleanId == "" then return nil end
	if not string.find(cleanId, "rbxassetid://", 1, true) then
		local numericId = string.match(cleanId, "%d+")
		if numericId then
			cleanId = "rbxassetid://" .. numericId
		end
	end
	return cleanId
end

local function ensureAnimator(context: any, character: Model): Animator?
	if context and typeof(context.EnsureClientAnimator) == "function" then
		context:EnsureClientAnimator(character)
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end

	return humanoid:FindFirstChild("ClientAnimator") or humanoid:FindFirstChildOfClass("Animator")
end

local function resolveCharacter(data: any, sender: any): Model?
	local character = data.Character
	if typeof(character) == "Instance" and character:IsA("Model") and character.Parent then
		return character
	end

	if sender and typeof(sender) == "Instance" and sender:IsA("Player") then
		local senderCharacter = sender.Character
		if senderCharacter and senderCharacter.Parent then
			return senderCharacter
		end
	end

	local characterName = nil
	if typeof(character) == "Instance" then
		characterName = character.Name
	elseif typeof(character) == "string" then
		characterName = character
	elseif sender and sender.Name then
		characterName = sender.Name
	end

	if characterName then
		local found = Workspace:FindFirstChild(characterName)
		if found and found:IsA("Model") then
			return found
		end

		local alive = Workspace:FindFirstChild("Alive")
		local aliveCharacter = alive and alive:FindFirstChild(characterName)
		if aliveCharacter and aliveCharacter:IsA("Model") then
			return aliveCharacter
		end
	end

	return nil
end

local function isLocalCharacter(context: any, character: Model?, data: any): boolean
	local localPlayer = Players.LocalPlayer
	if not localPlayer or not character then
		return false
	end

	if context and typeof(context.IsLocalCharacterTarget) == "function" and context:IsLocalCharacterTarget(character, data) then
		return true
	end

	if localPlayer.Character and character == localPlayer.Character then
		return true
	end

	local owner = Players:GetPlayerFromCharacter(character)
	if owner == localPlayer then
		return true
	end

	if data.OwnerId ~= nil and tostring(data.OwnerId) == tostring(localPlayer.UserId) then
		return true
	end

	return character.Name == localPlayer.Name
end

local function isNPCCharacter(character: Model?): boolean
	return character ~= nil and character:GetAttribute("NPC_ID") ~= nil
end

local function shouldSkipLocalEcho(context: any, character: Model, data: any, sender: any, localPlayer: Player?, forceLocal: boolean?): boolean
	if forceLocal or data.ForceLocal then
		return false
	end

	local isOwnerSender = sender ~= nil and sender == localPlayer
	local isOwnerTarget = isLocalCharacter(context, character, data)
	if not isOwnerSender and not isOwnerTarget then
		return false
	end

	return data.Action == "Play"
		or data.Action == "Swap"
		or data.Action == "SpeedChange"
end

local function actionToString(action: any): string
	if typeof(action) == "string" then
		return action
	end

	local NetEnums = require(ReplicatedStorage.Shared.NetEnums)
	return NetEnums.Action[action] or tostring(action)
end

local function getStudioIncomingReplicationLag(): number
	if not RunService:IsStudio() then
		return 0
	end

	local ok, studioSettings = pcall(settings)
	if not ok or not studioSettings then
		return 0
	end

	local networkSettings = studioSettings.Network
	if not networkSettings then
		return 0
	end

	local lagOk, lag = pcall(function()
		return networkSettings.IncomingReplicationLag
	end)

	if lagOk and typeof(lag) == "number" and lag > 0 then
		return lag
	end

	return 0
end

local function getDisplayPingMs(player: Player): number
	local pingMs = player:GetNetworkPing() * 2000
	local simulatedLag = getStudioIncomingReplicationLag()
	if simulatedLag > 0 then
		local uiConfig = GameConfig.UI and GameConfig.UI.MRCStats
		local simulatedScale = (uiConfig and tonumber(uiConfig.StudioSimulatedPingScale)) or 2
		pingMs += simulatedLag * 1000 * simulatedScale
	end
	return math.max(0, math.floor(pingMs + 0.5))
end

local function isServerTimeSyncAllowed(player: Player?): boolean
	if not player then
		return false
	end

	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if not playerGui or playerGui:GetAttribute("SyncedAnimations") ~= true then
		return false
	end

	return getDisplayPingMs(player) <= MAX_SYNC_PING_MS
end

local function makeCharacterKey(character: Model): string
	local owner = Players:GetPlayerFromCharacter(character)
	local characterKey = owner and ("Player_" .. tostring(owner.UserId)) or nil

	if not characterKey then
		for _, attributeName in ipairs({ "NPC_ID", "UserId", "PlayerUserId", "OwnerUserId" }) do
			local value = character:GetAttribute(attributeName)
			if value ~= nil then
				characterKey = attributeName .. "_" .. tostring(value)
				break
			end
		end
	end

	if not characterKey then
		characterKey = "Model_" .. character.Name
	end

	if characterKey == "Model_" then
		local runtimeId = RuntimeCharacterIds[character]
		if not runtimeId then
			NextRuntimeCharacterId += 1
			runtimeId = NextRuntimeCharacterId
			RuntimeCharacterIds[character] = runtimeId
		end
		characterKey = "Runtime_" .. tostring(runtimeId)
	end

	return characterKey
end

local function makeTrackKey(character: Model, data: any): string
	local characterKey = makeCharacterKey(character)
	return characterKey .. "::" .. tostring(data.TrackId or data.AnimationId)
end

local function makeTrackAliasKey(character: Model, _data: any, animationId: string): string
	return makeCharacterKey(character)
		.. "::animation::"
		.. tostring(animationId)
end

local function getOrCreatePlayerAnimationBucket(context: any, character: Model)
	context.PlayerAnimations = context.PlayerAnimations or {}
	if not context.PlayerAnimations[character] then
		context.PlayerAnimations[character] = {
			activeAnimations = {},
			character = character,
		}
	end
	return context.PlayerAnimations[character]
end

local function getDesiredPosition(data: any, track: AnimationTrack, speed: number, allowServerTimeSync: boolean): number?
	if track.Length <= 0 then
		return nil
	end

	local rollbackTimePosition = tonumber(data.RollbackTimePosition)
	if rollbackTimePosition then
		return track.Looped
			and (rollbackTimePosition % track.Length)
			or math.clamp(rollbackTimePosition, 0, track.Length)
	end

	if data.NoTimeSync == true then
		return nil
	end

	if not allowServerTimeSync then
		return nil
	end

	local startTime = data.StartServerTime or data.Time
	if not startTime then
		return nil
	end

	local elapsed = (Workspace:GetServerTimeNow() - startTime) * math.max(0.001, math.abs(speed))
	elapsed = math.max(0, elapsed)
	return track.Looped and (elapsed % track.Length) or math.clamp(elapsed, 0, track.Length)
end

local function softSyncTrack(track: AnimationTrack, desiredPosition: number, syncConfig: {[string]: number}?)
	local config = syncConfig or DEFAULT_SYNC
	local drift = desiredPosition - track.TimePosition
	local absDrift = math.abs(drift)

	if absDrift > config.HardSnapSeconds then
		track.TimePosition = desiredPosition
	elseif absDrift > config.SmallDriftSeconds then
		track.TimePosition += drift * config.SoftCorrectionAlpha
	end
end

local function destroyTrack(track: AnimationTrack?)
	if not track then
		return
	end

	pcall(function()
		track:Destroy()
	end)
end

local function stopAndDestroyTrack(track: AnimationTrack, fadeTime: number?)
	track:Stop(fadeTime or 0.05)
	task.delay((fadeTime or 0.05) + 0.05, function()
		if not track.IsPlaying then
			destroyTrack(track)
		end
	end)
end

local function startReversePlayback(context: any, data: any, track: AnimationTrack, speed: number)
	context.RollbackReverseConnections = context.RollbackReverseConnections or {}

	local oldConnection = context.RollbackReverseConnections[data.TrackId]
	if oldConnection then
		oldConnection:Disconnect()
		context.RollbackReverseConnections[data.TrackId] = nil
	end

	if not data.RollbackReverse then
		return
	end

	if track.TimePosition <= 0 then
		track:Stop(0)
		return
	end

	local reverseSpeed = math.abs(speed)
	track:AdjustSpeed(0)
	context.RollbackReverseConnections[data.TrackId] = RunService.RenderStepped:Connect(function(deltaTime)
		if not track.IsPlaying then
			if context.RollbackReverseConnections[data.TrackId] then
				context.RollbackReverseConnections[data.TrackId]:Disconnect()
				context.RollbackReverseConnections[data.TrackId] = nil
			end
			return
		end

		local nextPosition = track.TimePosition - (deltaTime * reverseSpeed)
		if nextPosition <= 0 then
			track.TimePosition = 0
			track:Stop(0.05)
			if context.RollbackReverseConnections[data.TrackId] then
				context.RollbackReverseConnections[data.TrackId]:Disconnect()
				context.RollbackReverseConnections[data.TrackId] = nil
			end
		else
			track.TimePosition = nextPosition
		end
	end)
end

local function applyInitialTiming(context: any, data: any, track: AnimationTrack, speed: number, allowServerTimeSync: boolean)
	task.spawn(function()
		local startWait = os.clock()
		while track.Length == 0 do
			if os.clock() - startWait > 2 or not track.IsPlaying then
				return
			end
			task.wait()
		end

		if not track.IsPlaying or track.Length == 0 then
			return
		end

		if context.CURRENT_SYNC_MODE == context.SYNC_MODES.NONE then
			return
		end

		local desiredPosition = getDesiredPosition(data, track, speed, allowServerTimeSync)
		if desiredPosition then
			if not track.Looped then
				desiredPosition = math.min(desiredPosition, MAX_INITIAL_SYNC_SEEK_SECONDS)
			end
			track.TimePosition = desiredPosition
			startReversePlayback(context, data, track, speed)
			if data.RollbackReverse then
				return
			end
		end

		local holdAtN = tonumber(data.HoldAtN)
		local holdDuration = tonumber(data.HoldDuration) or 0
		if not (holdAtN and holdDuration > 0) then
			track:AdjustSpeed(speed)
			return
		end

		local holdAt = math.clamp(holdAtN, 0, 1) * track.Length
		if holdAt <= 0 then
			track:AdjustSpeed(speed)
			return
		end

		local absSpeed = math.max(0.001, math.abs(speed))
		local t0 = holdAt / absSpeed
		local t1 = t0 + holdDuration
		local slowSpeed = speed * (t0 / t1)
		local startTime = data.StartServerTime or data.Time
		local elapsed = if allowServerTimeSync and startTime
			then math.max(0, (Workspace:GetServerTimeNow() - startTime) * absSpeed)
			else 0

		if elapsed < t1 then
			track.TimePosition = holdAt * (elapsed / t1)
			track:AdjustSpeed(slowSpeed)
		else
			local t = elapsed - holdDuration
			track.TimePosition = track.Looped and (t % track.Length) or math.clamp(t, 0, track.Length)
			track:AdjustSpeed(speed)
		end

		if elapsed < t1 and not track.Looped then
			while track.IsPlaying and track.TimePosition < holdAt do
				RunService.Heartbeat:Wait()
			end
			if track.IsPlaying then
				track:AdjustSpeed(speed)
			end
		end
	end)
end

function AnimationReplicator.HandleClient(context: any, rawData: any, sender: any, forceLocal: boolean?): boolean
	local data = context and typeof(context.DecompressAnimationData) == "function"
		and context:DecompressAnimationData(rawData)
		or rawData

	if not data or typeof(data) ~= "table" then
		return false
	end

	data.Action = actionToString(data.Action)
	local localPlayer = Players.LocalPlayer
	local allowServerTimeSync = isServerTimeSyncAllowed(localPlayer)
	local isServerLocomotion = data.AnimationType == "ServerLocomotion"
	local isClientPredicted = data.AnimationType == "ClientPredicted"
	local isNPCReplicated = data.AnimationType == "NPCReplicated"
	if isServerLocomotion or isClientPredicted then
		allowServerTimeSync = true
	end

	local character = resolveCharacter(data, sender)
	if not character then
		debugPrint(context, "Animation dropped: missing character", data.TrackId, data.AnimationId)
		return false
	end

	if isNPCCharacter(character) then
		allowServerTimeSync = isNPCReplicated and data.SyncTime == true
	end
	if data.NoTimeSync == true then
		allowServerTimeSync = false
	end

	if shouldSkipLocalEcho(context, character, data, sender, localPlayer, forceLocal) then
		return true
	end

	local presentationConfig = GameConfig.Framework.Network.Presentation
	if presentationConfig and presentationConfig.Enabled and not isLocalCharacter(context, character, data) and not isNPCCharacter(character) then
		return true
	end

	local animator = ensureAnimator(context, character)
	if not animator then
		debugPrint(context, "Animation dropped: missing animator", character.Name, data.TrackId, data.AnimationId)
		return false
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		debugPrint(context, "Animation dropped: missing humanoid", character.Name, data.TrackId, data.AnimationId)
		return false
	end

	context.ReplicatedTracks = context.ReplicatedTracks or {}
	context.ReplicatedTrackMeta = context.ReplicatedTrackMeta or {}
	context.ReplicatedTrackAliases = context.ReplicatedTrackAliases or {}
	context.RollbackAnimationTargets = context.RollbackAnimationTargets or {}
	context.RollbackReverseConnections = context.RollbackReverseConnections or {}
	context._animationGeneration = (context._animationGeneration or 0)

	local bucket = getOrCreatePlayerAnimationBucket(context, character)
	local trackId = tostring(data.TrackId or ("Remote_" .. tostring(character.Name) .. "_" .. tostring(data.AnimationId)))
	data.TrackId = trackId

	if data.Action == "Play" then
		local cleanId = normalizeAnimationId(context, data.AnimationId)
		if not cleanId then
			debugPrint(context, "Animation dropped: invalid AnimationId", trackId, data.AnimationId)
			return false
		end

		local old = context.ReplicatedTracks[trackId]
		local oldMeta = context.ReplicatedTrackMeta[trackId]
		local aliasKey = makeTrackAliasKey(character, data, cleanId)
		local aliasedTrackId = context.ReplicatedTrackAliases[aliasKey]
		if not old and aliasedTrackId and aliasedTrackId ~= trackId then
			local aliasedTrack = context.ReplicatedTracks[aliasedTrackId]
			local aliasedMeta = context.ReplicatedTrackMeta[aliasedTrackId]
			if aliasedTrack
				and aliasedMeta
				and aliasedMeta.animationId == cleanId
				and aliasedMeta.character == character
				and data.ForceRestart ~= true
				and data.Restart ~= true
				and data.RollbackReverse ~= true
			then
				old = aliasedTrack
				oldMeta = aliasedMeta
				context.ReplicatedTracks[trackId] = aliasedTrack
				context.ReplicatedTrackMeta[trackId] = aliasedMeta
				context.ReplicatedTracks[aliasedTrackId] = nil
				context.ReplicatedTrackMeta[aliasedTrackId] = nil
				bucket.activeAnimations[aliasedTrackId] = nil
				aliasedMeta.trackId = trackId
				context.ReplicatedTrackAliases[aliasKey] = trackId
			end
		end
		local speed = data.BaseSpeed or data.Speed or 1
		local canReuse = old
			and oldMeta
			and oldMeta.animationId == cleanId
			and oldMeta.character == character
			and data.ForceRestart ~= true
			and data.Restart ~= true
			and data.RollbackReverse ~= true

		if canReuse then
			if data.Priority then old.Priority = data.Priority end
			if data.Looped ~= nil then old.Looped = data.Looped end
			if not old.IsPlaying then
				old:Play(data.TransitionTime or 0.05)
			end
			old:AdjustSpeed(speed)

			local desiredPosition = getDesiredPosition(data, old, speed, allowServerTimeSync)
			if desiredPosition then
				softSyncTrack(old, desiredPosition, isServerLocomotion and LOCOMOTION_SYNC or DEFAULT_SYNC)
			end

			context._animationGeneration += 1
			oldMeta.generation = context._animationGeneration
			oldMeta.aliasKey = aliasKey
			context.ReplicatedTrackAliases[aliasKey] = trackId
			bucket.activeAnimations[trackId] = old
			return true
		elseif old then
			stopAndDestroyTrack(old, data.TransitionTime or 0.05)
			if oldMeta and oldMeta.aliasKey and context.ReplicatedTrackAliases[oldMeta.aliasKey] == trackId then
				context.ReplicatedTrackAliases[oldMeta.aliasKey] = nil
			end
			context.ReplicatedTracks[trackId] = nil
			context.ReplicatedTrackMeta[trackId] = nil
		end

		local oldReverseConnection = context.RollbackReverseConnections[trackId]
		if oldReverseConnection then
			oldReverseConnection:Disconnect()
			context.RollbackReverseConnections[trackId] = nil
		end

		local anim = Instance.new("Animation")
		anim.AnimationId = cleanId

		local ok, loadedTrack = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		if not ok or not loadedTrack then
			debugPrint(context, "Animation dropped: LoadAnimation failed", trackId, cleanId, loadedTrack)
			return false
		end

		local track = loadedTrack :: AnimationTrack
		if data.Priority then track.Priority = data.Priority end
		if data.Looped ~= nil then track.Looped = data.Looped end

		track:Play(data.TransitionTime or 0.1)
		track:AdjustSpeed(speed)

		context._animationGeneration += 1
		context.ReplicatedTracks[trackId] = track
		context.ReplicatedTrackMeta[trackId] = {
			animationId = cleanId,
			character = character,
			generation = context._animationGeneration,
			key = makeTrackKey(character, data),
			aliasKey = aliasKey,
			trackId = trackId,
			name = data.Name,
			ownerId = data.OwnerId,
			animationType = data.AnimationType,
		}
		context.ReplicatedTrackAliases[aliasKey] = trackId
		bucket.activeAnimations[trackId] = track

		applyInitialTiming(context, data, track, speed, allowServerTimeSync)

		track.Stopped:Connect(function()
			if context.ReplicatedTracks[trackId] == track then
				local meta = context.ReplicatedTrackMeta[trackId]
				if meta and meta.aliasKey and context.ReplicatedTrackAliases[meta.aliasKey] == trackId then
					context.ReplicatedTrackAliases[meta.aliasKey] = nil
				end
				context.ReplicatedTracks[trackId] = nil
				context.ReplicatedTrackMeta[trackId] = nil
			end

			if bucket then
				bucket.activeAnimations[trackId] = nil
			end

			destroyTrack(track)
		end)

		return true
	end

	if data.Action == "Swap" then
		local track = context.ReplicatedTracks[trackId]
		if not track or not data.AnimationId then
			return false
		end

		local cleanId = normalizeAnimationId(context, data.AnimationId)
		if not cleanId then
			return false
		end

		local anim = Instance.new("Animation")
		anim.AnimationId = cleanId

		local ok, loadedTrack = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		if not ok or not loadedTrack then
			return false
		end

		local newTrack = loadedTrack :: AnimationTrack
		local position = track.TimePosition
		local speed = track.Speed
		local oldMeta = context.ReplicatedTrackMeta[trackId]
		if oldMeta and oldMeta.aliasKey and context.ReplicatedTrackAliases[oldMeta.aliasKey] == trackId then
			context.ReplicatedTrackAliases[oldMeta.aliasKey] = nil
		end
		local aliasKey = makeTrackAliasKey(character, data, cleanId)

		stopAndDestroyTrack(track, 0)
		newTrack.Priority = data.Priority or track.Priority
		if data.Looped ~= nil then
			newTrack.Looped = data.Looped
		else
			newTrack.Looped = track.Looped
		end
		newTrack:Play(0)
		newTrack.TimePosition = position
		newTrack:AdjustSpeed(speed)

		context._animationGeneration += 1
		context.ReplicatedTracks[trackId] = newTrack
		context.ReplicatedTrackMeta[trackId] = {
			animationId = cleanId,
			character = character,
			generation = context._animationGeneration,
			key = makeTrackKey(character, data),
			aliasKey = aliasKey,
			trackId = trackId,
			name = data.Name,
			ownerId = data.OwnerId,
			animationType = data.AnimationType,
		}
		context.ReplicatedTrackAliases[aliasKey] = trackId
		bucket.activeAnimations[trackId] = newTrack
		return true
	end

	if data.Action == "Stop" or data.Action == "Completed" then
		local track = context.ReplicatedTracks[trackId]
		if not track and data.AnimationId then
			local cleanId = normalizeAnimationId(context, data.AnimationId)
			if cleanId then
				local aliasKey = makeTrackAliasKey(character, data, cleanId)
				local aliasedTrackId = context.ReplicatedTrackAliases[aliasKey]
				if aliasedTrackId then
					trackId = aliasedTrackId
					track = context.ReplicatedTracks[trackId]
				end
			end
		end
		if not track and isNPCCharacter(character) and data.Name then
			local desiredName = tostring(data.Name)
			local characterKey = makeCharacterKey(character)
			for candidateTrackId, meta in pairs(context.ReplicatedTrackMeta) do
				if typeof(meta) == "table"
					and meta.character == character
					and meta.name == desiredName
					and string.sub(tostring(candidateTrackId), 1, #characterKey + 2) == characterKey .. "::"
				then
					trackId = candidateTrackId
					track = context.ReplicatedTracks[candidateTrackId]
					break
				end
			end
		end
		if data.Name and isLocalCharacter(context, character, data) then
			local shared = AnimationHandler.GetShared()
			if shared then
				pcall(function()
					shared:StopAnimation(data.Name, data.TransitionTime or 0.1)
				end)
			end
		end

		if track then
			stopAndDestroyTrack(track, data.TransitionTime or 0.1)
			local meta = context.ReplicatedTrackMeta[trackId]
			if meta and meta.aliasKey and context.ReplicatedTrackAliases[meta.aliasKey] == trackId then
				context.ReplicatedTrackAliases[meta.aliasKey] = nil
			end
			context.ReplicatedTracks[trackId] = nil
			context.ReplicatedTrackMeta[trackId] = nil
			context.RollbackAnimationTargets[trackId] = nil
			if context.RollbackReverseConnections[trackId] then
				context.RollbackReverseConnections[trackId]:Disconnect()
				context.RollbackReverseConnections[trackId] = nil
			end

			bucket.activeAnimations[trackId] = nil
		end
		return true
	end

	if data.Action == "SpeedChange" then
		local track = context.ReplicatedTracks[trackId]
		if not track and data.AnimationId then
			local cleanId = normalizeAnimationId(context, data.AnimationId)
			if cleanId then
				local aliasKey = makeTrackAliasKey(character, data, cleanId)
				local aliasedTrackId = context.ReplicatedTrackAliases[aliasKey]
				if aliasedTrackId then
					trackId = aliasedTrackId
					track = context.ReplicatedTracks[trackId]
				end
			end
		end
		if track and data.Speed then
			track:AdjustSpeed(data.Speed)
			return true
		end
	end

	return false
end

return AnimationReplicator
