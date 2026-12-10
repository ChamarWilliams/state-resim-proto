--!strict

--| Services |--
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

--| Tables |--
local Cooldowns = {}

--| Types |--
type CooldownEntry = {
	startTime: number,
	endTime: number,
	duration: number,
}

type CooldownBucket = {
	[string]: CooldownEntry,
}

--| Variables |--
local buckets: {[string]: CooldownBucket} = {}

--| Constants |--
local LOCAL_SCOPE = "_local"

--| Local Functions |--
local function now(): number
	if RunService:IsClient() then
		return Workspace:GetServerTimeNow()
	end

	return Workspace:GetServerTimeNow()
end

local function scopeKey(owner: any?): string
	if owner == nil then
		return LOCAL_SCOPE
	end

	if typeof(owner) == "Instance" and owner:IsA("Player") then
		return "player:" .. tostring(owner.UserId)
	end

	if typeof(owner) == "Instance" then
		return owner:GetFullName()
	end

	return tostring(owner)
end

local function getBucket(owner: any?): CooldownBucket
	local key = scopeKey(owner)
	local bucket = buckets[key]
	if not bucket then
		bucket = {}
		buckets[key] = bucket
	end
	return bucket
end

local function getEntry(owner: any?, actionName: string, atTime: number?): CooldownEntry?
	local bucket = buckets[scopeKey(owner)]
	local entry = bucket and bucket[actionName]
	if not entry then
		return nil
	end

	local t = atTime or now()
	if t >= entry.endTime then
		bucket[actionName] = nil
		return nil
	end

	return entry
end

local function localPlayer(): Player?
	if not RunService:IsClient() then
		return nil
	end

	return Players.LocalPlayer
end

--| Module Functions |--
function Cooldowns:GetNow(): number
	return now()
end

function Cooldowns:SetNow(owner: any?, actionName: string, startTime: number, duration: number)
	local safeDuration = math.max(tonumber(duration) or 0, 0)
	local bucket = getBucket(owner)
	if safeDuration <= 0 then
		bucket[actionName] = nil
		return
	end

	bucket[actionName] = {
		startTime = startTime,
		endTime = startTime + safeDuration,
		duration = safeDuration,
	}
end

function Cooldowns:Set(owner: any?, actionName: string, duration: number, atTime: number?)
	self:SetNow(owner, actionName, atTime or now(), duration)
end

function Cooldowns:Start(owner: any?, actionName: string, duration: number, atTime: number?)
	self:Set(owner, actionName, duration, atTime)
end

function Cooldowns:Has(owner: any?, actionName: string, atTime: number?): boolean
	return getEntry(owner, actionName, atTime) ~= nil
end

function Cooldowns:GetRemaining(owner: any?, actionName: string, atTime: number?): number
	local entry = getEntry(owner, actionName, atTime)
	if not entry then
		return 0
	end

	return math.max(0, entry.endTime - (atTime or now()))
end

function Cooldowns:GetDuration(owner: any?, actionName: string): number
	local bucket = buckets[scopeKey(owner)]
	local entry = bucket and bucket[actionName]
	return entry and entry.duration or 0
end

function Cooldowns:GetProgress(owner: any?, actionName: string, atTime: number?): number
	local entry = getEntry(owner, actionName, atTime)
	if not entry then
		return 1
	end

	if entry.duration <= 0 then
		self:Clear(owner, actionName)
		return 1
	end

	return math.clamp(((atTime or now()) - entry.startTime) / entry.duration, 0, 1)
end

function Cooldowns:GetPercent(owner: any?, actionName: string, atTime: number?): number
	return self:GetProgress(owner, actionName, atTime)
end

function Cooldowns:GetFill(owner: any?, actionName: string, atTime: number?): number
	return 1 - self:GetProgress(owner, actionName, atTime)
end

function Cooldowns:GetEntry(owner: any?, actionName: string, atTime: number?): CooldownEntry?
	local entry = getEntry(owner, actionName, atTime)
	return entry and table.clone(entry) or nil
end

function Cooldowns:Clear(owner: any?, actionName: string)
	local bucket = buckets[scopeKey(owner)]
	if bucket then
		bucket[actionName] = nil
	end
end

function Cooldowns:ClearAll(owner: any?)
	buckets[scopeKey(owner)] = nil
end

function Cooldowns:Snapshot(owner: any?, atTime: number?): {[string]: CooldownEntry}
	local bucket = buckets[scopeKey(owner)]
	local snapshot: {[string]: CooldownEntry} = {}
	if not bucket then
		return snapshot
	end

	for actionName, entry in pairs(bucket) do
		if getEntry(owner, actionName, atTime) then
			snapshot[actionName] = table.clone(entry)
		end
	end

	return snapshot
end

function Cooldowns:IsOnCooldown(actionName: string): boolean
	return self:Has(localPlayer() or LOCAL_SCOPE, actionName)
end

function Cooldowns:StartCooldown(actionName: string, duration: number, atTime: number?)
	self:Set(localPlayer() or LOCAL_SCOPE, actionName, duration, atTime)
end

function Cooldowns:GetLocalRemaining(actionName: string): number
	return self:GetRemaining(localPlayer() or LOCAL_SCOPE, actionName)
end

function Cooldowns:GetLocalProgress(actionName: string): number
	return self:GetProgress(localPlayer() or LOCAL_SCOPE, actionName)
end

function Cooldowns:ClearLocal(actionName: string)
	self:Clear(localPlayer() or LOCAL_SCOPE, actionName)
end

Players.PlayerRemoving:Connect(function(player)
	Cooldowns:ClearAll(player)
end)

return Cooldowns
