--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

local ExecuteFX = {}

type Session = {
	cancelled: boolean,
	burnSound: Sound?,
	track: AnimationTrack?,
	waiting: boolean,
}
local ActiveSessions: { [Model]: Session } = {}

local function GetAnimator(character: Model): Animator?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return nil end
	return character:GetAttribute("NPC")
		and humanoid:FindFirstChild("Animator") :: Animator?
		or humanoid:FindFirstChild("ClientAnimator") :: Animator?
end

local function GetRoot(character: Model): BasePart?
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local Handlers = {}

function Handlers.SaberExecute(attacker: Model, data: any)
	local victim = data.Victim or data.Target
	if not victim then return end

	local humanoid = victim:FindFirstChildOfClass("Humanoid")
	local animator = GetAnimator(victim)
	local victimRoot = GetRoot(victim)
	local gripAnim = ReplicatedStorage.Animations:FindFirstChild("GettingGripped")

	print(animator, gripAnim, victimRoot, humanoid)
	if not animator or not gripAnim or not victimRoot or not humanoid then return end
	print(1)
	local session: Session = { 
		cancelled = false, 
		burnSound = nil, 
		track = nil,
		waiting = false 
	}
	ActiveSessions[victim] = session

	local fxDelay = data.FXDelay or 1

	local soundFolder = ReplicatedStorage:FindFirstChild("Sounds")
	local burnTemplate = soundFolder and soundFolder:FindFirstChild("Burn")
	if burnTemplate and burnTemplate:IsA("Sound") then
		local burn = (burnTemplate :: Sound):Clone()
		burn.Parent = victimRoot
		SoundManager:SetSoundGroup(burn, "Combat")
		session.burnSound = burn
	end

	local track = animator:LoadAnimation(gripAnim)
	track.Priority = Enum.AnimationPriority.Action4
	session.track = track

	humanoid.Died:Connect(function()
		if session.cancelled then return end

		victimRoot.Anchored = true
		humanoid.PlatformStand = true

		if session.track then
			session.track:AdjustSpeed(0)
			session.track.TimePosition = math.min(session.track.TimePosition, session.track.Length - 0.01)
		end
	end)

	track:GetMarkerReachedSignal("GripWait"):Connect(function()
		session.waiting = true
		track:AdjustSpeed(0)	
	end)

	track:GetMarkerReachedSignal("WaitForDeath"):Connect(function()
		track:AdjustSpeed(0)	
	end)

	task.delay(fxDelay, function()
		if session.cancelled or not victim.Parent then return end

		track:AdjustSpeed(1)
		session.waiting = false

		if session.burnSound then
			SoundManager:Play(session.burnSound, nil, "Combat")
		end
	end)

	track.Stopped:Connect(function()
		ActiveSessions[victim] = nil
	end)

	track:Play(0)
	print("Play Grip Anim", victim)
end

function Handlers.StopExecute(attacker: Model, data: any)
	local victim = data.Victim or data.Target
	if not victim then return end

	local session = ActiveSessions[victim]
	if session then
		session.cancelled = true
		ActiveSessions[victim] = nil

		if session.burnSound then
			SoundManager:Stop(session.burnSound, 0.1)
			task.delay(0.12, function()
				if session.burnSound and session.burnSound.Parent then
					session.burnSound:Destroy()
				end
			end)
		end

		if session.track then
			session.track:Stop(0.2)
		end
	end
end

function ExecuteFX.Play(attacker: Model, data: any)
	if not data or not data.Type then return end
	local handler = Handlers[data.Type]
	if handler then
		handler(attacker, data)
	end
end

return ExecuteFX
