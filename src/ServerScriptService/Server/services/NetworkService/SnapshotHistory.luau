--!strict

local Workspace = game:GetService("Workspace")

local MAX_HISTORY_SECONDS = 2.5
local MAX_SNAPS_PER_PLAYER = 512

export type SMStates = { [string]: any }

export type AnimationEntry = {
	AnimationId: string?,
	TrackId: string?,
	Speed: number?,
	StartTime: number?,
}

export type Snapshot = {
	tick: number,
	t: number,
	cframe: CFrame,
	pos: Vector3,
	vel: Vector3,
	angVel: Vector3,
	rotY: number,
	humState: Enum.HumanoidStateType,
	floorMat: Enum.Material,
	walkSpeed: number,
	authSpeed: number,
	health: number,
	maxHealth: number,
	inAir: boolean,
	isClimbing: boolean,
	isRagdolled: boolean,
	isGrounded: boolean,
	isMoving: boolean,
	smStates: SMStates,
	revision: number,

	animations: { [string]: AnimationEntry },
	animationTags: { string },
}

type SnapList = { Snapshot }

local _histories: { [Player]: SnapList } = {}

local SnapshotHistory = {}

function SnapshotHistory.Capture(
	player: Player,
	root: BasePart,
	hum: Humanoid,
	smStates: { [string]: { Value: any } },
	tick: number,
	authSpeed: number,
	revision: number,
	persistentActions: { [string]: any }?
): Snapshot
	local t = Workspace:GetServerTimeNow()
	local cf = root.CFrame
	local lv = root.AssemblyLinearVelocity
	local av = root.AssemblyAngularVelocity
	local humSt = hum:GetState()
	local floor = hum.FloorMaterial
	local inAir = floor == Enum.Material.Air

	local smCopy: SMStates = {}
	for k, v in pairs(smStates) do
		smCopy[k] = v.Value
	end

	local anims: { [string]: AnimationEntry } = {}
	local tags: { string } = {}

	if persistentActions then
		for actionType, entry in pairs(persistentActions) do
			if entry.Animation then
				local anim = entry.Animation

				anims[actionType] = {
					AnimationId = anim.AnimationId,
					TrackId = anim.TrackId,
					Speed = anim.Speed,
					StartTime = anim.StartServerTime,
				}

				if anim.TrackId then
					table.insert(tags, anim.TrackId)
				end
			end
		end
	end

	local snap: Snapshot = {
		tick = tick,
		t = t,
		cframe = cf,
		pos = cf.Position,
		vel = lv,
		angVel = av,
		rotY = math.atan2(-cf.LookVector.Z, cf.LookVector.X) - math.pi / 2,
		humState = humSt,
		floorMat = floor,
		walkSpeed = hum.WalkSpeed,
		authSpeed = authSpeed,
		health = hum.Health,
		maxHealth = hum.MaxHealth,
		inAir = inAir,
		isClimbing = humSt == Enum.HumanoidStateType.Climbing,
		isRagdolled = smCopy["Ragdoll"] == true,
		isGrounded = not inAir,
		isMoving = Vector3.new(lv.X, 0, lv.Z).Magnitude > 0.5,
		smStates = smCopy,
		revision = revision,
		animations = anims,
		animationTags = tags,
	}

	local list = _histories[player]
	if not list then
		list = {}
		_histories[player] = list
	end

	list[#list + 1] = snap

	local cutoff = t - MAX_HISTORY_SECONDS

	local i = 1
	while i <= #list and list[i].t < cutoff do
		i += 1
	end

	if i > 1 then
		table.move(list, i, #list, 1)
		for j = #list, #list - (i - 2), -1 do
			list[j] = nil
		end
	end

	if #list > MAX_SNAPS_PER_PLAYER then
		local startIndex = #list - MAX_SNAPS_PER_PLAYER + 1
		table.move(list, startIndex, #list, 1)
		for j = MAX_SNAPS_PER_PLAYER + 1, #list do
			list[j] = nil
		end
	end

	return snap
end

function SnapshotHistory.GetClosestBefore(player: Player, serverTime: number): Snapshot?
	local list = _histories[player]
	if not list or #list == 0 then return nil end

	for i = #list, 1, -1 do
		local s = list[i]
		if s.t <= serverTime then
			return s
		end
	end

	return list[1]
end

function SnapshotHistory.GetAt(player: Player, serverTime: number): Snapshot?
	local list = _histories[player]
	if not list or #list == 0 then return nil end

	local a = SnapshotHistory.GetClosestBefore(player, serverTime)
	if not a then return nil end

	local b: Snapshot? = nil
	for i = 1, #list do
		if list[i].t > serverTime then
			b = list[i]
			break
		end
	end

	if not b then return a end

	local span = b.t - a.t
	if span <= 0 then return a end

	local alpha = math.clamp((serverTime - a.t) / span, 0, 1)

	return {
		tick = a.tick,
		t = serverTime,
		cframe = a.cframe:Lerp(b.cframe, alpha),
		pos = a.pos:Lerp(b.pos, alpha),
		vel = a.vel:Lerp(b.vel, alpha),
		angVel = a.angVel:Lerp(b.angVel, alpha),
		rotY = a.rotY + (b.rotY - a.rotY) * alpha,
		humState = a.humState,
		floorMat = a.floorMat,
		walkSpeed = a.walkSpeed,
		authSpeed = a.authSpeed,
		health = a.health,
		maxHealth = a.maxHealth,
		inAir = a.inAir,
		isClimbing = a.isClimbing,
		isRagdolled = a.isRagdolled,
		isGrounded = a.isGrounded,
		isMoving = a.isMoving,
		smStates = a.smStates,
		revision = a.revision,

		animations = a.animations,
		animationTags = a.animationTags,
	}
end

function SnapshotHistory.GetAtTick(player: Player, targetTick: number): Snapshot?
	local list = _histories[player]
	if not list then return nil end

	for i = #list, 1, -1 do
		local snap = list[i]
		if snap.tick == targetTick then
			return snap
		elseif snap.tick < targetTick then
			return snap
		end
	end

	return nil
end

function SnapshotHistory.GetLatest(player: Player): Snapshot?
	local list = _histories[player]
	if not list or #list == 0 then
		return nil
	end

	return list[#list]
end

function SnapshotHistory.Clear(player: Player)
	_histories[player] = nil
end

return SnapshotHistory