--!strict
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CombatantUtil = require(ReplicatedStorage.Shared.combat.CombatantUtil)

local ServerNetworkService = nil
local NPCRegistry = nil
if RunService:IsServer() then
	NPCRegistry = require(ServerScriptService.Server.npc.NPCRegistry)
end

local SharedHitbox = {}
SharedHitbox.__index = SharedHitbox

local NPC_TAG = "NPC"

local function CheckIntersection(cf1: CFrame, size1: Vector3, cf2: CFrame, size2: Vector3)
	local pos1, pos2 = cf1.Position, cf2.Position
	local r1, r2 = size1 / 2, size2 / 2

	local axes = {
		cf1.RightVector, cf1.UpVector, cf1.LookVector,
		cf2.RightVector, cf2.UpVector, cf2.LookVector,
		cf1.RightVector:Cross(cf2.RightVector),
		cf1.RightVector:Cross(cf2.UpVector),
		cf1.RightVector:Cross(cf2.LookVector),
		cf1.UpVector:Cross(cf2.RightVector),
		cf1.UpVector:Cross(cf2.UpVector),
		cf1.UpVector:Cross(cf2.LookVector),
		cf1.LookVector:Cross(cf2.RightVector),
		cf1.LookVector:Cross(cf2.UpVector),
		cf1.LookVector:Cross(cf2.LookVector),
	}

	for _, axis in ipairs(axes) do
		if axis.Magnitude > 0.001 then
			axis = axis.Unit

			local p1 =
				math.abs(cf1.RightVector:Dot(axis) * r1.X) +
				math.abs(cf1.UpVector:Dot(axis) * r1.Y) +
				math.abs(cf1.LookVector:Dot(axis) * r1.Z)

			local p2 =
				math.abs(cf2.RightVector:Dot(axis) * r2.X) +
				math.abs(cf2.UpVector:Dot(axis) * r2.Y) +
				math.abs(cf2.LookVector:Dot(axis) * r2.Z)

			local dist = math.abs((pos2 - pos1):Dot(axis))

			if dist > p1 + p2 then
				return false
			end
		end
	end

	return true
end

function SharedHitbox.new()
	local self = setmetatable({}, SharedHitbox)
	self.DebugMode = false
	return self
end

function SharedHitbox:GetEntitySnapshot(char, targetTick)
	if not ServerNetworkService then
		ServerNetworkService = require(ServerScriptService.Server.services.NetworkService.server)
	end

	local player = Players:GetPlayerFromCharacter(char)
	if not player then return nil end

	local buffer = ServerNetworkService.StateBuffers[player]
	if not buffer then return nil end

	local currentTick = ServerNetworkService.CurrentTick

	local function FindBestTick(buf, t, cur)
		if buf[t] then return t end

		local MAX_SCAN = 10

		for i = 1, MAX_SCAN do
			local down = t - i
			if down >= 0 and buf[down] then return down end
		end

		for i = 1, MAX_SCAN do
			local up = t + i
			if up <= cur and buf[up] then return up end
		end

		if buf[cur] then return cur end
		return nil
	end

	local bestTick = FindBestTick(buffer, targetTick, currentTick)
	if not bestTick then return nil end

	local data = buffer[bestTick]
	if not data then return nil end

	local hrp = char:FindFirstChild("HumanoidRootPart")
	if not hrp then return nil end

	return {
		Time = bestTick,
		CFrame = data.cframe,
		Size = hrp.Size,
		States = data.serverHistory,
	}
end

function SharedHitbox:Visualize(cframe, size, color, duration)
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.Material = Enum.Material.Neon
	part.Color = color or Color3.new(1, 0, 0)
	part.Transparency = 0.6
	part.Size = size
	part.CFrame = cframe
	part.Parent = workspace:FindFirstChild("Debris") or workspace

	game.Debris:AddItem(part, duration or 0.1)
end

local function IsValidCombatTarget(model: Model, attacker: Model?): boolean
	if not model or model == attacker then return false end

	local hum = model:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then return false end

	if Players:GetPlayerFromCharacter(model) then
		return true
	end

	if RunService:IsServer() then
		return NPCRegistry ~= nil and NPCRegistry.IsNPC(model)
	end

	return CombatantUtil.IsNPC(model) or CollectionService:HasTag(model, NPC_TAG)
end

local function BuildHitEntry(model: Model, snapshot: any?)
	local player = Players:GetPlayerFromCharacter(model)
	local isNPC = player == nil and CombatantUtil.IsNPC(model)

	return {
		Model = model,
		Player = player,
		NPC = isNPC and model or nil,
		IsNPC = isNPC,
		Snapshot = snapshot or { States = {} },
	}
end

local function GetNPCModels(): {Model}
	if not RunService:IsServer() then
		local out = {}
		for _, npc in ipairs(CollectionService:GetTagged(NPC_TAG)) do
			if npc:IsA("Model") then
				table.insert(out, npc)
			end
		end
		return out
	end

	local out = {}
	if NPCRegistry then
		for _, npc in pairs(NPCRegistry.GetAll()) do
			if npc and npc.Model then
				table.insert(out, npc.Model)
			end
		end
	end
	return out
end

function SharedHitbox:CreateHitbox(attacker, params)
	local root = attacker:FindFirstChild("HumanoidRootPart")
	if not root then return {} end

	local offset = params.Offset or Vector3.new(0, 0, -3)
	local size = params.Size or Vector3.new(4, 4, 4)
	local targetTick = params.Tick
	local visualize = params.Visualize or self.DebugMode
	local explicitCFrame = params.CFrame

	local hits = {}
	local processed = {}

	if RunService:IsClient() or not targetTick then
		local hitboxCFrame = explicitCFrame or (root.CFrame * CFrame.new(offset))

		if visualize then
			local color = RunService:IsServer() and Color3.new(0, 0, 1) or Color3.new(0, 1, 0)
			self:Visualize(hitboxCFrame, size, color)
		end

		local overlapParams = OverlapParams.new()
		overlapParams.FilterDescendantsInstances = { attacker }
		overlapParams.FilterType = Enum.RaycastFilterType.Exclude

		local parts = workspace:GetPartBoundsInBox(hitboxCFrame, size, overlapParams)

		for _, part in ipairs(parts) do
			local model = part:FindFirstAncestorOfClass("Model")
			if model and not processed[model] and IsValidCombatTarget(model, attacker) then
				processed[model] = true
				table.insert(hits, BuildHitEntry(model, { States = {} }))
			end
		end

		return hits
	end

	local attackerSnap = self:GetEntitySnapshot(attacker, targetTick)
	local attackerCF = explicitCFrame or (attackerSnap and attackerSnap.CFrame) or root.CFrame
	local hitboxCFrame = explicitCFrame or (attackerCF * CFrame.new(offset))

	if visualize then
		self:Visualize(hitboxCFrame, size, Color3.new(1, 1, 0))
	end

	for _, targetPlayer in ipairs(Players:GetPlayers()) do
		local targetChar = targetPlayer.Character
		if not targetChar or targetChar == attacker then continue end

		local snapshot = self:GetEntitySnapshot(targetChar, targetTick)
		if snapshot and CheckIntersection(hitboxCFrame, size, snapshot.CFrame, snapshot.Size) then
			if visualize then
				self:Visualize(snapshot.CFrame, snapshot.Size, Color3.new(1, 0, 0), 0.5)
			end

			processed[targetChar] = true
			table.insert(hits, BuildHitEntry(targetChar, snapshot))
		end
	end

	for _, npc in ipairs(GetNPCModels()) do
		if npc == attacker or processed[npc] then continue end
		local hrp = npc:FindFirstChild("HumanoidRootPart")
		local hum = npc:FindFirstChildOfClass("Humanoid")
		if hrp and hum and hum.Health > 0 then
			local snapshot = { CFrame = hrp.CFrame, Size = hrp.Size, States = {} }
			if CheckIntersection(hitboxCFrame, size, hrp.CFrame, hrp.Size) then
				processed[npc] = true
				table.insert(hits, BuildHitEntry(npc, snapshot))
			end
		end
	end

	return hits
end

return SharedHitbox