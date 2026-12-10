--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")

local SaberColors = require(ReplicatedStorage.Shared.metaData.data.sabercolor)
local WeaponInfo = require(ReplicatedStorage.Shared.metaData.data.weapons)
local weaponData = require(ReplicatedStorage.Shared.metaData.weaponData)
local SoundManager = require(ReplicatedStorage.Shared.audio.sound)

local EnergyBladeFX = {}
local ActiveReactionTracks: {[Model]: {[string]: AnimationTrack}} = setmetatable({}, { __mode = "k" }) :: any

type FXData = {
	Type: string,
	WeaponID: any?,
	AttackerWeaponID: any?,
	WeaponType: any?,
	Form: any?,
	DataSync: any?,
	Color: any?,
	Stance: any?,
	Slot: any?,
	WeaponModelName: any?,
	Perilous: any?,
	Attacker: any?,
	ExcludePlayer: Player?,
	Elapsed: number?,
	Instant: boolean?,
	NoSound: boolean?,
}

local function NormalizeFXData(raw: any): FXData
	local d = (typeof(raw) == "table") and raw or {}
	local fxType = tostring(d.Type or d.ActionName or d.Action or d.FXType or "")

	if fxType == "Igniting" or fxType == "Ignition" then
		fxType = "Ignite"
	elseif fxType == "Deignite" or fxType == "DeIgniting" or fxType == "DeIgnition" or fxType == "Extinguish" then
		fxType = "DeIgnite"
	end

	local out: FXData = {
		Type = fxType,
		WeaponID = d.WeaponID or d.DefenderWeaponID or d.DefWeaponID,
		AttackerWeaponID = d.AttackerWeaponID or d.AttWeaponID,
		WeaponType = d.WeaponType or d.DamageType,
		Form = d.Form or d.CurrentForm,
		DataSync = d.DataSync or d.Sync or d.Variant,
		Color = d.Color or d.SaberColor,
		Stance = d.Stance or d.Grip or d.Mode,
		Slot = d.Slot,
		WeaponModelName = d.WeaponModelName or d.WeaponName or d.ModelName,
		Perilous = d.Perilous or d.IsPerilous,
		Attacker = d.Attacker,
		ExcludePlayer = d.ExcludePlayer,
		Elapsed = tonumber(d.Elapsed),
		Instant = d.Instant == true,
		NoSound = d.NoSound == true,
	}
	return out
end

local function StopAttackTracks(animator: Animator)
	for _, t in ipairs(animator:GetPlayingAnimationTracks()) do
		local pr = t.Priority

		if pr == Enum.AnimationPriority.Action
			or pr == Enum.AnimationPriority.Action2
			or pr == Enum.AnimationPriority.Action3
			or pr == Enum.AnimationPriority.Action4 then
			t:Stop(0.05)
		end
	end
end

local function GetCombatAnimator(character: Model, humanoid: Humanoid): Animator?
	local animator = humanoid:FindFirstChild("ClientAnimator")
	if animator and animator:IsA("Animator") then
		return animator
	end

	return humanoid:FindFirstChildOfClass("Animator")
end

local function PlayReactionTrack(
	character: Model,
	animation: Instance?,
	reactionKey: string,
	priority: Enum.AnimationPriority,
	fadeTime: number?,
	stopActions: boolean?
): AnimationTrack?
	if not animation or not animation:IsA("Animation") then
		return nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end

	local animator = GetCombatAnimator(character, humanoid)
	if not animator then
		return nil
	end

	if stopActions then
		StopAttackTracks(animator)
	end

	local bucket = ActiveReactionTracks[character]
	if not bucket then
		bucket = {}
		ActiveReactionTracks[character] = bucket
	end

	local existing = bucket[reactionKey]
	if existing then
		existing:Stop(0.03)
		pcall(function()
			existing:Destroy()
		end)
		bucket[reactionKey] = nil
	end

	local ok, trackOrErr = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	if not ok then
		warn("[EnergyBladeFX] Failed to load reaction animation:", animation:GetFullName(), trackOrErr)
		return nil
	end

	local track = trackOrErr :: AnimationTrack
	track.Priority = priority
	track.Looped = false
	track:Play(fadeTime or 0.05)

	bucket[reactionKey] = track
	track.Stopped:Connect(function()
		if bucket[reactionKey] == track then
			bucket[reactionKey] = nil
		end

		task.delay(0.25, function()
			pcall(function()
				track:Destroy()
			end)
		end)
	end)

	return track
end

local function GetNeutralContactCF(defenderRoot: BasePart, attacker: Model?)
	local base = defenderRoot.CFrame
	local forward = base.LookVector

	if attacker then
		local aRoot = attacker:FindFirstChild("HumanoidRootPart")
		if aRoot then
			local dir = (aRoot.Position - defenderRoot.Position)
			if dir.Magnitude > 0.001 then
				forward = dir.Unit
			end
		end
	end

	local up = Vector3.new(0, 1, 0)
	local right = forward:Cross(up)
	if right.Magnitude < 0.001 then
		right = base.RightVector
	end
	up = right:Cross(forward)

	return CFrame.fromMatrix(defenderRoot.Position, right.Unit, up.Unit, forward.Unit)
end

local function GetWeaponModel(character, weaponName)
	if not weaponName then return nil end
	return character:FindFirstChild(weaponName, true)
end

local function ResolveWeaponStats(character: Model?, weaponID: any): any?
	local stats = WeaponInfo[weaponID]
	if stats then
		return stats
	end

	local equippedId = character and character:GetAttribute("EquippedWeaponID")
	if equippedId ~= nil then
		return WeaponInfo[equippedId]
	end

	return nil
end

local function ResolveWeaponModel(character: Model?, weaponStats: any?): Instance?
	if not character or typeof(weaponStats) ~= "table" then
		return nil
	end

	return GetWeaponModel(character, weaponStats.Name or weaponStats.ModelName or weaponStats.WeaponModelName)
end

local function PlayCombatSound(template: Instance?, parent: Instance?, props: {[string]: any}?)
	if template and template:IsA("Sound") and parent then
		return SoundManager:Play(template, parent, "Combat", props)
	end
	return nil
end

local function CreateHandMotor(character, weapon, handName, gripOffset)
	local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
	local arm = character:FindFirstChild(handName) or character:FindFirstChild(handName == "Right Arm" and "RightHand" or "LeftHand")

	if not torso or not arm or not weapon then return end

	local weldName = weapon.Name .. "Motor"

	for _, v in pairs(torso:GetChildren()) do
		if v.Name == weldName or v.Name == weapon.Name .. "Weld" then 
			v:Destroy() 
		end
	end

	weapon.Parent = character

	local motor = Instance.new("Motor6D")
	motor.Parent = torso
	motor.Name = weldName

	--[[if gripOffset then
		motor.C0 = gripOffset
	else
		local isLeft = (handName == "Left Arm" or handName == "LeftHand")
		motor.C0 = CFrame.new(0, -1, 0) * CFrame.Angles(0, math.rad(isLeft and 90 or -90), math.rad(isLeft and 180 or 0))
	end]]

	local isLeft = (handName == "Left Arm" or handName == "LeftHand")
	motor.C0 = CFrame.new(0, -1, 0) * CFrame.Angles(0, math.rad(isLeft and 90 or -90), math.rad(isLeft and 180 or 0))

	motor.Part0 = arm
	motor.Part1 = weapon:FindFirstChild("WeaponAttach") or weapon.PrimaryPart
end

local function CreateSheathWeld(character, weapon, position, sheathOffset)
	local torso = character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
	if not torso or not weapon then return end

	local weldName = weapon.Name .. "Weld"

	for _, v in pairs(torso:GetChildren()) do
		if v.Name == weapon.Name .. "Motor" or v.Name == weldName then 
			v:Destroy() 
		end
	end

	weapon.Parent = character
	local attachPart = weapon:FindFirstChild("WeaponAttach") or weapon.PrimaryPart

	if attachPart then
		local finalOffset = sheathOffset
		if not finalOffset then
			if position == "Left" or position == "Side" then
				finalOffset = CFrame.new(-1, -1, 0) * CFrame.Angles(0, 0, 0)
			else
				finalOffset = CFrame.new(0, 0, 1) * CFrame.Angles(0, 0, 0)
			end
		end

		attachPart.CFrame = torso.CFrame * finalOffset

		local weld = Instance.new("WeldConstraint")
		weld.Name = weldName
		weld.Part0 = torso
		weld.Part1 = attachPart
		weld.Parent = torso
		weld:SetAttribute("Position", position)
	end
end

local function ApplySaberColor(model, colorName)
	if not model or not SaberColors[colorName] then return end

	local colorData = SaberColors[colorName]
	local blade = model:FindFirstChild("Blade")

	if blade then
		local _, _, val = blade.Color:ToHSV()
		blade.Color = Color3.fromHSV(colorData.Hue, colorData.Saturation, val)

		for _, v in pairs(blade:GetChildren()) do
			if v:IsA("ParticleEmitter") then
				local _, _, pVal = v.Color.Keypoints[1].Value:ToHSV()
				v.Color = ColorSequence.new(Color3.fromHSV(colorData.Hue, colorData.Saturation2, pVal))

			elseif v:IsA("PointLight") then
				local _, _, lVal = v.Color:ToHSV()
				v.Color = Color3.fromHSV(colorData.Hue, colorData.Saturation, lVal)

			elseif v:IsA("Attachment") and string.find(v.Name, "Trail") then
				for _, trailChild in pairs(v:GetChildren()) do
					if trailChild:IsA("Trail") then
						local _, _, tVal = trailChild.Color.Keypoints[1].Value:ToHSV()
						trailChild.Color = ColorSequence.new(Color3.fromHSV(colorData.Hue, colorData.Saturation2, tVal))
					elseif string.find(trailChild.Name, "Aura") then
						local _, _, aVal = trailChild.Color.Keypoints[1].Value:ToHSV()
						trailChild.Color = ColorSequence.new(Color3.fromHSV(colorData.Hue, colorData.Saturation2, aVal))
					end
				end
			end
		end
	end

	local attach = model:FindFirstChild("WeaponAttach")
	if attach then
		for _, v in pairs(attach:GetChildren()) do
			if v.Name == "Ignition" then
				for _, p in pairs(v:GetChildren()) do
					local _, _, pVal = p.Color.Keypoints[1].Value:ToHSV()
					p.Color = ColorSequence.new(Color3.fromHSV(colorData.Hue, colorData.Saturation, pVal))
				end
			end
		end
	end
end

local function SetBladeIgnited(model, colorName, playHum: boolean?)
	if not model then return end

	local blade = model:FindFirstChild("Blade")
	local weaponAttach = model:FindFirstChild("WeaponAttach")
	if not blade or not weaponAttach then return end

	local weld = blade:FindFirstChild("WeaponAttach") or model:FindFirstChild("BladeWeld")
	if not weld and blade:FindFirstChild("WeaponAttach") then
		weld = blade.WeaponAttach
	end
	if not weld then return end

	ApplySaberColor(model, colorName)

	blade.Transparency = 0
	blade.Size = Vector3.new(blade.Size.X, 5, blade.Size.Z)
	weld.C1 = CFrame.new(-2.5, 0, 0)

	local trailTop = blade:FindFirstChild("Trail Top")
	local trailBottom = blade:FindFirstChild("Trail Bottom")
	local clashEmitter = blade:FindFirstChild("ClashEmitter")
	if trailTop and trailTop:IsA("Attachment") then trailTop.Position = Vector3.new(0, -2.5, 0) end
	if trailBottom and trailBottom:IsA("Attachment") then trailBottom.Position = Vector3.new(0, 2.5, 0) end
	if clashEmitter and clashEmitter:IsA("Attachment") then clashEmitter.Position = Vector3.new(0, 0, 0) end

	local saberLight = blade:FindFirstChild("SaberLight")
	if saberLight and saberLight:IsA("Light") then
		saberLight.Brightness = 3
	end

	for _, v in pairs(blade:GetChildren()) do
		if string.find(v.Name, "Trail") then
			for _, j in pairs(v:GetChildren()) do
				if j:IsA("Trail") or j:IsA("ParticleEmitter") then
					j.Enabled = true
				end
			end
		end
	end

	if playHum ~= false and not blade:FindFirstChild("Hum") then
		local soundFolder = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild(colorName or "Blue")
		local humSoundTemplate = soundFolder and soundFolder:FindFirstChild("Hum")
		if humSoundTemplate and humSoundTemplate:IsA("Sound") then
			PlayCombatSound(humSoundTemplate, blade, {
				Looped = true,
			})
		end
	end
end

local function IgniteBlade(model, colorName, instant: boolean?, noSound: boolean?)
	if not model then return end

	if instant then
		SetBladeIgnited(model, colorName, not noSound)
		return
	end

	local blade = model:FindFirstChild("Blade")
	local weaponAttach = model:FindFirstChild("WeaponAttach")

	if not blade or not weaponAttach then return end

	local weld = blade:FindFirstChild("WeaponAttach") or model:FindFirstChild("BladeWeld")
	if not weld and blade:FindFirstChild("WeaponAttach") then
		weld = blade.WeaponAttach
	end

	if not weld then return end

	ApplySaberColor(model, colorName)

	blade.Transparency = 0
	blade.Size = Vector3.new(blade.Size.X, 0.1, blade.Size.Z)
	weld.C1 = CFrame.new(0, 0, 0)

	local saberGoal = { Size = Vector3.new(blade.Size.X, 5, blade.Size.Z) }
	local weldGoal = { C1 = CFrame.new(-2.5, 0, 0) }

	local newBladeHeight = 5

	local trailTop = blade:FindFirstChild("Trail Top")
	local trailBottom = blade:FindFirstChild("Trail Bottom")
	local clashEmitter = blade:FindFirstChild("ClashEmitter")

	local trailTopGoal = { Position = Vector3.new(0, -newBladeHeight / 2, 0) }
	local trailBottomGoal = { Position = Vector3.new(0, newBladeHeight / 2, 0) }
	local clashEmitterGoal = { Position = Vector3.new(0, 0, 0) }

	local tweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
	local tweenTrailTop = trailTop and TweenService:Create(trailTop, tweenInfo, trailTopGoal)
	local tweenTrailBottom = trailBottom and TweenService:Create(trailBottom, tweenInfo, trailBottomGoal)
	local tweenClashEmitter = clashEmitter and TweenService:Create(clashEmitter, tweenInfo, clashEmitterGoal)

	local tweenSaber = TweenService:Create(blade, tweenInfo, saberGoal)
	local tweenWeld = TweenService:Create(weld, tweenInfo, weldGoal)

	for _, v in pairs(weaponAttach:GetChildren()) do
		if v:IsA("Attachment") and v.Name == "Ignition" then
			for _, k in pairs(v:GetChildren()) do
				k:Emit(k:GetAttribute("EmitCount"))
			end
		end
	end

	local saberLight = blade:FindFirstChild("SaberLight")
	local tweenBrightness = saberLight and TweenService:Create(saberLight, tweenInfo, { Brightness = 3 })

	tweenSaber:Play()
	tweenWeld:Play()

	if tweenTrailTop then tweenTrailTop:Play() end
	if tweenTrailBottom then tweenTrailBottom:Play() end
	if tweenClashEmitter then tweenClashEmitter:Play() end
	if tweenBrightness then tweenBrightness:Play() end

	if trailTop and trailTop:FindFirstChildOfClass("Trail") then
		trailTop:FindFirstChildOfClass("Trail").Enabled = true
	end

	for _, v in pairs(blade:GetChildren()) do
		if string.find(v.Name, "Trail") then
			for _, j in pairs(v:GetChildren()) do
				if j:IsA("Trail") then
					j.Enabled = true
				elseif j:IsA("ParticleEmitter") then
					j.Enabled = true
				end
			end
		end
	end

	local soundFolder = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild(colorName or "Blue")
	if soundFolder and not noSound then
		local colorFolder = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild(colorName)
		local humSoundTemplate = colorFolder and colorFolder:FindFirstChild("Hum")

		if humSoundTemplate and humSoundTemplate:IsA("Sound") then
			PlayCombatSound(humSoundTemplate, blade, {
				Looped = true,
			})
		end

		local ignite = soundFolder:FindFirstChild("Ignite")
		if ignite and ignite:IsA("Sound") then
			PlayCombatSound(ignite, blade)
		end
	end
end

local function DeIgniteBlade(model, colorName)
	if not model then return end

	local blade = model:FindFirstChild("Blade")
	local weld = blade and blade:FindFirstChild("WeaponAttach")
	if not blade or not weld then return end

	local trailTop = blade:FindFirstChild("Trail Top")
	local trailBottom = blade:FindFirstChild("Trail Bottom")
	local clashEmitter = blade:FindFirstChild("ClashEmitter")

	local saberGoal = { Size = Vector3.new(blade.Size.X, 0.1, blade.Size.Z) }
	local weldGoal = { C1 = CFrame.new(0, 0, 0) }

	local collapsedY = -0.05
	local trailTopGoal = { Position = Vector3.new(0, collapsedY, 0) }
	local trailBottomGoal = { Position = Vector3.new(0, collapsedY, 0) }
	local clashEmitterGoal = { Position = Vector3.new(0, collapsedY, 0) }

	local tweenInfo = TweenInfo.new(0.3, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
	local tweenSaber = TweenService:Create(blade, tweenInfo, saberGoal)
	local tweenWeld = TweenService:Create(weld, tweenInfo, weldGoal)
	local tweenTrailTop = trailTop and TweenService:Create(trailTop, tweenInfo, trailTopGoal)
	local tweenTrailBottom = trailBottom and TweenService:Create(trailBottom, tweenInfo, trailBottomGoal)
	local tweenClashEmitter = clashEmitter and TweenService:Create(clashEmitter, tweenInfo, clashEmitterGoal)

	local saberLight = blade:FindFirstChild("SaberLight")
	local tweenBrightness = saberLight and TweenService:Create(saberLight, tweenInfo, { Brightness = 0 })

	for _, child in pairs(blade:GetDescendants()) do
		if child:IsA("Trail") or child:IsA("ParticleEmitter") then
			child.Enabled = false
		end
	end

	tweenSaber:Play()
	tweenWeld:Play()
	if tweenTrailTop then tweenTrailTop:Play() end
	if tweenTrailBottom then tweenTrailBottom:Play() end
	if tweenClashEmitter then tweenClashEmitter:Play() end
	if tweenBrightness then tweenBrightness:Play() end

	task.wait(0.3)
	blade.Transparency = 1

	local humSound = blade:FindFirstChild("Hum")
	if humSound and humSound:IsA("Sound") then
		SoundManager:Stop(humSound, 0.2)
	end
end

local Handlers = {}

function Handlers.AttachWeapon(character, data)
	local weaponName = data.WeaponModelName
	if not weaponName or weaponName == "None" then return end

	local weaponID = data.WeaponID or character:GetAttribute(data.Slot .. "WeaponID")
	local meta = WeaponInfo[weaponID]

	local stance = data.Stance or "Single"

	if stance ~= "Dual" then
		local dualUnlocked = character:GetAttribute("DualUnlocked") or data.DualUnlocked
		local potentialOffhand = character:FindFirstChild(weaponName .. "_Offhand")
		if potentialOffhand and not dualUnlocked then
			potentialOffhand:Destroy()
		end
	end

	local primaryWeapon = character:FindFirstChild(weaponName, true)

	if primaryWeapon then
		if data.Color then ApplySaberColor(primaryWeapon, data.Color) end
		local grip = meta and meta.UnsheathOffsets and meta.UnsheathOffsets.Right
		CreateHandMotor(character, primaryWeapon, "Right Arm", grip)
	end

	local dualUnlocked = character:GetAttribute("DualUnlocked") or data.DualUnlocked

	if stance == "Dual" or dualUnlocked then
		local offhandName = weaponName .. "_Offhand"
		local offhandWeapon = character:FindFirstChild(offhandName)

		if not offhandWeapon and primaryWeapon then
			offhandWeapon = primaryWeapon:Clone()
			offhandWeapon.Name = offhandName
			offhandWeapon.Parent = character
			if data.Color then ApplySaberColor(offhandWeapon, data.Color) end
		end

		if offhandWeapon then
			if stance == "Dual" then
				local grip = meta and meta.UnsheathOffsets and meta.UnsheathOffsets.Left
				CreateHandMotor(character, offhandWeapon, "Left Arm", grip)
			else
				local offset = meta and meta.SheathOffsets and meta.SheathOffsets.Left
				CreateSheathWeld(character, offhandWeapon, "Left", offset)
			end
		end

	elseif stance == "Cross" then
		local secID = character:GetAttribute("SecondaryWeaponID")
		local secWeapon = nil

		for _, child in pairs(character:GetChildren()) do
			if child:IsA("Model") and child:GetAttribute("ID") == secID and child ~= primaryWeapon then
				secWeapon = child
				break
			end
		end

		if secWeapon then
			local secMeta = WeaponInfo[secID]
			local grip = secMeta and secMeta.UnsheathOffsets and secMeta.UnsheathOffsets.Left
			CreateHandMotor(character, secWeapon, "Left Arm", grip)
		end
	end
end

function Handlers.DetachWeapon(character, data)
	local weaponName = data.WeaponModelName
	local stance = data.Stance or "Single"
	local weaponID = data.WeaponID or character:GetAttribute(data.Slot .. "WeaponID")
	local meta = WeaponInfo[weaponID]

	local primaryWeapon = character:FindFirstChild(weaponName, true)

	if primaryWeapon then
		local side = "Right"

		if data.Slot == "Secondary" then
			local mainID = character:GetAttribute("PrimaryWeaponID")
			local mainMeta = WeaponInfo[mainID]
			if mainMeta and mainMeta.SheathType == "Side" then
				side = "Left"
			end
		end

		local offset = meta and meta.SheathOffsets and (meta.SheathOffsets[side] or meta.SheathOffsets.Default)
		CreateSheathWeld(character, primaryWeapon, side, offset)
	end

	local dualUnlocked = character:GetAttribute("DualUnlocked") or data.DualUnlocked

	if stance == "Dual" or dualUnlocked then
		local offhandName = weaponName .. "_Offhand"
		local offhandWeapon = character:FindFirstChild(offhandName)

		if not offhandWeapon and dualUnlocked and primaryWeapon then
			offhandWeapon = primaryWeapon:Clone()
			offhandWeapon.Name = offhandName
			offhandWeapon.Parent = character

			for _, v in pairs(offhandWeapon:GetDescendants()) do
				if v:IsA("Weld") or v:IsA("Motor6D") or v:IsA("WeldConstraint") then v:Destroy() end
			end
			if data.Color then ApplySaberColor(offhandWeapon, data.Color) end
		end

		if offhandWeapon then
			local offset = meta and meta.SheathOffsets and meta.SheathOffsets.Left
			CreateSheathWeld(character, offhandWeapon, "Left", offset)
		end
	end
end

function Handlers.Ignite(character, data)
	Handlers.AttachWeapon(character, data)

	local stance = data.Stance or "Single"
	local instant = data.Instant == true or (tonumber(data.Elapsed) or 0) > 0.35

	local weaponModel = character:FindFirstChild(data.WeaponModelName, true)
	if weaponModel then
		task.spawn(function()
			IgniteBlade(weaponModel, data.Color, instant, data.NoSound == true)
		end)
	end

	if stance == "Dual" then
		local offhandModel = character:FindFirstChild(data.WeaponModelName .. "_Offhand", true)
		if offhandModel then
			task.spawn(function()
				IgniteBlade(offhandModel, data.Color, instant, data.NoSound == true)
			end)
		end
	end
end

function Handlers.DeIgnite(character, data)
	local stance = data.Stance or "Single"

	local weaponModel = character:FindFirstChild(data.WeaponModelName, true)
	if weaponModel then
		task.spawn(function()
			DeIgniteBlade(weaponModel, data.Color)
		end)
	end

	if stance == "Dual" then
		local offhandModel = character:FindFirstChild(data.WeaponModelName .. "_Offhand", true)
		if offhandModel then
			task.spawn(function()
				DeIgniteBlade(offhandModel, data.Color)
			end)
		end
	end
end

function Handlers.Swing(character, data)
	local weaponName = data.WeaponModelName
	local color = data.Color or "Blue"
	local weaponType = data.WeaponType or "Saber"

	local weapon = GetWeaponModel(character, weaponName)
	if not weapon then return end

	local blade = weapon:FindFirstChild("Blade")
	if not blade then return end

	local swingSound: Instance? = nil
	local windSound: Instance? = nil

	if weaponType == "Saber" then
		local colorFolder = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild(color)
		if colorFolder and colorFolder:FindFirstChild("Swing") then
			swingSound = colorFolder.Swing
		end

		local wind = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild("Wind")
		if wind then
			windSound = wind
		end
	else
		local staffSwing = ReplicatedStorage.Sounds:FindFirstChild("StaffSwing")
		if staffSwing then swingSound = staffSwing end
	end

	if swingSound and swingSound:IsA("Sound") then
		PlayCombatSound(swingSound, blade, {
			PlaybackSpeed = math.random() * 0.25 + 0.85,
		})
	end

	if windSound and windSound:IsA("Sound") then
		PlayCombatSound(windSound, blade, {
			PlaybackSpeed = math.random() * 0.2 + 0.9,
		})
	end
end


function Handlers.Heavy(character, data)
	local weaponName = data.WeaponModelName
	local color = data.Color or "Blue"
	local perilous = data.Perilous or false
	local weaponType = data.WeaponType or "Saber"

	local weapon = GetWeaponModel(character, weaponName)
	if not weapon then return end

	local blade = weapon:FindFirstChild("Blade")

	local indicator = ReplicatedStorage.Sounds:FindFirstChild("HeavyIndicator")
	if indicator and indicator:IsA("Sound") and blade then
		PlayCombatSound(indicator, blade)
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if root then
		local highlightName = perilous and "RedHighlight" or "WhiteHighlight"
		local template = ReplicatedStorage.Assets.Effects:FindFirstChild(highlightName)

		if template then
			local highlight = template:Clone()
			highlight.Parent = character

			if perilous and root:FindFirstChild("PerilousIndicator") then
				root.PerilousIndicator.Warning:Emit(1)
			end

			local tInfo = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, 0, true)
			TweenService:Create(highlight, tInfo, { FillTransparency = 0.75 }):Play()
			local outlineTween = TweenService:Create(highlight, tInfo, { OutlineTransparency = 0.75 })
			outlineTween:Play()
			outlineTween.Completed:Connect(function() highlight:Destroy() end)
		end
	end

	task.delay(0.2, function()
		if not weapon or not weapon.Parent then return end
		local delayedBlade = weapon:FindFirstChild("Blade")
		if not delayedBlade then return end

		local delayedSwing: Instance? = nil
		if weaponType == "Saber" then
			local colorFolder = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild(color)
			if colorFolder and colorFolder:FindFirstChild("Swing") then
				delayedSwing = colorFolder.Swing
			end
		else
			local staffSwing = ReplicatedStorage.Sounds:FindFirstChild("StaffSwing")
			if staffSwing then delayedSwing = staffSwing end
		end

		if delayedSwing and delayedSwing:IsA("Sound") then
			PlayCombatSound(delayedSwing, delayedBlade, {
				PlaybackSpeed = math.random() * 0.25 + 0.85,
			})
		end
	end)
end

function Handlers.NeutralContact(character, data)
	if not character then return end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local attacker = data.Attacker

	local forward = root.CFrame.LookVector

	if attacker then
		local aRoot = attacker:FindFirstChild("HumanoidRootPart")
		if aRoot then
			local dir = (aRoot.Position - root.Position)
			if dir.Magnitude > 0.001 then
				forward = dir.Unit
			end
		end
	end

	local up = Vector3.new(0, 1, 0)

	if math.abs(forward:Dot(up)) > 0.98 then
		up = Vector3.new(0, 0, 1)
	end

	local right = up:Cross(forward).Unit
	up = forward:Cross(right).Unit

	local cf = CFrame.fromMatrix(root.Position, right, up, forward)

	local attach =
		ReplicatedStorage.Assets.FX
		:WaitForChild("NeutralContact")
		:WaitForChild("Attachment")
		:Clone()

	attach.Parent = root
	attach.WorldCFrame = cf

	local dust = attach:FindFirstChild("Dust")
	if dust then
		dust:Emit(dust:GetAttribute("EmitCount") or 1)
	end

	local dust2 = attach:FindFirstChild("Dust2")
	if dust2 then
		dust2:Emit(dust2:GetAttribute("EmitCount") or 2)
	end

	local soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("NeutralContact")

	if soundTemplate and soundTemplate:IsA("Sound") then
		PlayCombatSound(soundTemplate, root)
	end

	game:GetService("Debris"):AddItem(attach, 0.4)
end

function Handlers.Hit(character, data)
	local weaponID = data.WeaponID
	local damageType = "Saber"
	if weaponID and weaponData[weaponID] then
		damageType = weaponData[weaponID].DamageType or "Saber"
	end

	local dataSync = data.DataSync or 1

	if not character then return end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then return end

	local soundTemplate
	if damageType == "Saber" then
		soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("SaberHit" .. math.random(1, 3))
	elseif damageType == "Electric" then
		soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("ElectricHit")
	elseif damageType == "Slash" then
		soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("SlashHit")
	elseif damageType == "Blunt" then
		soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("BluntHit")
	end

	if soundTemplate and soundTemplate:IsA("Sound") then
		PlayCombatSound(soundTemplate, root)
	end

	local fxFolder = root:FindFirstChild(damageType .. "HitFX")
	if fxFolder then
		for _, v in ipairs(fxFolder:GetChildren()) do
			if v:IsA("ParticleEmitter") then
				v:Emit(v:GetAttribute("EmitCount") or 1)
			elseif v:IsA("PointLight") then
				local tween = TweenService:Create(v, TweenInfo.new(0.05), { Brightness = 2.36 })
				tween:Play()
				tween.Completed:Connect(function()
					TweenService:Create(v, TweenInfo.new(0.05), { Brightness = 0 }):Play()
				end)
			end
		end
	end
end

function Handlers.Parry(character, data)
	local attacker = data.Attacker
	local weaponID = data.WeaponID
	local attackerWeaponID = data.AttackerWeaponID
	local dataSync = data.DataSync or 1

	local defenderForm = data.DefenderForm or data.Form or "Vanguard"
	local attackerForm = data.AttackerForm or "Vanguard"

	local defenderStats = ResolveWeaponStats(character, weaponID)
	local attackerStats = ResolveWeaponStats(attacker, attackerWeaponID)
	local defenderWeapon = ResolveWeaponModel(character, defenderStats)

	local attackerDamageType = if attackerStats then attackerStats.DamageType or attackerStats.WeaponType or "Saber" else "Saber"
	local defenderWeaponType = if defenderStats then defenderStats.WeaponType or defenderStats.DamageType or "Saber" else "Saber"

	if attackerDamageType == "Saber" and defenderWeapon then
		if defenderWeaponType == "Blaster" then
			local leftArm = character:FindFirstChild("Left Arm") or character:FindFirstChild("LeftHand")
			if leftArm then
				local shield = leftArm:FindFirstChild("Combat Shield")
				if shield then
					local fx = defenderWeapon:FindFirstChild("Meshes/shield_Cylinder.002", true)
					if fx and fx:IsA("BasePart") then
						local emitter = fx:FindFirstChild("Color") or fx
						if emitter and emitter:IsA("ParticleEmitter") then
							emitter:Emit(emitter:GetAttribute("EmitCount") or 1)
						end
					end
				end
			end
		else
			local attach = defenderWeapon:FindFirstChild("WeaponAttach", true)
			local parryFX = attach and attach:FindFirstChild("SaberParryFX")

			if parryFX then
				for _, v in pairs(parryFX:GetChildren()) do
					if v:IsA("ParticleEmitter") then
						local emitCount = tonumber(v:GetAttribute("EmitCount")) or 1
						local emitDelay = tonumber(v:GetAttribute("EmitDelay")) or 0
						if emitDelay > 0 then
							task.delay(emitDelay, function() v:Emit(emitCount) end)
						else
							v:Emit(emitCount)
						end
					elseif v:IsA("PointLight") then
						local tweenInfo = TweenInfo.new(0.05, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
						local targetBright = tonumber(v:GetAttribute("BrightnessTween")) or 2
						TweenService:Create(v, tweenInfo, { Brightness = targetBright }):Play()

						local soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("SaberParry" .. tostring(dataSync))
						local parryRoot = character:FindFirstChild("HumanoidRootPart")
						if soundTemplate and soundTemplate:IsA("Sound") and parryRoot then
							PlayCombatSound(soundTemplate, parryRoot)
						end

						task.delay(0.05, function()
							TweenService:Create(v, tweenInfo, { Brightness = 0 }):Play()
						end)
					end
				end
			end
		end
	end

	local defenderHum = character:FindFirstChildOfClass("Humanoid")
	if defenderHum then
		local formFolder = ReplicatedStorage.Animations.Forms:FindFirstChild(defenderForm)
		local parrySuccessAnim = formFolder and formFolder:FindFirstChild("ParrySuccess")
		if parrySuccessAnim then
			PlayReactionTrack(character, parrySuccessAnim, "ParrySuccess", Enum.AnimationPriority.Action, 0.08, true)
		end
	end

	if attacker then
		local attHum = attacker:FindFirstChildOfClass("Humanoid")
		if attHum then
			local formFolder = ReplicatedStorage.Animations.Forms:FindFirstChild(attackerForm)
			local parriedAnim = formFolder and formFolder:FindFirstChild("Parried")
			if parriedAnim then
				PlayReactionTrack(attacker, parriedAnim, "Parried", Enum.AnimationPriority.Action4, 0.08, true)
			end
		end
	end
end

function Handlers.Clash(character, data)
	local attacker = data.Attacker
	local weaponID = data.WeaponID
	local attackerWeaponID = data.AttackerWeaponID

	if not character then return end

	local defenderStats = ResolveWeaponStats(character, weaponID)
	local attackerStats = ResolveWeaponStats(attacker, attackerWeaponID)

	local attackerDamageType = "Saber"
	if attackerStats then
		attackerDamageType = attackerStats.DamageType or "Saber"
	end

	local isShieldClash = (attackerDamageType == "Blaster") or (attackerStats and attackerStats.WeaponType == "Blaster")

	local defenderWeapon = ResolveWeaponModel(character, defenderStats)

	if isShieldClash then
		local leftArm = character:FindFirstChild("Left Arm") or character:FindFirstChild("LeftHand")
		if leftArm then
			local combatShield = leftArm:FindFirstChild("Combat Shield")
			if combatShield then
				local shieldFX = combatShield:FindFirstChild("Meshes/shield_Cylinder.002") or combatShield:FindFirstChild("ShieldClashFX")
				if shieldFX then
					local colorEmitter = shieldFX:FindFirstChild("Color") or shieldFX:FindFirstChildOfClass("ParticleEmitter")
					if colorEmitter and colorEmitter:IsA("ParticleEmitter") then
						colorEmitter:Emit(tonumber(colorEmitter:GetAttribute("EmitCount") or 5))
					end
				end
			end
		end
	else
		local color = character:GetAttribute("SaberColor") or "Blue"
		local soundFolder = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild(color)

		if soundFolder then
			local clashTemplate = soundFolder:FindFirstChild("Clash" .. math.random(1, 3))
			local clashRoot = character:FindFirstChild("HumanoidRootPart")
			if clashTemplate and clashTemplate:IsA("Sound") and clashRoot then
				PlayCombatSound(clashTemplate, clashRoot)
			end
		end

		local weaponFX
		if defenderWeapon then
			local weaponAttach = defenderWeapon:FindFirstChild("WeaponAttach") or defenderWeapon
			weaponFX = weaponAttach:FindFirstChild("SaberClashFX") or weaponAttach:FindFirstChild("BlockFX")
		end

		if weaponFX then
			for _, v in ipairs(weaponFX:GetChildren()) do
				if v:IsA("ParticleEmitter") then
					v:Emit(tonumber(v:GetAttribute("EmitCount") or 3))
				elseif v:IsA("PointLight") then
					local tweenInfo = TweenInfo.new(0.05, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
					local goal = { Brightness = tonumber(v:GetAttribute("BrightnessTween")) or 5 }
					local tweenBrightness = TweenService:Create(v, tweenInfo, goal)
					tweenBrightness:Play()

					task.delay(0.05, function()
						goal.Brightness = 0
						TweenService:Create(v, tweenInfo, goal):Play()
					end)
				end
			end
		end
	end
end

function Handlers.Block(character, data)
	local attacker = data.Attacker
	local weaponID = data.WeaponID
	local attackerWeaponID = data.AttackerWeaponID
	local form = data.Form or "Vanguard"
	local dataSync = data.DataSync or 1

	if not character then return end

	local defenderStats = ResolveWeaponStats(character, weaponID)
	local attackerStats = ResolveWeaponStats(attacker, attackerWeaponID)

	local attackerDamageType = "Saber"
	if attackerStats then
		attackerDamageType = attackerStats.DamageType or "Saber"
	end

	local isShieldBlock = (attackerDamageType == "Blaster") or (attackerStats and attackerStats.WeaponType == "Blaster")

	local defenderWeapon = ResolveWeaponModel(character, defenderStats)

	if isShieldBlock then
		local leftArm = character:FindFirstChild("Left Arm") or character:FindFirstChild("LeftHand")
		if leftArm then
			local combatShield = leftArm:FindFirstChild("Combat Shield")
			if combatShield then
				local shieldFX = combatShield:FindFirstChild("Meshes/shield_Cylinder.002") or combatShield:FindFirstChild("ShieldClashFX")
				if shieldFX then
					local colorEmitter = shieldFX:FindFirstChild("Color") or shieldFX:FindFirstChildOfClass("ParticleEmitter")
					if colorEmitter and colorEmitter:IsA("ParticleEmitter") then
						colorEmitter:Emit(tonumber(colorEmitter:GetAttribute("EmitCount") or 5))
					end
				end
			end
		end

	else
		local color = character:GetAttribute("SaberColor") or "Blue"
		local soundFolder = ReplicatedStorage.Sounds.SaberSounds:FindFirstChild(color)

		if soundFolder then
			local clashTemplate = soundFolder:FindFirstChild("Clash" .. math.random(1, 3))
			local blockRoot = character:FindFirstChild("HumanoidRootPart")
			if clashTemplate and clashTemplate:IsA("Sound") and blockRoot then
				PlayCombatSound(clashTemplate, blockRoot)
			end
		end

		local weaponFX
		if defenderWeapon then
			local weaponAttach = defenderWeapon:FindFirstChild("WeaponAttach") or defenderWeapon
			weaponFX = weaponAttach:FindFirstChild("SaberClashFX") or weaponAttach:FindFirstChild("BlockFX")
		end

		if weaponFX then
			for _, v in ipairs(weaponFX:GetChildren()) do
				if v:IsA("ParticleEmitter") then
					v:Emit(tonumber(v:GetAttribute("EmitCount") or 3))
				elseif v:IsA("PointLight") then
					local tweenInfo = TweenInfo.new(0.05, Enum.EasingStyle.Linear, Enum.EasingDirection.Out)
					local goal = { Brightness = tonumber(v:GetAttribute("BrightnessTween")) or 5 }
					local tweenBrightness = TweenService:Create(v, tweenInfo, goal)
					tweenBrightness:Play()

					task.delay(0.05, function()
						goal.Brightness = 0
						TweenService:Create(v, tweenInfo, goal):Play()
					end)
				end
			end
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local formAnimations = ReplicatedStorage.Animations.Forms:FindFirstChild(form)

			if formAnimations then
				local blockReactFolder = formAnimations:FindFirstChild("BlockReact")
				if blockReactFolder then
					local animationName = "BlockReact" .. tostring(dataSync)
					local animation = blockReactFolder:FindFirstChild(animationName)

					if animation then
						PlayReactionTrack(character, animation, "BlockReaction", Enum.AnimationPriority.Action, 0.06, false)
					end
				end
			end
		end
	end
end

function Handlers.BlockBreak(character, data)
	local form = data.Form or "Vanguard"
	local weaponID = data.WeaponID

	if not character then return end

	local defenderStats = ResolveWeaponStats(character, weaponID)
	local defenderWeapon = ResolveWeaponModel(character, defenderStats)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then return end

	if defenderWeapon then
		local attach = defenderWeapon:FindFirstChild("WeaponAttach") or defenderWeapon
		local breakFX = attach:FindFirstChild("BreakFX") or attach:FindFirstChild("BlockBreakFX")

		if breakFX then
			for _, v in ipairs(breakFX:GetChildren()) do
				if v:IsA("ParticleEmitter") then
					v:Emit(tonumber(v:GetAttribute("EmitCount") or 10))
				end
			end
		end
	end

	local formAnimations = ReplicatedStorage.Animations.Forms:FindFirstChild(form)

	if formAnimations then
		local animation = formAnimations:FindFirstChild("Blockbreak")
			or formAnimations:FindFirstChild("BlockBreak")
			or formAnimations:FindFirstChild("BlockBroken")

		if animation then
			PlayReactionTrack(character, animation, "BlockBreak", Enum.AnimationPriority.Action3, 0.06, true)
		end
	end

	local soundTemplate = ReplicatedStorage.Sounds:FindFirstChild("SaberBlockBreak")
	local root = character:FindFirstChild("HumanoidRootPart")
	if soundTemplate and soundTemplate:IsA("Sound") and root then
		PlayCombatSound(soundTemplate, root)
	end
end

function EnergyBladeFX.Play(target: Instance, raw: any)
	if not target or not raw then return end

	local data = NormalizeFXData(raw)
	if data.Type == "" then return end

	local handler = Handlers[data.Type]
	if handler then
		handler(target :: any, data)
	else
		if data.Type == "Ignite" then
			Handlers.Ignite(target :: any, data)
		elseif data.Type == "DeIgnite" then
			Handlers.DeIgnite(target :: any, data)
		end
	end
end

return EnergyBladeFX
