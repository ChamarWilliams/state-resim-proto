--!strict

--| Services |--
local ReplicatedStorage = game:GetService("ReplicatedStorage")

--| Modules |--
local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

--| Module |--
local CombatFairness = {}

export type ModeName = "Balanced" | "DefenderSided" | "AttackerSided"

export type DefenseConfig = {
	ParryWindowSeconds: number,
	PerfectParryWindowSeconds: number,
	ParryStartupSeconds: number,
	ParryRecoverySeconds: number,
	RiposteBufferSeconds: number,
	ParryCooldownSeconds: number,
	ParryBaseGraceTicks: number,
	ParryLatencyGraceStartRTT: number,
	ParryMaxLatencyGraceSeconds: number,
	ParryJitterGraceScale: number,
	ParryPreGraceMaxTicks: number,
	ParryDebugTrace: boolean,
	ParrySuccessClearsCooldown: boolean,
	ParryMissForcedBlock: boolean,
	NetworkMode: "Defender" | "Attacker",
	MaxRewindSeconds: number,
	AttackerFavorSeconds: number,
	DefenderFavorSeconds: number,
	DefenderPresentationDelaySeconds: number,
	MaxDefenderCompensationSeconds: number,
	DefenderInputSettleStartRTT: number,
	DefenderInputSettleScale: number,
	DefenderInputSettleMaxSeconds: number,
	DefenderInputSettleCurve: any?,
	DefenderParryShiftCurve: any?,
}

local DEFAULT_DEFENSE = GameConfig.Combat.Defense

local MODES: {[ModeName]: DefenseConfig} = {
	Balanced = {
		ParryWindowSeconds = DEFAULT_DEFENSE.ParryWindowSeconds or 0.18,
		PerfectParryWindowSeconds = DEFAULT_DEFENSE.PerfectParryWindowSeconds or 0.033,
		ParryStartupSeconds = DEFAULT_DEFENSE.ParryStartupSeconds or 0,
		ParryRecoverySeconds = DEFAULT_DEFENSE.ParryRecoverySeconds or 0.25,
		RiposteBufferSeconds = DEFAULT_DEFENSE.RiposteBufferSeconds or 0.15,
		ParryCooldownSeconds = DEFAULT_DEFENSE.ParryCooldownSeconds or 0.55,
		ParryBaseGraceTicks = DEFAULT_DEFENSE.ParryBaseGraceTicks or 1,
		ParryLatencyGraceStartRTT = DEFAULT_DEFENSE.ParryLatencyGraceStartRTT or 0.16,
		ParryMaxLatencyGraceSeconds = DEFAULT_DEFENSE.ParryMaxLatencyGraceSeconds or 0.045,
		ParryJitterGraceScale = DEFAULT_DEFENSE.ParryJitterGraceScale or 0.25,
		ParryPreGraceMaxTicks = DEFAULT_DEFENSE.ParryPreGraceMaxTicks or 1,
		ParryDebugTrace = DEFAULT_DEFENSE.ParryDebugTrace == true,
		ParrySuccessClearsCooldown = DEFAULT_DEFENSE.ParrySuccessClearsCooldown ~= false,
		ParryMissForcedBlock = DEFAULT_DEFENSE.ParryMissForcedBlock == true,
		NetworkMode = "Defender",
		MaxRewindSeconds = GameConfig.Framework.CombatNet.MaxRewindSeconds or 0.3,
		AttackerFavorSeconds = GameConfig.Framework.CombatNet.AttackerFavorSeconds or 0.03,
		DefenderFavorSeconds = GameConfig.Framework.CombatNet.DefenderFavorSeconds or 0.09,
		DefenderPresentationDelaySeconds = GameConfig.Framework.CombatNet.DefenderPresentationDelaySeconds or 0.07,
		MaxDefenderCompensationSeconds = GameConfig.Framework.CombatNet.MaxDefenderCompensationSeconds or 0.15,
		DefenderInputSettleStartRTT = GameConfig.Framework.CombatNet.DefenderInputSettleStartRTT or 0.12,
		DefenderInputSettleScale = GameConfig.Framework.CombatNet.DefenderInputSettleScale or 0.8,
		DefenderInputSettleMaxSeconds = GameConfig.Framework.CombatNet.DefenderInputSettleMaxSeconds or 0.08,
		DefenderInputSettleCurve = GameConfig.Framework.CombatNet.DefenderInputSettleCurve,
		DefenderParryShiftCurve = GameConfig.Framework.CombatNet.DefenderParryShiftCurve,
	},

	DefenderSided = {
		ParryWindowSeconds = 0.12,
		PerfectParryWindowSeconds = 0.033,
		ParryStartupSeconds = 0,
		ParryRecoverySeconds = 0.25,
		RiposteBufferSeconds = 0.16,
		ParryCooldownSeconds = 0.5,
		ParryBaseGraceTicks = 1,
		ParryLatencyGraceStartRTT = 0.04,
		ParryMaxLatencyGraceSeconds = 0.15,
		ParryJitterGraceScale = 0.45,
		ParryPreGraceMaxTicks = 5,
		ParryDebugTrace = true,
		ParrySuccessClearsCooldown = true,
		ParryMissForcedBlock = false,
		NetworkMode = "Defender",
		MaxRewindSeconds = 0.5,
		AttackerFavorSeconds = 0.02,
		DefenderFavorSeconds = 0.14,
		DefenderPresentationDelaySeconds = 0.08,
		MaxDefenderCompensationSeconds = 0.15,
		DefenderInputSettleStartRTT = 0.08,
		DefenderInputSettleScale = 0.85,
		DefenderInputSettleMaxSeconds = GameConfig.Framework.CombatNet.DefenderInputSettleMaxSeconds or 0.16,
		DefenderInputSettleCurve = {
			Mode = "Linear",
			Min = 0,
			Max = GameConfig.Framework.CombatNet.DefenderInputSettleMaxSeconds or 0.16,
			Points = {
				{ PingMs = 0, Value = 0 },
				{ PingMs = 80, Value = 0 },
				{ PingMs = 120, Value = 0.035 },
				{ PingMs = 160, Value = 0.08 },
				{ PingMs = 200, Value = 0.12 },
				{ PingMs = 250, Value = 0.15 },
				{ PingMs = 300, Value = GameConfig.Framework.CombatNet.DefenderInputSettleMaxSeconds or 0.16 },
			},
		},
		DefenderParryShiftCurve = GameConfig.Framework.CombatNet.DefenderParryShiftCurve,
	},

	AttackerSided = {
		ParryWindowSeconds = 0.16,
		PerfectParryWindowSeconds = 0.033,
		ParryStartupSeconds = 0.0167,
		ParryRecoverySeconds = 0.28,
		RiposteBufferSeconds = 0.12,
		ParryCooldownSeconds = 0.58,
		ParryBaseGraceTicks = 0,
		ParryLatencyGraceStartRTT = 0.2,
		ParryMaxLatencyGraceSeconds = 0.02,
		ParryJitterGraceScale = 0.1,
		ParryPreGraceMaxTicks = 1,
		ParryDebugTrace = true,
		ParrySuccessClearsCooldown = true,
		ParryMissForcedBlock = false,
		NetworkMode = "Attacker",
		MaxRewindSeconds = 0.24,
		AttackerFavorSeconds = 0.03,
		DefenderFavorSeconds = 0.04,
		DefenderPresentationDelaySeconds = 0.04,
		MaxDefenderCompensationSeconds = 0.06,
		DefenderInputSettleStartRTT = 0.18,
		DefenderInputSettleScale = 0.35,
		DefenderInputSettleMaxSeconds = 0.025,
		DefenderInputSettleCurve = {
			Mode = "Linear",
			Min = 0,
			Max = 0.025,
			Points = {
				{ PingMs = 0, Value = 0 },
				{ PingMs = 180, Value = 0 },
				{ PingMs = 250, Value = 0.025 },
			},
		},
		DefenderParryShiftCurve = GameConfig.Framework.CombatNet.DefenderParryShiftCurve,
	},
}

local aliases = {
	balanced = "Balanced",
	default = "Balanced",
	normal = "Balanced",
	defender = "DefenderSided",
	defendersided = "DefenderSided",
	defender_sided = "DefenderSided",
	defense = "DefenderSided",
	attacker = "AttackerSided",
	attackersided = "AttackerSided",
	attacker_sided = "AttackerSided",
	attack = "AttackerSided",
}

local currentMode: ModeName = "Balanced"

local function copyConfig(config: DefenseConfig): DefenseConfig
	local copied = {}
	for key, value in pairs(config :: any) do
		copied[key] = value
	end
	return copied :: any
end

function CombatFairness.ResolveMode(mode: string?): ModeName?
	if typeof(mode) ~= "string" then
		return nil
	end

	local normalized = string.lower((string.gsub(mode, "%s+", "")))
	return aliases[normalized] :: ModeName?
end

function CombatFairness.GetMode(): ModeName
	return currentMode
end

function CombatFairness.SetMode(mode: string): (boolean, string)
	local resolved = CombatFairness.ResolveMode(mode)
	if not resolved then
		return false, ("Unknown combat fairness mode '%s'. Use Balanced, DefenderSided, or AttackerSided."):format(tostring(mode))
	end

	currentMode = resolved
	return true, resolved
end

function CombatFairness.GetDefenseConfig(): DefenseConfig
	return copyConfig(MODES[currentMode])
end

function CombatFairness.ApplyToNetworkService(networkService: any)
	if typeof(networkService) ~= "table" or typeof(networkService.CombatConfig) ~= "table" then
		return
	end

	local cfg = MODES[currentMode]
	networkService.CombatConfig.Mode = cfg.NetworkMode
	networkService.CombatConfig.MaxRewindSeconds = cfg.MaxRewindSeconds
	networkService.CombatConfig.AttackerFavorSeconds = cfg.AttackerFavorSeconds
	networkService.CombatConfig.DefenderFavorSeconds = cfg.DefenderFavorSeconds
	networkService.CombatConfig.DefenderPresentationDelaySeconds = cfg.DefenderPresentationDelaySeconds
	networkService.CombatConfig.MaxDefenderCompensationSeconds = cfg.MaxDefenderCompensationSeconds
	networkService.CombatConfig.DefenderInputSettleStartRTT = cfg.DefenderInputSettleStartRTT
	networkService.CombatConfig.DefenderInputSettleScale = cfg.DefenderInputSettleScale
	networkService.CombatConfig.DefenderInputSettleMaxSeconds = cfg.DefenderInputSettleMaxSeconds
	networkService.CombatConfig.DefenderInputSettleCurve = cfg.DefenderInputSettleCurve
	networkService.CombatConfig.DefenderParryShiftCurve = cfg.DefenderParryShiftCurve
	networkService.CombatConfig.ParryWindowSeconds = cfg.ParryWindowSeconds
	networkService.CombatConfig.PerfectParryWindowSeconds = cfg.PerfectParryWindowSeconds
	networkService.CombatConfig.ParryBaseGraceTicks = cfg.ParryBaseGraceTicks
	networkService.CombatConfig.ParryLatencyGraceStartRTT = cfg.ParryLatencyGraceStartRTT
	networkService.CombatConfig.ParryMaxLatencyGraceSeconds = cfg.ParryMaxLatencyGraceSeconds
	networkService.CombatConfig.ParryPreGraceMaxTicks = cfg.ParryPreGraceMaxTicks
	networkService.CombatConfig.MaxRewindTicks = math.ceil(cfg.MaxRewindSeconds * (networkService.TICK_RATE or 30))
	networkService.CombatConfig.AttackerFavorTicks = math.ceil(cfg.AttackerFavorSeconds * (networkService.TICK_RATE or 30))
	networkService.CombatConfig.DefenderFavorTicks = math.ceil(cfg.DefenderFavorSeconds * (networkService.TICK_RATE or 30))

	if typeof(networkService.SendCombatConfig) == "function" then
		networkService:SendCombatConfig(nil)
	end
end

function CombatFairness.Describe(): string
	local cfg = MODES[currentMode]
	return ("Mode=%s | Net=%s | Rewind=%.0fms | DefenderFavor=%.0fms | PresentDelay=%.0fms | CompCap=%.0fms | SettleStart=%.0fms | SettleMax=%.0fms | Parry=%.0fms | Perfect=%.0fms | Cooldown=%.2fs"):format(
		currentMode,
		cfg.NetworkMode,
		cfg.MaxRewindSeconds * 1000,
		cfg.DefenderFavorSeconds * 1000,
		cfg.DefenderPresentationDelaySeconds * 1000,
		cfg.MaxDefenderCompensationSeconds * 1000,
		cfg.DefenderInputSettleStartRTT * 1000,
		cfg.DefenderInputSettleMaxSeconds * 1000,
		cfg.ParryWindowSeconds * 1000,
		cfg.PerfectParryWindowSeconds * 1000,
		cfg.ParryCooldownSeconds
	)
end

return CombatFairness
