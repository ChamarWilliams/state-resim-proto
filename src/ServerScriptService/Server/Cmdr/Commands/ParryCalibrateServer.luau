--!strict

local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local NetworkService = require(ServerScriptService.Server.services.NetworkService.server)
local NPCVanguard = require(ServerScriptService.Server.npc.npcActions.form.NPCVanguard)
local NPCSingleEquip = require(ServerScriptService.Server.npc.npcActions.equip.NPCSingleEquip)
local NPCProfiles = require(ServerScriptService.Server.npc.NPCProfiles)
local NPCConfig = require(ServerScriptService.Server.npc.NPCConfig)
local ParryTuning = require(ServerScriptService.Server.services.combat.ParryTuning)
local Vanguard = require(ServerScriptService.Server.processors.styles.forms["Vanguard"])
local Remote = require(ServerScriptService.Server.services.NetworkService.network.remotes)

local PING_STEP_MS = 20
local MAX_PING_MS = 500
local MAX_ADJUST_ATTEMPTS = 10
local ADJUST_STEP_MS = 20
local ATTACK_COOLDOWN_WAIT = 0.8
local RESULT_WAIT_BASE = 1.3

local function createDummy(playerRoot: BasePart): Model?
	local aliveFolder = Workspace:FindFirstChild("Alive")
	if not aliveFolder then return nil end

	local existing = aliveFolder:FindFirstChild("PARRY_CALIBRATION_DUMMY")
	if existing then
		existing:Destroy()
	end

	local assetsFolder = ServerStorage:FindFirstChild("Assets")
	local template = assetsFolder and assetsFolder:FindFirstChild("NPC")
	if not template or not template:IsA("Model") then return nil end

	local model = template:Clone()
	model.Name = "PARRY_CALIBRATION_DUMMY"
	model:PivotTo(playerRoot.CFrame * CFrame.new(0, 0, -6))
	model.Parent = aliveFolder

	local config = NPCConfig.Resolve({
		Name = model.Name,
		Form = "Vanguard",
		DashType = "NormalDash",
		ForceAbilities = {},
		DataPreset = "Order",
	})
	local npcObj = NPCProfiles["Passive"].new(model, config)
	npcObj:Start()
	task.wait(1)

	NPCSingleEquip.RequestEquip(model, "Primary")
	NPCSingleEquip.RequestIgnite(model)
	task.wait(0.2)

	return model
end

local function getCurveShiftMs(pingMs: number): number
	local curve = ParryTuning.GetCurve()
	for _, point in ipairs(curve.Points) do
		if math.floor((tonumber(point.PingMs) or 0) + 0.5) == pingMs then
			return (tonumber(point.Value) or 0) * 1000
		end
	end
	return 0
end

local function testOnce(executor: Player, dummy: Model, hum: Humanoid, armEvent: RemoteEvent, waitSeconds: number): boolean
	hum.Health = hum.MaxHealth
	task.wait(0.05)

	armEvent:FireClient(executor, dummy)
	task.wait(0.1)

	NPCVanguard.LightAttack(dummy)
	task.wait(waitSeconds)

	local succeeded = hum.Health >= hum.MaxHealth
	hum.Health = hum.MaxHealth
	return succeeded
end

return function(context): string
	if not RunService:IsStudio() then
		return "Error: ParryCalibrate is a Studio-only debug tool."
	end

	local executor = context.Executor
	if not executor then
		return "Error: No executor found."
	end

	local character = executor.Character
	if not character then
		return "Error: Your character is not loaded."
	end

	local hum = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not root then
		return "Error: Missing Humanoid or HumanoidRootPart."
	end

	local dummy = createDummy(root)
	if not dummy then
		return "Error: Could not create a test dummy (missing ServerStorage.Assets.NPC or Workspace.Alive)."
	end

	local dummyRoot = dummy:FindFirstChild("HumanoidRootPart") :: BasePart?
	if dummyRoot then
		dummyRoot.CFrame = CFrame.lookAt(root.Position + (root.CFrame.LookVector * 6), root.Position)
	end

	local armEvent = Remote:GetEvent("ParryCalibrateArm")

	local lines = {}
	local pingMs = 0

	while pingMs <= MAX_PING_MS do
		NetworkService.CombatConfig.DebugRTTOverrideMs = (pingMs > 0) and pingMs or nil
		NetworkService:SendCombatConfig(nil)
		task.wait(0.2)

		local measuredRttMs = math.floor((Vanguard.DebugGetMeasuredRTT(NetworkService, executor) * 1000) + 0.5)
		local waitSeconds = RESULT_WAIT_BASE + (pingMs / 1000)

		local succeededOnAttempt = nil
		for attempt = 1, MAX_ADJUST_ATTEMPTS do
			local succeeded = testOnce(executor, dummy, hum, armEvent, waitSeconds)
			if succeeded then
				succeededOnAttempt = attempt
				break
			end

			local currentShiftMs = getCurveShiftMs(measuredRttMs)
			ParryTuning.SetPoint(NetworkService, measuredRttMs, currentShiftMs + ADJUST_STEP_MS)
			task.wait(0.3)
			task.wait(ATTACK_COOLDOWN_WAIT)
		end

		table.insert(lines, ("requested %dms -> measured %dms -> %s (curve shift %.0fms)"):format(
			pingMs,
			measuredRttMs,
			succeededOnAttempt and ("passed on attempt " .. succeededOnAttempt) or ("gave up after " .. MAX_ADJUST_ATTEMPTS .. " attempts"),
			getCurveShiftMs(measuredRttMs)
		))

		if not succeededOnAttempt then
			break
		end

		pingMs += PING_STEP_MS
	end

	NetworkService.CombatConfig.DebugRTTOverrideMs = nil
	NetworkService:SendCombatConfig(nil)
	hum.Health = hum.MaxHealth

	return table.concat(lines, "\n")
end
