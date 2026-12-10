--!strict
local Players    = game:GetService("Players")
local RepStorage = game:GetService("ReplicatedStorage")

local StateManager = require(RepStorage.Shared.state.StateManager)

local DEBUG = true
local function RLog(...)
	if DEBUG then print("[ActionEffectReconciler]", ...) end
end

local ActionEffectReconciler = {}
ActionEffectReconciler.__index = ActionEffectReconciler

function ActionEffectReconciler:Init(form: any)
	local localPlayer = Players.LocalPlayer
	local playerGui = localPlayer:WaitForChild("PlayerGui")

	StateManager:OnState(function(stateName: string, value: any, isAdded: boolean)
		local char = localPlayer.Character

		if stateName == "BlockBroken" then
			if isAdded then
				RLog("BlockBroken — force unblocking")
				form:ForceUnblock()
			end
			return
		end

		if stateName == "Action" then
			if isAdded then
				RLog("Action added by server")
				form:SetServerActionActive(true)
			else
				RLog("Action cleared by server")
				form:SetServerActionActive(false)
			end
			return
		end

		if stateName == "Stunned" then
			if isAdded then
				RLog("Stunned added by server — locking down")
				form:SetServerStunned(true)

				if char then
					form:ResetLightCombo()
					form:CancelAllLocal(char)
				end

				-- Local/UI hint for interruption feel. Server truth lives in form.serverStunned.
				StateManager:SetClientState("Interrupted", true)
			else
				RLog("Stunned cleared by server — attempting release")
				form:SetServerStunned(false)
				form:TryReleasePredictedLock()
			end
			return
		end

		if stateName == "Ragdoll" then
			if isAdded then
				RLog("Ragdoll added — cancelling local state")
				if char then
					form:ResetLightCombo()
					form:CancelAllLocal(char)
				end
				StateManager:SetClientState("Ragdoll", true)
				StateManager:SetClientState("Locked", true)
				StateManager:SetClientState("Interrupted", true)
			else
				RLog("Ragdoll cleared")
				StateManager:SetClientState("Ragdoll", nil)
				if not StateManager:GetClientState("Knocked") then
					StateManager:SetClientState("Locked", nil)
					if not form.serverStunned then
						StateManager:SetClientState("Interrupted", nil)
					end
					form:TryReleasePredictedLock()
				end
			end
			return
		end

		if stateName == "DeathBlowState" then
			if isAdded then
				RLog("DeathBlowState added — locking movement")
				StateManager:SetClientState("DeathBlowState", true)
				if char then
					form:ResetLightCombo()
					form:CancelAllLocal(char)
				end
				StateManager:SetClientState("Locked", true)
				StateManager:SetClientState("Interrupted", true)
			else
				RLog("DeathBlowState cleared")
				StateManager:SetClientState("DeathBlowState", nil)
				if not StateManager:GetClientState("Knocked")
					and not StateManager:GetClientState("Ragdoll") then
					StateManager:SetClientState("Locked", nil)
					if not form.serverStunned then
						StateManager:SetClientState("Interrupted", nil)
					end
					form:TryReleasePredictedLock()
				end
			end
			return
		end

		if stateName == "Knocked" then
			if isAdded then
				RLog("Knocked added — cancelling local state")
				if char then
					form:ResetLightCombo()
					form:CancelAllLocal(char)
				end
				StateManager:SetClientState("Knocked", true)
				StateManager:SetClientState("Locked", true)
				StateManager:SetClientState("Interrupted", true)
			else
				RLog("Knocked cleared")
				StateManager:SetClientState("Knocked", nil)
				if not StateManager:GetClientState("Ragdoll") then
					StateManager:SetClientState("Locked", nil)
					if not form.serverStunned then
						StateManager:SetClientState("Interrupted", nil)
					end
					form:TryReleasePredictedLock()
				end
			end
			return
		end

		if stateName == "ClashWindow" then
			if not isAdded then
				RLog("ClashWindow closed by server")
				form:CloseLocalClashWindow()
			end
			return
		end

		if stateName == "Hyperarmor" then
			RLog("Hyperarmor", isAdded and "added" or "removed")
			return
		end

		if stateName == "IFrame" then
			RLog("IFrame", isAdded and "added" or "removed")
			playerGui:SetAttribute("HasIFrame", isAdded == true)
			return
		end
	end)
end

return ActionEffectReconciler
