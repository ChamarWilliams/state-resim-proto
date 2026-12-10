--!strict
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SoundManager = {}

SoundManager.Groups = {
	Master = "Master",
	Music = "Music",
	SFX = "SFX",
	UI = "UI",
	Ambience = "Ambience",
	Area = "Area",
	Combat = "Combat",
} :: {[string]: string}

SoundManager.DefaultGroup = SoundManager.Groups.SFX
SoundManager._initialized = false
SoundManager._masterVolume = 1
SoundManager._groupVolumes = {} :: {[string]: number}

local GROUP_ALIASES = {
	MasterVolume = "Master",
	MusicVolume = "Music",
	SoundEffectVolume = "SFX",
	SoundEffects = "SFX",
	SFXVolume = "SFX",
	UserInterfaceVolume = "UI",
	UISounds = "UI",
	UIVolume = "UI",
	AmbientVolume = "Ambience",
	AmbienceVolume = "Ambience",
	AreaVolume = "Area",
	CombatVolume = "Combat",
} :: {[string]: string}

local function normalizeVolume(value: any, fallback: number?): number
	local volume = tonumber(value)
	if volume == nil then
		return fallback or 1
	end
	if volume > 1 then
		volume /= 100
	end
	return math.clamp(volume, 0, 1)
end

local function resolveGroupName(groupName: string?): string
	if not groupName or groupName == "" then
		return SoundManager.DefaultGroup
	end

	return SoundManager.Groups[groupName] or groupName
end

local function isMasterGroup(groupName: string): boolean
	return groupName == SoundManager.Groups.Master or groupName == "Master"
end

function SoundManager:_ApplyGroupVolume(groupName: string)
	if isMasterGroup(groupName) then
		return
	end

	local baseVolume = self._groupVolumes[groupName] or 1
	self:GetGroup(groupName).Volume = math.clamp(self._masterVolume * baseVolume, 0, 1)
end

function SoundManager:_RefreshGroupVolumes()
	for _, groupName in pairs(self.Groups) do
		self:_ApplyGroupVolume(groupName)
	end
end

function SoundManager:Init()
	if self._initialized then
		return
	end
	self._initialized = true

	for _, groupName in pairs(self.Groups) do
		self:GetGroup(groupName)
		if not isMasterGroup(groupName) then
			self._groupVolumes[groupName] = self._groupVolumes[groupName] or 1
			self:_ApplyGroupVolume(groupName)
		end
	end
end

function SoundManager:GetGroup(groupName: string?): SoundGroup
	local resolvedName = resolveGroupName(groupName)
	local group = SoundService:FindFirstChild(resolvedName)
	if group and group:IsA("SoundGroup") then
		return group
	end

	local newGroup = Instance.new("SoundGroup")
	newGroup.Name = resolvedName
	newGroup.Volume = 1
	newGroup.Parent = SoundService
	return newGroup
end

function SoundManager:SetGroupVolume(groupName: string, volume: number)
	local resolvedName = resolveGroupName(groupName)
	if isMasterGroup(resolvedName) then
		self._masterVolume = normalizeVolume(volume, self._masterVolume)
		self:_RefreshGroupVolumes()
		return
	end

	self._groupVolumes[resolvedName] = normalizeVolume(volume, self._groupVolumes[resolvedName] or 1)
	self:_ApplyGroupVolume(resolvedName)
end

function SoundManager:ApplySettings(settings: any)
	self:Init()

	local audio = settings
	if typeof(settings) == "table" and typeof(settings.Audio) == "table" then
		audio = settings.Audio
	end
	if typeof(audio) ~= "table" then
		audio = {}
	end

	self._masterVolume = normalizeVolume(audio.MasterVolume, self._masterVolume)

	for settingName, groupName in pairs(GROUP_ALIASES) do
		if settingName ~= "MasterVolume" and audio[settingName] ~= nil then
			local resolvedName = resolveGroupName(groupName)
			self._groupVolumes[resolvedName] = normalizeVolume(audio[settingName], self._groupVolumes[resolvedName] or 1)
		end
	end

	self:_RefreshGroupVolumes()
end

function SoundManager:SetSoundGroup(sound: Instance?, groupName: string?)
	if sound and sound:IsA("Sound") then
		sound.SoundGroup = self:GetGroup(groupName)
	end
end

function SoundManager:RegisterSound(sound: Instance?, groupName: string?)
	self:SetSoundGroup(sound, groupName)
	return sound
end

function SoundManager:TagDescendants(root: Instance?, groupName: string?)
	if not root then
		return
	end

	for _, descendant in ipairs(root:GetDescendants()) do
		if descendant:IsA("Sound") then
			self:SetSoundGroup(descendant, groupName)
		end
	end
end

function SoundManager:WatchDescendants(root: Instance?, groupName: string?): RBXScriptConnection?
	if not root then
		return nil
	end

	self:TagDescendants(root, groupName)
	return root.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("Sound") then
			self:SetSoundGroup(descendant, groupName)
		end
	end)
end

function SoundManager:Play(soundOrTemplate: Instance?, parent: Instance?, groupName: string?, props: {[string]: any}?)
	if not soundOrTemplate or not soundOrTemplate:IsA("Sound") then
		return nil
	end

	local sound: Sound
	local shouldCleanup = false
	if parent then
		sound = soundOrTemplate:Clone()
		sound.Parent = parent
		shouldCleanup = true
		sound:SetAttribute("SoundManagerOwned", true)
	else
		sound = soundOrTemplate
	end

	self:SetSoundGroup(sound, groupName)

	if props then
		for key, value in pairs(props) do
			pcall(function()
				(sound :: any)[key] = value
			end)
		end
	end

	sound:Play()

	if shouldCleanup and not sound.Looped then
		local lifetime = math.max(sound.TimeLength / math.max(sound.PlaybackSpeed, 0.01), 1)
		Debris:AddItem(sound, lifetime + 1)
	end

	return sound
end

function SoundManager:PlayAt(soundOrTemplate: Instance?, worldPosition: Vector3, groupName: string?, props: {[string]: any}?)
	if not soundOrTemplate or not soundOrTemplate:IsA("Sound") then
		return nil
	end

	local emitter = Instance.new("Part")
	emitter.Name = "SoundEmitter"
	emitter.Anchored = true
	emitter.CanCollide = false
	emitter.CanQuery = false
	emitter.CanTouch = false
	emitter.Transparency = 1
	emitter.Size = Vector3.new(0.2, 0.2, 0.2)
	emitter.CFrame = CFrame.new(worldPosition)
	emitter:SetAttribute("SoundManagerOwnedEmitter", true)
	emitter.Parent = Workspace

	local sound = self:Play(soundOrTemplate, emitter, groupName, props)
	if sound and not sound.Looped then
		local lifetime = math.max(sound.TimeLength / math.max(sound.PlaybackSpeed, 0.01), 1)
		Debris:AddItem(emitter, lifetime + 1)
	elseif not sound then
		emitter:Destroy()
	end

	return sound
end

function SoundManager:Fade(sound: Instance?, targetVolume: number, duration: number)
	if not sound or not sound:IsA("Sound") then
		return nil
	end

	local tween = TweenService:Create(sound, TweenInfo.new(math.max(duration, 0)), {
		Volume = normalizeVolume(targetVolume, sound.Volume),
	})
	tween:Play()
	return tween
end

function SoundManager:Stop(sound: Instance?, fadeTime: number?)
	if not sound or not sound:IsA("Sound") then
		return
	end

	local duration = tonumber(fadeTime) or 0
	local shouldDestroy = sound:GetAttribute("SoundManagerOwned") == true
	local parent = sound.Parent
	local shouldDestroyEmitter = shouldDestroy and parent and parent:GetAttribute("SoundManagerOwnedEmitter") == true

	if duration <= 0 then
		sound:Stop()
		if shouldDestroy and sound.Parent then
			sound:Destroy()
		end
		if shouldDestroyEmitter and parent and parent.Parent then
			parent:Destroy()
		end
		return
	end

	self:Fade(sound, 0, duration)
	task.delay(duration, function()
		if sound.Parent then
			sound:Stop()
			if shouldDestroy then
				sound:Destroy()
			end
			if shouldDestroyEmitter and parent and parent.Parent then
				parent:Destroy()
			end
		end
	end)
end

SoundManager:Init()

return SoundManager
