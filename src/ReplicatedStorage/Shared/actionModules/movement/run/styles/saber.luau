--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Saber = {}
Saber.Name = "Saber"

function Saber:CanStart(ctx)
	if ctx.StateManager:GetClientState("ADS") then return false end
	return true
end

function Saber:Start(ctx)
	local animObj = ReplicatedStorage.Animations:FindFirstChild("SaberRun")
	if not animObj then return nil end

	ctx.Animator:LoadAnimation(animObj)

	local trackData = ctx.Animator.tracks["SaberRun"]
	if trackData then
		ctx.Animator.tracks["Saber"] = trackData
	end

	return ctx.Animator:PlayAnimation("Saber")
end

function Saber:Update(ctx, _dt)
	local char = ctx.Character
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then
		ctx.RunController:Stop(char, ctx.PrimaryStats, ctx.SecondaryStats, ctx.CurrentTick)
		return
	end

	if ctx.StateManager:GetClientState("Dashing") then return end

	local noMovement = hum.MoveDirection.Magnitude == 0
	local movingBackwards = UserInputService:IsKeyDown(Enum.KeyCode.S)
	local isStunned = ctx.StateManager:GetClientState("Stunned")

	if noMovement or movingBackwards or isStunned then
		ctx.RunController:Stop(char, ctx.PrimaryStats, ctx.SecondaryStats, ctx.CurrentTick)
	end
end

function Saber:Stop(ctx)
	ctx.Animator:StopAnimation("Saber")
end

return Saber