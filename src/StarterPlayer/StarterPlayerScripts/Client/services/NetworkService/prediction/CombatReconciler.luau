--!strict
local Players = game:GetService("Players")
local RepStorage = game:GetService("ReplicatedStorage")

local StateManager = require(RepStorage.Shared.state.StateManager)
local CombatConfig = require(RepStorage.Shared.combat.CombatNetConfig)
local CombatUtils = require(RepStorage.Shared.state.CombatUtils)

local DEBUG = false
local function RLog(...)
	if DEBUG then print("[CombatReconciler]", ...) end
end

local PREDICTED_FX_TTL = 3
local TTL_CHECK_INTERVAL = 5

type Handler = (form: any, payload: any, context: any) -> ()

local handlers: {
	[string]: {[string]: Handler}
} = {
	Action = {},
	Effect = {},
	Interrupt = {},
	Interaction = {},
}

local CombatReconciler = {}
CombatReconciler.__index = CombatReconciler

function CombatReconciler:Register(reconcileType: string, key: string, handler: Handler)
	handlers[reconcileType] = handlers[reconcileType] or {}

	if handlers[reconcileType][key] then
		warn("[CombatReconciler] Overwriting handler:", reconcileType, key)
	end

	handlers[reconcileType][key] = handler
end

function CombatReconciler:RegisterAction(actionName: string, handler: Handler)
	self:Register("Action", actionName, handler)
end

function CombatReconciler:RegisterEffect(effectType: string, handler: Handler)
	self:Register("Effect", effectType, handler)
end

function CombatReconciler:RegisterInterrupt(reason: string, handler: Handler)
	self:Register("Interrupt", reason, handler)
end

function CombatReconciler:RegisterInteraction(interactionType: string, handler: Handler)
	self:Register("Interaction", interactionType, handler)
end

local function GetKey(reconcileType: string, data: any): string?
	if reconcileType == "Action" then
		return data.ActionName
	elseif reconcileType == "Effect" then
		local args = data.Args or {}
		return args.Type or data.ActionName
	elseif reconcileType == "Interrupt" then
		return data.Reason
	elseif reconcileType == "Interaction" then
		return data.Type
	end

	return nil
end

local function GetMethodName(reconcileType: string, key: string): string
	return "OnReconcile" .. reconcileType .. key
end

function CombatReconciler:Init(form: any)
	local localPlayer = Players.LocalPlayer

	task.spawn(function()
		while true do
			task.wait(TTL_CHECK_INTERVAL)

			local predictedFX = form.PredictedFX
			if typeof(predictedFX) ~= "table" then
				continue
			end

			local now = os.clock()

			for bucket, targets in pairs(predictedFX) do
				for targetId, pred in pairs(targets) do
					if (now - (pred.At or 0)) > PREDICTED_FX_TTL then
						if form.CancelPredictedContact then
							form:CancelPredictedContact(bucket, targetId)
						end

						targets[targetId] = nil
					end
				end

				if not next(targets) then
					predictedFX[bucket] = nil
				end
			end
		end
	end)

	StateManager.ReconciliationSignal:Connect(function(
		reconcileType: string,
		data: any,
		isMine: boolean?,
		isAction: boolean?
	)
		local localChar = localPlayer and localPlayer.Character
		if not localChar or typeof(data) ~= "table" then return end

		local key = GetKey(reconcileType, data)
		if type(key) ~= "string" then return end

		local context = {
			LocalPlayer = localPlayer,
			LocalCharacter = localChar,
			ReconcileType = reconcileType,
			Key = key,
			IsMine = isMine,
			IsAction = isAction,
		}

		if reconcileType == "Effect" then
			context.TargetId = data.Target
			context.Target = CombatUtils.ResolveTarget(data.Target)
			context.Args = data.Args or {}
			context.ActionKey = CombatUtils.GetActionKey(data)
			context.ServerTimestamp = data.Timestamp
			context.Predicted = self:_ConsumePredictedEffect(form, data, key)
		end

		RLog("Dispatch:", reconcileType, key)

		local typedHandlers = handlers[reconcileType]
		local registeredHandler = typedHandlers and typedHandlers[key]
		if registeredHandler then
			registeredHandler(form, data, context)
			return
		end

		local methodName = GetMethodName(reconcileType, key)
		local method = form[methodName]
		if method then
			method(form, data, context)
			return
		end

		local fallback = form.OnUnhandledReconcile
		if fallback then
			fallback(form, data, context)
		end
	end)
end

function CombatReconciler:_ConsumePredictedEffect(form: any, data: any, effectType: string): boolean
	local targetId = data.Target
	if targetId == nil then return false end

	local function consume(bucket: string?): boolean
		if not bucket then return false end

		local predictedFX = form.PredictedFX
		if typeof(predictedFX) ~= "table" then return false end

		local targetBucket = predictedFX[bucket]
		if not targetBucket then return false end

		local tid = tostring(targetId)
		local pred = targetBucket[tid]
		if not pred then return false end

		if pred.Type == effectType then
			if form.CancelPredictedContact then
				form:CancelPredictedContact(bucket, targetId)
			end

			targetBucket[tid] = nil
			if not next(targetBucket) then
				predictedFX[bucket] = nil
			end

			return true
		end

		if pred.Type == "NeutralContact" then
			local window = CombatConfig.NeutralConsumeWindow or 0
			if window > 0 and (os.clock() - (pred.At or 0)) > window then
				if form.CancelPredictedContact then
					form:CancelPredictedContact(bucket, targetId)
				end

				targetBucket[tid] = nil
				if not next(targetBucket) then
					predictedFX[bucket] = nil
				end
			end
		end

		return false
	end

	local actionKey = CombatUtils.GetActionKey(data)
	if consume(actionKey) then return true end

	if data.Timestamp ~= nil then
		local tsKey = CombatUtils.MakeKeyFromTimestamp(tonumber(data.Timestamp))
		if consume(tsKey) then return true end
	end

	return false
end

return CombatReconciler