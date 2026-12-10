local TrueStateProfile = require(script.TrueState)

return {
	Passive = require(script.Passive),
	Static = require(script.Static),
	Attack = require(script.Attack),
	Parry = require(script.Parry),
	Dodge = require(script.Dodge),
	Trainer = require(script.Trainer),
	TrueState = TrueStateProfile,
	["True"] = TrueStateProfile,
	["true"] = TrueStateProfile,
	["TRUE"] = TrueStateProfile,
	Truth = TrueStateProfile,
	["truth"] = TrueStateProfile,
	Adaptive = require(script.AdaptiveDuelist),
	AdaptiveDuelist = require(script.AdaptiveDuelist),
}
