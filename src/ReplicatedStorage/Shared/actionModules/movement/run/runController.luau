--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local SpeedService = require(ReplicatedStorage.Shared.speed.speed)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local player = Players.LocalPlayer
local PlayerScripts = player:WaitForChild("PlayerScripts")
local Network = require(PlayerScripts.Client.services.NetworkService.client)

export type RunStyle = {
	Name: string,
	Start: (self: RunStyle, ctx: any) -> (AnimationTrack?),
	Update: (self: RunStyle, ctx: any, dt: number) -> (),
	Stop: (self: RunStyle, ctx: any) -> (),
	CanStart: ((self: RunStyle, ctx: any) -> boolean)?,
}

local STOP_FADE_NORMAL = 0.12
local SWAP_FADE_TIME = 0.3 
local SPRINT_MULTIPLIER = GameConfig.Movement.Run.SprintMultiplier

type RunController = {
	_styles: {[string]: RunStyle},
	_resolve: (ctx: any) -> string,
	_running: boolean,
	_activeStyleName: string?,
	_activeStyle: RunStyle?,
	_currentTrack: AnimationTrack?,
	_hb: RBXScriptConnection?,
	DefaultFOV: number,
	Start: (self: RunController, character: Model, primaryStats: any?, secondaryStats: any?, currentTick: number?) -> (),
	Stop: (self: RunController, character: Model, primaryStats: any?, secondaryStats: any?, currentTick: number?) -> (),
	SwapStyle: (self: RunController, ctx: any, nextName: string) -> (),
}

local RunController = {}
RunController.__index = RunController

local function playFov(toFov: number)
	local cam = workspace.CurrentCamera
	if not cam then return end
	TweenService:Create(cam, TweenInfo.new(0.35), { FieldOfView = toFov }):Play()
end

function RunController.new(styles: {[string]: RunStyle}, resolver: (ctx: any) -> string): RunController
	local self = setmetatable({}, RunController) :: any
	self._styles = styles
	self._resolve = resolver
	self._running = false
	self._activeStyleName = nil
	self._activeStyle = nil
	self._currentTrack = nil
	self._hb = nil
	self.DefaultFOV = 70
	return self
end

function RunController:_ctx(character: Model, primaryStats: any?, secondaryStats: any?, currentTick: number?)
	return {
		Character = character,
		PrimaryStats = primaryStats,
		SecondaryStats = secondaryStats,
		CurrentTick = currentTick,
		StateManager = StateManager,
		SpeedService = SpeedService,
		Animator = AnimationHandler.GetShared(),
		Network = Network,
		RunController = self,
	}
end

function RunController:SwapStyle(ctx: any, nextName: string)
	if nextName == self._activeStyleName then return end
	local nextStyle = self._styles[nextName]
	if not nextStyle then return end

	local ratio: number = 0
	if self._currentTrack and self._currentTrack.Length > 0 then
		ratio = math.clamp(self._currentTrack.TimePosition / self._currentTrack.Length, 0, 1)
	end

	local oldName = self._activeStyleName
	local oldStyle = self._activeStyle

	if oldStyle and oldName then
		oldStyle:Stop(ctx)
	end

	self._activeStyleName = nextName
	self._activeStyle = nextStyle

	--[[Network:SendAction("Movement", "RunStyleSwap", {
		Style = "RunController",
		Category = "run",
		Weapon = currentWeapon
	})]]

	Network:SendAction("Movement", "RunStyleSwap", {
		Style = "RunController",
		Category = "run",
	})

	local newTrack = nextStyle:Start(ctx)
	if newTrack then
		newTrack:AdjustWeight(1, SWAP_FADE_TIME)
		if ratio > 0 and newTrack.Length > 0 then
			newTrack.TimePosition = ratio * newTrack.Length
		end
	end
	self._currentTrack = newTrack
end

function RunController:Start(character: Model, primaryStats: any?, secondaryStats: any?, currentTick: number?)
	if self._running then return end
	if StateManager:GetClientState("Action") or StateManager:GetClientState("Stunned") or StateManager:GetClientState("ADS") then return end
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.MoveDirection.Magnitude == 0 then return end

	local ctx = self:_ctx(character, primaryStats, secondaryStats, currentTick)
	local styleName = self._resolve(ctx)
	local style = self._styles[styleName]
	if not style or (style.CanStart and not style:CanStart(ctx)) then return end

	self._running = true
	self._activeStyleName = styleName
	self._activeStyle = style

	SpeedService:AddModifier(character, "Sprinting", "Mult", SPRINT_MULTIPLIER)
	StateManager:SetClientState("Sprinting", true)

	Network:SendAction("Movement", "RunStart", {
		Style = "RunController",
		Category = "run",
		Weapon = character:GetAttribute("EquippedWeaponSlot"),
	})

	playFov(self.DefaultFOV + 15)

	local track = style:Start(ctx)
	if track then
		ctx.Animator:PlayAnimation(styleName, 1, STOP_FADE_NORMAL, 1)
	end
	self._currentTrack = track

	if self._hb then self._hb:Disconnect() end
	self._hb = RunService.Heartbeat:Connect(function(dt)
		if not self._running then return end
		local ch = player.Character
		if not ch then self:Stop(character, primaryStats, secondaryStats, currentTick) return end

		ctx = self:_ctx(ch, primaryStats, secondaryStats, currentTick)
		local nextName = self._resolve(ctx)
		if nextName ~= self._activeStyleName then
			self:SwapStyle(ctx, nextName)
		end
		if self._activeStyle then self._activeStyle:Update(ctx, dt) end
	end)
end

function RunController:Stop(character: Model, primaryStats: any?, secondaryStats: any?, currentTick: number?)
	if not self._running then return end
	self._running = false
	if self._hb then self._hb:Disconnect() end
	self._hb = nil

	local ctx = self:_ctx(character, primaryStats, secondaryStats, currentTick)
	if self._activeStyle then self._activeStyle:Stop(ctx) end
	if self._activeStyleName then
		ctx.Animator:StopAnimation(self._activeStyleName, STOP_FADE_NORMAL)
	end

	self._activeStyle = nil
	self._activeStyleName = nil
	self._currentTrack = nil

	SpeedService:RemoveModifier(character, "Sprinting")
	StateManager:SetClientState("Sprinting", nil)
	Network:SendAction("Movement", "RunEnd", { Category = "run", Style = "RunController",})
	playFov(self.DefaultFOV)
end

return RunController
