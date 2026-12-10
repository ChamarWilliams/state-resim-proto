--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")

local StateManager = require(ReplicatedStorage.Shared.state.StateManager)
local DataService = require(ServerScriptService.Server.services.data.data)
local NPCRegistry = require(ServerScriptService.Server.npc.NPCRegistry)

local DamageTracker = {}

type EntityInfo = {
	Id: string,
	UserId: number?,
	FirstName: string?,
	Surname: string?,
	PlayerName: string?,
	IsPlayer: boolean,
	Slot: number?
}

type DamageEntry = {
	Damage: number,
	LastHit: number,
}

type GripEntry = {
	Attacker: string,
	Time: number,
}

type DeathData = {
	Killer: EntityInfo?,
	Victim: EntityInfo?,
	TopDamage: EntityInfo?,
	LastHit: EntityInfo?,
	Grip: EntityInfo?,
	AssistList: {EntityInfo},
	Time: number,
}

type VictimData = {
	DamageMap: { [string]: DamageEntry },
	LastHitTime: number,
	LastGrip: GripEntry?,
	TimeoutThread: thread?,
}

local DAMAGE_TIMEOUT = 60
local Data: { [string]: VictimData } = {}
local LastDeathData: { [string]: DeathData } = {}
local DefaultFunctions = ReplicatedStorage.Remotes:WaitForChild("DefaultFunctions")

local function GetId(character: Model): string
	return character:GetAttribute("NPC_GUID") or character.Name
end

local GetCharacterEntityInfo: ((character: Model) -> EntityInfo)

local function GetEntityInfo(identifier: string): EntityInfo
	local player = Players:FindFirstChild(identifier)

	if player then
		local charData = DataService:GetActiveCharacterData(player)
		return {
			Id = identifier,
			UserId = player.UserId,
			FirstName = charData and charData.Info.Name or identifier,
			Surname = charData and charData.Info.Surname or "",
			PlayerName = player.Name,
			IsPlayer = true,
			Slot = 1,
		}
	end

	local npc = NPCRegistry.GetById(identifier)
	if npc and npc.Model then
		return GetCharacterEntityInfo(npc.Model)
	end

	return {
		Id = identifier,
		UserId = nil,
		FirstName = identifier,
		Surname = nil,
		PlayerName = nil,
		IsPlayer = false,
		Slot = nil,
	}
end

GetCharacterEntityInfo = function(character: Model): EntityInfo
	local id = GetId(character)
	local player = Players:FindFirstChild(id)
	if player then
		return GetEntityInfo(id)
	end

	return {
		Id = id,
		UserId = nil,
		FirstName = character:GetAttribute("Name") or character:GetAttribute("FirstName") or character.Name,
		Surname = character:GetAttribute("Surname"),
		PlayerName = nil,
		IsPlayer = false,
		Slot = nil,
	}
end

local function GetPlayerFromIdentifier(identifier: string?): Player?
	if not identifier then
		return nil
	end

	return Players:FindFirstChild(identifier)
end

local function GetOrCreateVictim(victimId: string): VictimData
	if not Data[victimId] then
		Data[victimId] = {
			DamageMap = {},
			LastHitTime = 0,
			LastGrip = nil,
			TimeoutThread = nil,
		}
	end
	return Data[victimId]
end

local function StartTimeout(victim: Model, victimId: string)
	local victimData = Data[victimId]
	if not victimData then return end

	if victimData.TimeoutThread then
		pcall(task.cancel, victimData.TimeoutThread)
	end

	victimData.TimeoutThread = task.delay(DAMAGE_TIMEOUT, function()
		if Data[victimId] then
			DamageTracker:Clear(victim, false)
		end
	end)
end

function DamageTracker:RecordDamage(victim: Model, attacker: Model, damage: number)
	if damage <= 0 then return end

	local victimId = GetId(victim)
	local attackerId = GetId(attacker)

	local victimData = GetOrCreateVictim(victimId)
	local now = os.clock()

	local entry = victimData.DamageMap[attackerId]
	if not entry then
		entry = { Damage = 0, LastHit = now }
		victimData.DamageMap[attackerId] = entry
	end

	entry.Damage += damage
	entry.LastHit = now
	victimData.LastHitTime = now

	StartTimeout(victim, victimId)
end

function DamageTracker:RecordGrip(victim: Model, attacker: Model)
	local victimId = GetId(victim)
	local attackerId = GetId(attacker)

	local victimData = GetOrCreateVictim(victimId)

	victimData.LastGrip = {
		Attacker = attackerId,
		Time = os.clock(),
	}

	StartTimeout(victim, victimId)
end

function DamageTracker:GetTopAttacker(victim: Model): string?
	local victimData = Data[GetId(victim)]
	if not victimData then return nil end

	local top, max = nil, 0
	for attackerId, entry in pairs(victimData.DamageMap) do
		if entry.Damage > max then
			max = entry.Damage
			top = attackerId
		end
	end

	return top
end

function DamageTracker:GetLastAttacker(victim: Model): string?
	local victimData = Data[GetId(victim)]
	if not victimData then return nil end

	local last, latest = nil, 0
	for attackerId, entry in pairs(victimData.DamageMap) do
		if entry.LastHit > latest then
			latest = entry.LastHit
			last = attackerId
		end
	end

	return last
end

function DamageTracker:GetAssistList(victim: Model): {string}
	local victimData = Data[GetId(victim)]
	if not victimData then return {} end

	local assists = {}
	for attackerId in pairs(victimData.DamageMap) do
		table.insert(assists, attackerId)
	end

	return assists
end

function DamageTracker:GetLastGrip(victim: Model): string?
	local victimData = Data[GetId(victim)]
	return victimData and victimData.LastGrip and victimData.LastGrip.Attacker or nil
end

function DamageTracker:GetKiller(victim: Model): string?
	return self:GetLastGrip(victim)
		or self:GetLastAttacker(victim)
		or self:GetTopAttacker(victim)
end

function DamageTracker:CaptureDeath(victim: Model)
	local victimId = GetId(victim)
	local victimData = Data[victimId]
	if not victimData then return end

	local killerId = self:GetKiller(victim)
	local topId = self:GetTopAttacker(victim)
	local lastId = self:GetLastAttacker(victim)
	local gripId = self:GetLastGrip(victim)

	local rawAssists = self:GetAssistList(victim)
	local assistInfos = {}

	for _, id in ipairs(rawAssists) do
		table.insert(assistInfos, GetEntityInfo(id))
	end

	LastDeathData[victimId] = {
		Killer = killerId and GetEntityInfo(killerId) or nil,
		Victim = GetCharacterEntityInfo(victim),
		TopDamage = topId and GetEntityInfo(topId) or nil,
		LastHit = lastId and GetEntityInfo(lastId) or nil,
		Grip = gripId and GetEntityInfo(gripId) or nil,
		AssistList = assistInfos,
		Time = os.clock(),
	}

	local killerPlayer = GetPlayerFromIdentifier(killerId)
	if killerPlayer and killerId ~= victimId then
		DefaultFunctions:FireClient(killerPlayer, "KillConfirmed", LastDeathData[victimId])
	end
end

function DamageTracker:GetDeathData(victim: Model): DeathData?
	local victimId = GetId(victim)
	if not LastDeathData[victimId] then
		local humanoid = victim:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health <= 0 then
			self:CaptureDeath(victim)
		end
	end
	return LastDeathData[victimId]
end

function DamageTracker:Clear(victim: Model, shouldCancelThread: boolean?)
	local victimId = GetId(victim)

	local victimData = Data[victimId]
	if victimData and victimData.TimeoutThread and shouldCancelThread ~= false then
		pcall(task.cancel, victimData.TimeoutThread)
	end

	Data[victimId] = nil
end

function DamageTracker:BindCharacter(character: Model)
	local victimId = GetId(character)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.Died:Connect(function()
			DamageTracker:CaptureDeath(character)
		end)
	end

	if StateManager.OnStateRemoved then
		StateManager:OnStateRemoved(victimId, "CombatTag", function()
			DamageTracker:Clear(character)
		end)
	end

	character.AncestryChanged:Connect(function(_, parent)
		if not parent then
			task.delay(1, function() 
				Data[victimId] = nil
				LastDeathData[victimId] = nil
			end)
		end
	end)
end

return DamageTracker
