--[[
	RateLimiter — limite la fréquence des requêtes d'un joueur (anti-spam des RemoteEvents).
]]

local RateLimiter = {}

local lastCall: { [Player]: { [string]: number } } = {}

-- Renvoie true si l'action `key` est autorisée pour ce joueur (et note l'heure de l'appel).
function RateLimiter.allow(player: Player, key: string, cooldown: number): boolean
	local now = os.clock()
	local calls = lastCall[player]
	if not calls then
		calls = {}
		lastCall[player] = calls
	end
	local last = calls[key]
	if last and now - last < cooldown then
		return false
	end
	calls[key] = now
	return true
end

function RateLimiter.clear(player: Player)
	lastCall[player] = nil
end

return RateLimiter
