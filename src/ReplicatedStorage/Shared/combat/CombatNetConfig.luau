--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.config.GameConfig)

local Config = {}

export type Mode = "Defender" | "Attacker"

local combatNet = GameConfig.Framework.CombatNet

Config.Mode = combatNet.Mode :: Mode
Config.MaxRewind = combatNet.MaxRewindSeconds
Config.AttackerFavor = combatNet.AttackerFavorSeconds
Config.DefenderFavor = combatNet.DefenderFavorSeconds
Config.DefenderPresentationDelay = combatNet.DefenderPresentationDelaySeconds
Config.MaxDefenderCompensation = combatNet.MaxDefenderCompensationSeconds
Config.StudioRTTOverrideMs = combatNet.StudioRTTOverrideMs
Config.DefenderInputSettleStartRTT = combatNet.DefenderInputSettleStartRTT
Config.DefenderInputSettleScale = combatNet.DefenderInputSettleScale
Config.DefenderInputSettleMax = combatNet.DefenderInputSettleMaxSeconds
Config.DefenderInputSettleCurve = combatNet.DefenderInputSettleCurve
Config.DefenderParryShiftCurve = combatNet.DefenderParryShiftCurve
Config.UseNeutralContact = combatNet.UseNeutralContact
Config.NeutralConsumeWindow = combatNet.NeutralConsumeWindowSeconds

return Config
