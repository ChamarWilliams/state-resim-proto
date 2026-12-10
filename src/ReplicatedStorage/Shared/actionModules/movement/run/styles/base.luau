--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Base = {}
Base.Name = "Base"

function Base:CanStart(ctx)
	if ctx.StateManager:GetClientState("ADS") then return false end
	return true
end

function Base:Start(ctx)
	local animObj = ReplicatedStorage.Animations:FindFirstChild("RunAnim")
	if not animObj then return nil end

	ctx.Animator:LoadAnimation(animObj)

	local trackData = ctx.Animator.tracks["RunAnim"]
	if trackData then
		ctx.Animator.tracks["Base"] = trackData
	end

	return ctx.Animator:PlayAnimation("Base")
end

function Base:Update(ctx, _dt)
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

function Base:Stop(ctx)
	ctx.Animator:StopAnimation("Base")
end

return Base