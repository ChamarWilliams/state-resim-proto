--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Players = game:GetService("Players")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)

local GeneralFX = {}

type FXData = {
	Type: string,
	Knockback: any?,
	Stun: any?,
	Attacker: Model?,
	ExcludePlayer: Player?,
	Added: boolean?,
}

local function NormalizeFXData(raw: any): FXData
	local d = (typeof(raw) == "table") and raw or {}
	return {
		Type = tostring(d.Type or d.ActionName or d.Action or d.FXType or ""),
		Knockback = d.Knockback,
		Stun = d.Stun,
		Attacker = d.Attacker,
		ExcludePlayer = d.ExcludePlayer,
		Added = d.Added,
	}
end

local Handlers = {}

function Handlers.Knockback(character: Model, data: FXData)
	if not character then return end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 then return end

	local kb = data.Knockback
	if not kb then return end

	local dir = kb.Direction
	if typeof(dir) == "table" and typeof(dir) ~= "Vector3" then
		dir = Vector3.new(dir.X or dir[1] or 0, dir.Y or dir[2] or 0, dir.Z or dir[3] or 0)
	end

	if not dir or (typeof(dir) == "Vector3" and dir.Magnitude < 0.001) then
		local attacker = data.Attacker
		local attackerRoot = attacker and attacker:FindFirstChild("HumanoidRootPart") :: BasePart
		if attackerRoot then
			dir = (root.Position - attackerRoot.Position).Unit
		else
			dir = -root.CFrame.LookVector
		end
	end

	local strength = kb.Strength or 50
	local upward = kb.UpwardForce or 0.25
	local duration = kb.Duration or 0.5

	local knockVec = (Vector3.new(dir.X, 0, dir.Z).Unit + Vector3.new(0, upward, 0)) * strength
	root.AssemblyLinearVelocity = knockVec

	humanoid.PlatformStand = true
	task.delay(duration, function()
		if humanoid and humanoid.Parent then
			humanoid.PlatformStand = false
		end
	end)
end

function Handlers.Stun(character: Model, data: FXData)
	if not character then return end

	local stun = data.Stun
	local duration = (stun and stun.Duration) or 0.35

	StateManager:SetClientState("Stunned", true)
	StateManager:SetClientState("Action", true)
	SpeedService:AddModifier(character, "StunSlow", "Mult", 0, 10)

	task.delay(duration, function()
		StateManager:SetClientState("Stunned", nil)
		StateManager:SetClientState("Action", nil)
		SpeedService:RemoveModifier(character, "StunSlow")
	end)
end

function Handlers.DeathBlow(character: Model, data: FXData)
	print(data.Added)
	if data.Added then
		local highlight = ReplicatedStorage.Assets.FX.DeathBlowStateHighlight:Clone()
		highlight.Name = "DeathBlowHighlight"
		highlight.Parent = character
		print(highlight)

		local clientAnimator = character.Humanoid:FindFirstChild("ClientAnimator")
		print(clientAnimator)
		if clientAnimator then
			local anim = clientAnimator:LoadAnimation(ReplicatedStorage.Animations.Emotes.Despair)
			anim.Priority = Enum.AnimationPriority.Action4
			anim:Play()
		end
	else
		local highlight = character:FindFirstChild("DeathBlowHighlight")
		if highlight then highlight:Destroy() end

		local clientAnimator = character.Humanoid:FindFirstChild("ClientAnimator")
		if clientAnimator then
			for _, track in pairs(clientAnimator:GetPlayingAnimationTracks()) do
				if track.Animation == ReplicatedStorage.Animations.Emotes.Despair then
					track:Stop()
				end
			end
		end
	end
end

function GeneralFX.Play(target: Instance, raw: any)
	if not target or not raw then return end

	local data = NormalizeFXData(raw)
	if data.Type == "" then return end

	local handler = Handlers[data.Type]
	if handler then
		print(handler, data)
		handler(target :: any, data)
	end
end

return GeneralFX