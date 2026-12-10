--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

--| Types |--
type CarrySession = {
	carrierTrack: AnimationTrack?,
	targetTrack: AnimationTrack?,
	sound: Sound?,
}

--| Tables |--
local CarryFX = {}
local ActiveSessions: {[Model]: CarrySession} = {}

--| Local Functions |--
local function getAnimator(character: Model): Animator?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end

	return humanoid:FindFirstChild("ClientAnimator") :: Animator?
		or humanoid:FindFirstChildOfClass("Animator")
end

local function getAnimation(...: string): Animation?
	local animations = ReplicatedStorage:FindFirstChild("Animations")
	if not animations then
		return nil
	end

	for _, name in ipairs({ ... }) do
		local animation = animations:FindFirstChild(name)
		if animation and animation:IsA("Animation") then
			return animation
		end
	end

	return nil
end

local function playTrack(character: Model, animation: Animation?, priority: Enum.AnimationPriority): AnimationTrack?
	local animator = getAnimator(character)
	if not animator or not animation then
		return nil
	end

	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not ok or not track then
		return nil
	end

	track.Priority = priority
	track.Looped = true
	track:Play(0.15)
	return track
end

local function stopSession(carrier: Model)
	local session = ActiveSessions[carrier]
	if not session then
		return
	end

	ActiveSessions[carrier] = nil

	if session.carrierTrack then
		session.carrierTrack:Stop(0.15)
		session.carrierTrack:Destroy()
	end
	if session.targetTrack then
		session.targetTrack:Stop(0.15)
		session.targetTrack:Destroy()
	end
	if session.sound then
		SoundManager:Stop(session.sound, 0.1)
	end
end

--| Module Functions |--
function CarryFX.Play(carrier: Model, data: any)
	if not carrier or not carrier:IsA("Model") then
		return
	end

	local fxType = data.Type or "Start"
	if fxType == "Stop" then
		stopSession(carrier)
		return
	end

	stopSession(carrier)

	local target = data.Target
	if not target or not target:IsA("Model") then
		return
	end

	local carrierAnimation = getAnimation("Carrying", "CarryIdle", "Carry")
	local targetAnimation = getAnimation("BeingCarried", "Carried")
	local session: CarrySession = {
		carrierTrack = playTrack(carrier, carrierAnimation, Enum.AnimationPriority.Action2),
		targetTrack = playTrack(target, targetAnimation, Enum.AnimationPriority.Action3),
		sound = nil,
	}

	local sounds = ReplicatedStorage:FindFirstChild("Sounds")
	local soundTemplate = sounds and sounds:FindFirstChild("Carry")
	local root = carrier:FindFirstChild("HumanoidRootPart")
	if soundTemplate and soundTemplate:IsA("Sound") and root then
		session.sound = SoundManager:Play(soundTemplate, root, "SFX")
	end

	ActiveSessions[carrier] = session
	carrier.Destroying:Once(function()
		stopSession(carrier)
	end)
	target.Destroying:Once(function()
		stopSession(carrier)
	end)
end

return CarryFX
