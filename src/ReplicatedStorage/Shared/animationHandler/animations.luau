--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AnimationHandler = {}
AnimationHandler.__index = AnimationHandler

local SMOOTH_HOLD_ENABLED = false

export type AnimationTrackData = {
	track: AnimationTrack,
	connections: {RBXScriptConnection},
	markerCallbacks: {[string]: () -> ()},
	stoppedCallbacks: {() -> ()},
	oneTimeStoppedCallbacks: {() -> ()},
	stoppedConnection: RBXScriptConnection?,
	stoppedWatching: boolean?,
	object: Animation?,
	isClientAnimation: boolean?
}

export type AnimationHandler = {
	_alive: boolean,
	humanoid: Humanoid?,
	animator: Animator?,
	tracks: {[string]: AnimationTrackData},
	connections: {[any]: RBXScriptConnection},
	heartbeatConnection: RBXScriptConnection?,
	frameCount: number,
	ShouldReplicate: boolean,

	UpdateHumanoid: (self: AnimationHandler, newHumanoid: Humanoid) -> boolean,
	DestroyConnections: (self: AnimationHandler, animationNames: {string}?, connectionType: "Stopped" | "Marker" | "All"?) -> (),
	IsAlive: (self: AnimationHandler) -> boolean,
	GetAnimator: (self: AnimationHandler) -> Animator?,
	WaitForAnimator: (self: AnimationHandler) -> Animator?,
	LoadAnimation: (self: AnimationHandler, nameOrAnimation: string | Animation, markerNames: {string}?, priority: Enum.AnimationPriority?) -> AnimationTrack?,
	PlayAnimation: (self: AnimationHandler, name: string | Animation, speed: number?, fadeTime: number?, weight: number?, onStoppedCallback: (() -> ())?, holdData: {HoldAtN: number, HoldDuration: number}?) -> AnimationTrack?,
	PlayOnCharacter: (self: AnimationHandler, name: string, animator: Animator, animationInput: string | Animation, markerNames: {string}?, priority: Enum.AnimationPriority?, speed: number?, fadeTime: number?, weight: number?) -> AnimationTrack?,
	StopAnimation: (self: AnimationHandler, name: string, fadeTime: number?) -> number?,
	StopAllCharacterAnimations: (self: AnimationHandler, fadeTime: number?) -> (),
	StopAllAnimations: (self: AnimationHandler, fadeTime: number?) -> (),
	SwapAnimationAtSameTime: (self: AnimationHandler, oldName: string, newName: string | Animation, priority: Enum.AnimationPriority?, animations: {[string]: Animation}) -> string?,
	SetAnimationSpeed: (self: AnimationHandler, name: string, speed: number) -> (),
	WatchMarker: (self: AnimationHandler, animationName: string, markerName: string) -> (),
	ConnectToMarker: (self: AnimationHandler, animationName: string, markerName: string, callback: () -> ()) -> (),
	WatchStopped: (self: AnimationHandler, animationName: string) -> (),
	ConnectToStopped: (self: AnimationHandler, animationName: string, callback: () -> ()) -> (),
	ConnectToServer: (self: AnimationHandler, markerName: string, allowedNames: {string}) -> (),
	GetAnimationState: (self: AnimationHandler, name: string) -> {time: number, isPlaying: boolean, speed: number, weight: number}?,
	Destroy: (self: AnimationHandler) -> (),
	Replicate: (self: AnimationHandler, data: any) -> ()
}

local sharedInstance = nil
local DEFAULT_FADE_TIME = 0.1
local DEFAULT_SPEED = 1
local DEFAULT_WEIGHT = 1
local ANIMATION_FOLDER_NAME = "Animations"

local function safeDisconnect(connection: RBXScriptConnection?)
	if connection and typeof(connection) == "RBXScriptConnection" then
		connection:Disconnect()
	end
end

local function cleanupTrackData(trackData: AnimationTrackData)
	if not trackData then return end

	if trackData.track then
		pcall(function()
			trackData.track:Stop(0)
		end)
	end

	if trackData.connections then
		for _, conn in ipairs(trackData.connections) do
			safeDisconnect(conn)
		end
	end

	if trackData.stoppedConnection then
		safeDisconnect(trackData.stoppedConnection)
		trackData.stoppedConnection = nil
	end
end

function AnimationHandler:Replicate(data: any)
	if not RunService:IsClient() then
		return
	end

	if not self.ShouldReplicate then
		return
	end

	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = remotes and remotes:FindFirstChild("AnimationBroadcast")
	if not remote or not remote:IsA("RemoteEvent") then
		return
	end

	data.AnimationType = data.AnimationType or "ClientPredicted"
	data.StartServerTime = data.StartServerTime or data.Time or workspace:GetServerTimeNow()
	remote:FireServer(data)
end

function AnimationHandler.New(humanoid: Humanoid): AnimationHandler
	if sharedInstance then
		sharedInstance:Destroy()
		sharedInstance = nil
	end

	local self = setmetatable({}, AnimationHandler)
	sharedInstance = self

	self._alive = true
	self.humanoid = humanoid
	self.animator = nil
	self.tracks = {}
	self.connections = {}
	self.ShouldReplicate = true

	setmetatable(self.tracks, {
		__index = function() return nil end,
		__newindex = function(t, k, v) rawset(t, k, v) end
	})

	local function cleanup()
		self:Destroy()
	end

	self.connections.died = humanoid.Died:Connect(cleanup)
	if humanoid.Parent then
		self.connections.characterRemoved = humanoid.Parent.AncestryChanged:Connect(function(_, parent)
			if not parent then
				cleanup()
			end
		end)
	end

	self.frameCount = 0
	self.heartbeatConnection = RunService.Heartbeat:Connect(function()
		self.frameCount += 1
	end)

	return self
end

function AnimationHandler.NewIndependent(humanoid: Humanoid): AnimationHandler
	local self = setmetatable({}, AnimationHandler)

	self._alive = true
	self.humanoid = humanoid
	self.animator = nil
	self.tracks = {}
	self.connections = {}
	self.ShouldReplicate = false

	setmetatable(self.tracks, {
		__index = function() return nil end,
		__newindex = function(t, k, v) rawset(t, k, v) end
	})

	local function cleanup()
		self:Destroy()
	end

	self.connections.died = humanoid.Died:Connect(cleanup)
	if humanoid.Parent then
		self.connections.characterRemoved = humanoid.Parent.AncestryChanged:Connect(function(_, parent)
			if not parent then
				cleanup()
			end
		end)
	end

	self.frameCount = 0
	self.heartbeatConnection = RunService.Heartbeat:Connect(function()
		self.frameCount += 1
	end)

	return self
end

function AnimationHandler.GetShared()
	return sharedInstance
end

function AnimationHandler:UpdateHumanoid(newHumanoid: Humanoid): boolean
	if not newHumanoid or not newHumanoid:IsA("Humanoid") then
		return false
	end

	local currentStates = {}
	for name, trackData in pairs(self.tracks) do
		if trackData.track then
			currentStates[name] = {
				isPlaying = trackData.track.IsPlaying,
				speed = trackData.track.Speed,
				weight = trackData.track.WeightCurrent,
				time = trackData.track.TimePosition,
				object = trackData.object,
			}
		end
	end

	self:DestroyConnections()

	self.humanoid = newHumanoid
	self.animator = nil
	self._alive = true

	local function cleanup()
		self:Destroy()
	end

	self.connections.died = newHumanoid.Died:Connect(cleanup)

	if newHumanoid.Parent then
		self.connections.characterRemoved = newHumanoid.Parent.AncestryChanged:Connect(function(_, parent)
			if not parent then
				cleanup()
			end
		end)
	end

	for name, state in pairs(currentStates) do
		local input = state.object or name
		local track = self:LoadAnimation(input)
		if track and state.isPlaying then
			self:PlayAnimation(name, state.speed, 0, state.weight)
			track.TimePosition = state.time
		end
	end

	return true
end

function AnimationHandler:DestroyConnections(animationNames: {string}?, connectionType: "Stopped" | "Marker" | "All"?)
	for name, trackData in pairs(self.tracks) do
		if animationNames and not table.find(animationNames, name) then
			continue
		end

		if connectionType == nil or connectionType == "All" or connectionType == "Marker" then
			if trackData.connections then
				for _, conn in ipairs(trackData.connections) do
					safeDisconnect(conn)
				end
				trackData.connections = {}
			end
		end

		if connectionType == nil or connectionType == "All" or connectionType == "Stopped" then
			trackData.stoppedCallbacks = {}
			trackData.oneTimeStoppedCallbacks = {}
			if trackData.stoppedConnection then
				safeDisconnect(trackData.stoppedConnection)
				trackData.stoppedConnection = nil
			end
			trackData.stoppedWatching = false
		end
	end

	if not animationNames then
		for _, connection in pairs(self.connections) do
			safeDisconnect(connection)
		end
		self.connections = {}
	end
end

function AnimationHandler:IsAlive(): boolean
	return self._alive == true and self.humanoid ~= nil and self.humanoid.Parent ~= nil
end

function AnimationHandler:GetAnimator(): Animator?
	if not self:IsAlive() or not self.humanoid then return nil end

	if not self.animator or not self.animator.Parent then
		self.animator = self.humanoid:FindFirstChildOfClass("Animator")
		if not self.animator then
			local startTime = os.clock()
			while not self.animator and os.clock() - startTime < 1 do
				task.wait(0.1)
				if not self.humanoid or not self.humanoid.Parent then
					break
				end
				self.animator = self.humanoid:FindFirstChildOfClass("Animator")
			end
		end
	end

	return self.animator
end

function AnimationHandler:WaitForAnimator()
	local startTime = os.clock()
	while not self:GetAnimator() and os.clock() - startTime < 2 do
		task.wait(0.1)
	end
	return self:GetAnimator()
end

function AnimationHandler:LoadAnimation(nameOrAnimation: string | Animation, markerNames: {string}?, priority: Enum.AnimationPriority?): AnimationTrack?
	if not self:IsAlive() then return nil end
	local animator = self:GetAnimator()
	if not animator then return nil end

	local animation: Animation?
	local name: string = ""
	local isObject = false

	if typeof(nameOrAnimation) == "string" then
		name = nameOrAnimation
		local animationsFolder = ReplicatedStorage:FindFirstChild(ANIMATION_FOLDER_NAME)
		if animationsFolder then
			local found = animationsFolder:FindFirstChild(name, true)
			if found and found:IsA("Animation") then
				animation = found
			end
		end
	elseif typeof(nameOrAnimation) == "Instance" and nameOrAnimation:IsA("Animation") then
		animation = nameOrAnimation
		name = animation.Name
		isObject = true
	elseif typeof(nameOrAnimation) == "table" and nameOrAnimation.id and nameOrAnimation.name then
		local animationId = nameOrAnimation.id
		name = nameOrAnimation.name
		local created = Instance.new("Animation")
		created.Name = name
		created.AnimationId = animationId
		animation = created
		isObject = true
	end

	if not animation or not animation:IsA("Animation") then
		warn(`Animation '{name}' not found`)
		return nil
	end

	if self.tracks[name] then
		cleanupTrackData(self.tracks[name])
		self.tracks[name] = nil
	end

	local success, track = pcall(function()
		if not self:IsAlive() then error("Humanoid unavailable") end
		local loadedTrack = animator:LoadAnimation(animation)
		if priority then
			loadedTrack.Priority = priority
		end
		return loadedTrack
	end)

	if not success or not track then
		warn(`Failed to load animation '{name}': {track}`)
		return nil
	end

	self.tracks[name] = {
		track = track,
		connections = {},
		markerCallbacks = {},
		stoppedCallbacks = {},
		oneTimeStoppedCallbacks = {},
		stoppedConnection = nil,
		stoppedWatching = false,
		object = nil,
		isClientAnimation = nil,
	}

	if isObject then
		self.tracks[name].object = animation
	end

	if markerNames then
		for _, markerName in ipairs(markerNames) do
			self:WatchMarker(name, markerName)
		end
	end

	return track
end

function AnimationHandler:PlayAnimation(
	nameOrAnimation: string | Animation,
	speed: number?,
	fadeTime: number?,
	weight: number?,
	onStoppedCallback: (() -> ())?,
	holdData: {HoldAtN: number, HoldDuration: number}?
): AnimationTrack?
	if not self:WaitForAnimator() then
		return nil
	end

	local name: string = ""

	if typeof(nameOrAnimation) == "string" then
		name = nameOrAnimation
	elseif typeof(nameOrAnimation) == "Instance" and nameOrAnimation:IsA("Animation") then
		name = nameOrAnimation.Name
		if not self.tracks[name] then
			self:LoadAnimation(nameOrAnimation)
		end
	else
		return nil
	end

	local trackData = self.tracks[name]
	if not trackData or not trackData.track then
		warn(`Animation track '{name}' not loaded`)
		return nil
	end

	local track = trackData.track

	speed = speed or DEFAULT_SPEED
	fadeTime = fadeTime or DEFAULT_FADE_TIME
	weight = weight or DEFAULT_WEIGHT

	if track.IsPlaying then
		track:Stop(0)
	end

	if onStoppedCallback then
		table.insert(trackData.oneTimeStoppedCallbacks, onStoppedCallback)
	end

	if not trackData.stoppedWatching then
		self:WatchStopped(name)
	end

	track:Play()
	track:AdjustSpeed(speed)
	track:AdjustWeight(weight, fadeTime)

	if holdData ~= nil and holdData.HoldDuration ~= nil and holdData.HoldDuration > 0 and holdData.HoldAtN ~= nil then
		task.spawn(function()
			while track.Length == 0 do
				task.wait()
				if not track.IsPlaying then return end
			end

			local baseSpeed = speed or 1
			local holdAtN = holdData.HoldAtN
			local holdDur = holdData.HoldDuration

			local holdAt = math.clamp(holdAtN, 0, 1) * track.Length
			if holdAt <= 0 then return end

			local T0 = holdAt / math.abs(baseSpeed)
			local T1 = T0 + holdDur
			local mult = T0 / T1
			local slowedSpeed = baseSpeed * mult

			track:AdjustSpeed(slowedSpeed)

			while track.IsPlaying and track.TimePosition < holdAt do
				RunService.Heartbeat:Wait()
			end

			if track.IsPlaying then
				track:AdjustSpeed(baseSpeed)
			end
		end)
	end

	local data = {
		Character = self.humanoid and self.humanoid.Parent or nil,
		AnimationId = track.Animation.AnimationId,
		TrackId = tostring(track.Animation),
		Name = track.Name,
		Time = workspace:GetServerTimeNow(),
		StartServerTime = workspace:GetServerTimeNow(),
		Pose = "Unknown",
		Action = "Play",
		Speed = speed,
		BaseSpeed = speed,
		Looped = track.Looped,
		TransitionTime = fadeTime,
		Priority = track.Priority,
		HoldAtN = holdData and holdData.HoldAtN or nil,
		HoldDuration = holdData and holdData.HoldDuration or nil,
	}

	self:Replicate(data)

	track.Stopped:Connect(function()
		print(string.format("[%.3f] Animation finished: %s", tick(), data.Name or "Unknown"))
	end)

	return track
end

function AnimationHandler:PlayOnCharacter(
	name: string,
	animator: Animator,
	animationInput: string | Animation,
	markerNames: {string}?,
	priority: Enum.AnimationPriority?,
	speed: number?,
	fadeTime: number?,
	weight: number?
): AnimationTrack?
	if not animator or not animator:IsA("Animator") then
		warn("[PlayOnCharacter] Invalid Animator")
		return nil
	end

	local isClientAnimation = (animator.Name == "ClientAnimator")

	local animation: Animation
	if typeof(animationInput) == "string" then
		animation = Instance.new("Animation")
		animation.AnimationId = animationInput
		animation.Name = name
	elseif typeof(animationInput) == "Instance" and animationInput:IsA("Animation") then
		animation = animationInput
		name = animation.Name
	else
		warn("[PlayOnCharacter] Invalid animationInput")
		return nil
	end

	local track = animator:LoadAnimation(animation)
	if priority then
		track.Priority = priority
	end

	speed = speed or 1
	fadeTime = fadeTime or 0.1
	weight = weight or 1

	track:Play(fadeTime)
	track:AdjustSpeed(speed)
	track:AdjustWeight(weight, fadeTime)

	if isClientAnimation then
		_G.clientAnimationPlaying = true
		track.Stopped:Connect(function()
			_G.clientAnimationPlaying = nil
		end)
	end

	self.tracks[name] = {
		track = track,
		connections = {},
		markerCallbacks = {},
		stoppedCallbacks = {},
		oneTimeStoppedCallbacks = {},
		stoppedConnection = nil,
		stoppedWatching = false,
		object = animation,
		isClientAnimation = isClientAnimation,
	}

	if markerNames then
		for _, markerName in ipairs(markerNames) do
			self:WatchMarker(name, markerName)
		end
	end

	return track
end

function AnimationHandler:StopAnimation(name: string, fadeTime: number?)
	if not self.tracks[name] then return nil end

	fadeTime = fadeTime or DEFAULT_FADE_TIME
	local track = self.tracks[name].track

	if track.IsPlaying then
		track:Stop()

		local data = {
			Character = self.humanoid and self.humanoid.Parent or nil,
			AnimationId = track.Animation.AnimationId,
			TrackId = tostring(track.Animation),
			Name = track.Name,
			Action = "Stop",
			Pose = "Unknown",
			Time = workspace:GetServerTimeNow(),
			StartServerTime = workspace:GetServerTimeNow(),
			Speed = track.Speed,
			BaseSpeed = track.Speed,
			Looped = track.Looped,
			TransitionTime = fadeTime,
		}

		self:Replicate(data)
	end

	track:AdjustWeight(0, fadeTime)

	return track.TimePosition
end

function AnimationHandler:StopAllCharacterAnimations(fadeTime: number?)
	fadeTime = fadeTime or DEFAULT_FADE_TIME

	local animator = self:GetAnimator()
	if not animator then return end

	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		track:Stop(fadeTime)
	end
end

function AnimationHandler:StopAllAnimations(fadeTime: number?)
	fadeTime = fadeTime or DEFAULT_FADE_TIME

	if not self.tracks then
		warn("No animation tracks found in AnimationHandler.")
		return
	end

	for _, trackData in pairs(self.tracks) do
		if trackData and trackData.track and trackData.track.IsPlaying then
			trackData.track:Stop(fadeTime)
		end
	end
end

function AnimationHandler:SwapAnimationAtSameTime(oldName: string, newName: string | Animation, priority: Enum.AnimationPriority?, animations: {[string]: Animation})
	if not self:IsAlive() then return end

	local oldTrack = self.tracks[oldName] and self.tracks[oldName].track
	local timePosition = oldTrack and oldTrack.TimePosition or 0

	if oldTrack then
		self:StopAnimation(oldName)
	end

	local animationToPlay: Animation?
	local newKeyName: string?

	if typeof(newName) == "Instance" and newName:IsA("Animation") then
		animationToPlay = newName
		newKeyName = newName.Name
	else
		animationToPlay = animations[newName]
		newKeyName = newName
	end

	if not animationToPlay or not newKeyName then
		return nil
	end

	local newTrack = self:LoadAnimation(animationToPlay, nil, priority)

	if newTrack then
		self:PlayAnimation(newTrack.Name)
		newTrack.TimePosition = timePosition

		if self.tracks[newKeyName] then
			self.tracks[newKeyName].track = newTrack
		else
			self.tracks[newKeyName] = {
				track = newTrack,
				connections = {},
				markerCallbacks = {},
				stoppedCallbacks = {},
				oneTimeStoppedCallbacks = {},
				stoppedConnection = nil,
				stoppedWatching = false,
				object = animationToPlay,
				isClientAnimation = nil,
			}
		end
	end

	return newKeyName
end

function AnimationHandler:SetAnimationSpeed(name: string, speed: number)
	if not self.tracks[name] then return end
	self.tracks[name].track:AdjustSpeed(speed)
end

function AnimationHandler:WatchMarker(animationName: string, markerName: string)
	if not self.tracks[animationName] then return end

	local track = self.tracks[animationName].track
	local trackData = self.tracks[animationName]

	local connection = track:GetMarkerReachedSignal(markerName):Connect(function()
		if trackData.markerCallbacks then
			local callback = trackData.markerCallbacks[markerName]
			if callback then callback() end
		end
	end)

	table.insert(trackData.connections, connection)
	self.connections[connection] = connection
end

function AnimationHandler:ConnectToMarker(animationName: string, markerName: string, callback: () -> ())
	if not self.tracks[animationName] then return end
	if not self.tracks[animationName].markerCallbacks then
		self.tracks[animationName].markerCallbacks = {}
	end
	self.tracks[animationName].markerCallbacks[markerName] = callback
end

function AnimationHandler:WatchStopped(animationName: string)
	local trackData = self.tracks[animationName]
	if not trackData then return end

	if trackData.stoppedConnection then
		safeDisconnect(trackData.stoppedConnection)
	end

	local track = trackData.track
	trackData.stoppedWatching = true

	trackData.stoppedConnection = track.Stopped:Connect(function()
		for _, cb in ipairs(trackData.stoppedCallbacks) do
			task.spawn(cb)
		end
		for _, cb in ipairs(trackData.oneTimeStoppedCallbacks) do
			task.spawn(cb)
		end
		trackData.oneTimeStoppedCallbacks = {}

		task.delay(0.2, function()
			local data = {
				Character = self.humanoid and self.humanoid.Parent or nil,
				AnimationId = track.Animation.AnimationId,
				TrackId = tostring(track.Animation),
				Name = track.Name,
				Action = "Stop",
				Time = workspace:GetServerTimeNow(),
				StartServerTime = workspace:GetServerTimeNow(),
				Speed = track.Speed,
				BaseSpeed = track.Speed,
				Looped = track.Looped,
			}
			self:Replicate(data)
		end)
	end)

	table.insert(trackData.connections, trackData.stoppedConnection)
	self.connections[trackData.stoppedConnection] = trackData.stoppedConnection
end

function AnimationHandler:ConnectToStopped(animationName: string, callback: () -> ())
	local trackData = self.tracks[animationName]
	if not trackData then return end

	for _, existing in ipairs(trackData.stoppedCallbacks) do
		if existing == callback then
			return
		end
	end

	table.insert(trackData.stoppedCallbacks, callback)

	if not trackData.stoppedWatching then
		self:WatchStopped(animationName)
	end
end

function AnimationHandler:ConnectToServer(markerName: string, allowedNames: {string})
	if not self.ShouldReplicate then
		return
	end

	local remoteFolder = ReplicatedStorage:FindFirstChild("Modules")
	if not remoteFolder then return end

	local animFolder = remoteFolder:FindFirstChild("Animation")
	if not animFolder then return end

	local handlerFolder = animFolder:FindFirstChild("AnimationHandler")
	if not handlerFolder then return end

	local remote = handlerFolder:FindFirstChild("AnimationMarker")
	if not remote then return end

	for _, animName in ipairs(allowedNames) do
		local trackData = self.tracks[animName]
		if not trackData then continue end

		if trackData.markerCallbacks[markerName] then continue end

		self:ConnectToMarker(animName, markerName, function()
			if self:IsAlive() then
				local player = game:GetService("Players"):GetPlayerFromCharacter(self.humanoid and self.humanoid.Parent)
				if player then
					remote:FireServer(animName, markerName)
				end
			end
		end)

		self:WatchMarker(animName, markerName)
	end
end

function AnimationHandler:GetAnimationState(name: string): {time: number, isPlaying: boolean, speed: number, weight: number}?
	if not self.tracks[name] then return nil end
	if not self.tracks[name].track then return nil end

	local track = self.tracks[name].track

	return {
		time = track.TimePosition,
		isPlaying = track.IsPlaying,
		speed = track.Speed,
		weight = track.WeightCurrent,
	}
end

function AnimationHandler:Destroy()
	if not self._alive then return end
	self._alive = false

	self:DestroyConnections()

	for _, trackData in pairs(self.tracks) do
		cleanupTrackData(trackData)
	end

	if self.heartbeatConnection then
		safeDisconnect(self.heartbeatConnection)
		self.heartbeatConnection = nil
	end

	self.tracks = {}
	self.humanoid = nil
	self.animator = nil

	if sharedInstance == self then
		sharedInstance = nil
	end
end

return AnimationHandler
