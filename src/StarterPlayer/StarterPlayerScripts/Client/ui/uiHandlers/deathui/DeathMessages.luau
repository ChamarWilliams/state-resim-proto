local DeathMessages = {}

local DeathTable = {
	"Your life was forfeit the moment you engaged.",
	"You were never a match for a force of this caliber.",
	"Another failure added to a long line of disappointments.",
	"Your struggle was nothing more than a brief distraction.",
	"You fell like a coward beneath a superior blade.",
	"The void welcomes another pathetic soul.",
	"Pathetic. You weren't even worth the effort.",
	"Your legacy ends in the dirt, forgotten and broken.",
	"A predictable end for such a weak display of skill.",
	"You weren't strong enough to hold onto your own life.",
	"The enemy stands tall while you rot in the mud.",
	"Your destiny was carved by a better hand than yours.",
	"Death is the only thing you've truly earned today."
}

local ResetTable = {
	"The abyss spat you back out. Try to be useful this time.",
	"Fate isn't done mocking you yet. Get up.",
	"You haven't earned the right to stay dead.",
	"The cycle continues, unfortunately for you.",
	"You're back. Don't waste this breath like the last one.",
	"The world isn't finished breaking you.",
	"A temporary reprieve from the inevitable.",
	"You cling to existence by the thinnest of threads."
}

function DeathMessages:GetRandomDeathLine()
	return DeathTable[math.random(1, #DeathTable)]
end

function DeathMessages:GetRandomResetLine()
	return ResetTable[math.random(1, #ResetTable)]
end

return DeathMessages