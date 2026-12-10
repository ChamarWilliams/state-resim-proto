--!strict
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local PlayerScripts = player:WaitForChild("PlayerScripts")
local Network = require(PlayerScripts.Client.services.NetworkService.client)
local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local AnimationHandler = require(ReplicatedStorage.Shared.animationHandler.animations)
local CombatLockService = require(ReplicatedStorage.Shared.combat.CombatLockService)
local Cooldowns = require(ReplicatedStorage.Shared.cooldown.cooldowns)

local Execute = {}
Execute.Cooldown = 1.2
Execute.MaxGripDistance = 8
Execute.MaxVerticalDistance = 5

local lastRequestTime = 0
local REQUEST_TIMEOUT = 1.2
local gripAnim = ReplicatedStorage.Animations:FindFirstChild("Gripping")

local function GetAnimHandler()
	local char = player.Character
	if not char then return nil end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hum then return nil end
	return AnimationHandler.New(hum)
end

function Execute:StopGrip()
	local char = player.Character
	if not char then return end
	local root = char:FindFirstChild("HumanoidRootPart")

	StateManager:SetClientState("Gripping", nil)
	StateManager:SetClientState("Locked", nil)
	StateManager:SetClientState("Action", nil)

	if root then
		local predWeld = root:FindFirstChild("PredictiveExecuteJoint")
		if predWeld then predWeld:Destroy() end

		local serverWeld = root:FindFirstChild("ExecuteJoint")
		if serverWeld then serverWeld:Destroy() end

		root.Anchored = false
	end

	local animHandler = GetAnimHandler()
	if animHandler then
		animHandler:StopAnimation("Gripping", 0.2)
	end
end

function Execute:Start(character: Model)
	local now = os.clock()

	local InputHandler = require(game.Players.LocalPlayer.PlayerScripts.Client.input.inputs)
	local RunModule = InputHandler:GetModule("Run")

	if StateManager:GetClientState("Gripping") then
		self:StopGrip()
		Network:SendAction("Combat", "Execute", {
			Category = "interactions",
			Style = "Execute",
			Timestamp = Workspace:GetServerTimeNow(),
			ClientTick = now,
		})
		return
	end

	if StateManager:GetClientState("Action") 
		or StateManager:GetClientState("Stunned") 
		or StateManager:GetClientState("BeingGripped") 
		or CombatLockService:ShouldForceCancel() 
	then 
		return 
	end

	if Cooldowns:IsOnCooldown("Execute") then return end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local searchRoot = Workspace:FindFirstChild("Alive") or Workspace
	local target, targetId, closestDistance = nil, nil, self.MaxGripDistance

	for _, candidate in ipairs(searchRoot:GetChildren()) do
		if not candidate:IsA("Model") or candidate == character then continue end

		local tRoot = candidate:FindFirstChild("HumanoidRootPart")
		if not tRoot or not StateManager:IsInWindow(candidate, "Knocked") then continue end

		local diff = tRoot.Position - root.Position
		local verticalDist = math.abs(diff.Y)
		local horizontalDist = Vector2.new(diff.X, diff.Z).Magnitude

		if verticalDist <= self.MaxVerticalDistance and horizontalDist < closestDistance then
			closestDistance, target = horizontalDist, candidate
			targetId = candidate.Name 
		end
	end

	if not target or not targetId then return end

	local tRoot = target:FindFirstChild("HumanoidRootPart")
	if not tRoot then return end

	if StateManager:GetClientState("Sprinting") then
		if RunModule and RunModule.Stop then
			RunModule.Stop(RunModule, character, nil, nil, _G.CurrentClientTick)
		end
	end

	lastRequestTime = now
	Cooldowns:StartCooldown("Execute", self.Cooldown)

	StateManager:SetClientState("Action", true)
	StateManager:SetClientState("Gripping", true)
	StateManager:SetClientState("Locked", true)

	root.Anchored = true
	local targetOffset = root.CFrame * CFrame.new(0, 0, -2.5)
	tRoot.CFrame = CFrame.lookAt(targetOffset.Position, targetOffset.Position + (-root.CFrame.LookVector))

	local predWeld = Instance.new("Motor6D")
	predWeld.Name = "PredictiveExecuteJoint"
	predWeld.Part0 = root
	predWeld.Part1 = tRoot
	predWeld.C0 = CFrame.new(0, 0, -2.5) * CFrame.Angles(0, math.rad(180), 0)
	predWeld.Parent = root

	local animHandler = GetAnimHandler()
	if animHandler and gripAnim then
		animHandler:LoadAnimation(gripAnim)
		animHandler:ConnectToStopped("Gripping", function()
			self:StopGrip()
		end)
		animHandler:PlayAnimation("Gripping", 1, 0.1, 1)
	end

	Network:SendAction("Combat", "Execute", {
		Category = "interactions",
		Style = "Execute",
		Timestamp = Workspace:GetServerTimeNow(),
		ClientTick = now,
		TargetId = targetId,
		TargetInstance = target,
		ClientCFrame = root.CFrame,
		ClientPosition = root.Position,
	})

	task.delay(REQUEST_TIMEOUT, function()
		if lastRequestTime == now and StateManager:GetClientState("Gripping") then
			self:StopGrip()
		end
	end)
end

StateManager.ReconciliationSignal:Connect(function(reconcileType, data, isMine, isAction)
	if not isMine or not isAction or reconcileType ~= "Action" then return end

	if data.ActionName == "Execute" then
		if data.ActionType == "Confirm" then
			lastRequestTime = 0 

			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root then
				local predWeld = root:FindFirstChild("PredictiveExecuteJoint")
				if predWeld then predWeld:Destroy() end
			end

			if player.Character and data.ConfirmedCFrame then
				player.Character:PivotTo(data.ConfirmedCFrame)
			end

		elseif data.ActionType == "Cancel" then
			Execute:StopGrip()
		end
	end
end)

StateManager:OnState(function(stateName, value, isAdded)
	if (stateName == "Stunned" or stateName == "Action") and isAdded then
		if StateManager:GetClientState("Gripping") and stateName == "Stunned" then
			Execute:StopGrip()
		end
	end
end)

return Execute
