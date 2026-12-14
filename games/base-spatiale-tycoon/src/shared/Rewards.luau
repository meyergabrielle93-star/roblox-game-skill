--[[
	Rewards — récompenses de fidélité (logique pure, testée hors de Roblox).

	  - Connexion quotidienne : une récompense par jour, sur un calendrier de 7 jours.
	    Revenir le lendemain fait avancer la série ; sauter un jour la remet au jour 1.
	    Après le jour 7, le calendrier recommence (la série continue de compter).
	  - Temps de jeu : des cadeaux à 5, 15, 30, 45, 60 et 90 minutes de jeu dans la journée.
	    Le compteur repart de zéro chaque jour (minuit UTC).
	  - Parrainage : inviter un ami qui rejoint le jeu rapporte une récompense par ami (une seule
	    fois par ami), plus des paliers à 3, 5 et 10 amis. L'ami invité reçoit un cadeau de bienvenue.

	Une récompense peut contenir :
	  minutes  : des crédits égaux à N minutes de revenus de la base (au moins `minimum`) ;
	  pack     : un paquet de scientifique gratuit (id de Research.Packs) ;
	  boost    : des secondes de Surcharge (revenus x2) ;
	  title    : un titre permanent affiché au-dessus de la tête (id de Rewards.Titles).
	Les récompenses vont à la base du joueur : il faut en avoir une pour les récupérer.
]]

local Rewards = {}

export type Reward = {
	minutes: number?,
	minimum: number?,
	pack: string?,
	boost: number?,
	title: string?,
	credits: number?, -- montant fixe de crédits (prime de diplôme du tutoriel)
	scientist: string?, -- scientifique précis (celui du paquet de bienvenue du tutoriel)
}

export type DailyData = { streak: number, lastDay: number }
export type PlaytimeData = { day: number, seconds: number, claimed: number }
export type ReferralData = { invited: { [string]: boolean }, count: number, welcomed: boolean, title: string? }

Rewards.DAY = 86400

-- Connexion quotidienne (jours 1 à 7)
Rewards.Daily = {
	{ minutes = 5, minimum = 500 },
	{ pack = "lab" },
	{ minutes = 10, minimum = 1500 },
	{ boost = 15 * 60 },
	{ minutes = 20, minimum = 4000 },
	{ pack = "engineer" },
	{ minutes = 45, minimum = 10000, pack = "nobel" },
} :: { Reward }

-- Cadeaux de temps de jeu (minutes de jeu dans la journée)
Rewards.Playtime = {
	{ at = 5, reward = { minutes = 2, minimum = 300 } :: Reward },
	{ at = 15, reward = { minutes = 4, minimum = 800 } :: Reward },
	{ at = 30, reward = { pack = "lab" } :: Reward },
	{ at = 45, reward = { minutes = 8, minimum = 2000 } :: Reward },
	{ at = 60, reward = { boost = 10 * 60 } :: Reward },
	{ at = 90, reward = { minutes = 15, minimum = 5000, pack = "engineer" } :: Reward },
}

-- Parrainage
Rewards.Referral = {
	perFriend = { minutes = 10, minimum = 3000, pack = "engineer" } :: Reward, -- pour chaque ami qui rejoint
	welcome = { minutes = 5, minimum = 2000, pack = "lab" } :: Reward, -- pour l'ami invité (une seule fois)
	milestones = {
		{ friends = 3, reward = { pack = "nobel" } :: Reward },
		{ friends = 5, reward = { pack = "galactic", title = "ambassador" } :: Reward },
		{ friends = 10, reward = { pack = "galactic", title = "legend" } :: Reward },
	},
	maxTracked = 100, -- au-delà, on arrête de mémoriser les amis invités
}

-- Jouer avec ses amis : +10 % de revenus par ami présent sur le serveur (hors coéquipier), 3 au maximum
Rewards.FriendBonus = { perFriend = 0.1, max = 3 }

-- Titres permanents (parrainage). Les titres de champions viennent des événements (Events.luau).
Rewards.Titles = {
	ambassador = { text = "🤝 Ambassadeur", color = { 120, 220, 255 } },
	legend = { text = "🌟 Légende du recrutement", color = { 255, 200, 60 } },
}

-- Jour (nombre de jours depuis le 1er janvier 1970, UTC).
function Rewards.dayIndex(time: number): number
	return math.floor(time / Rewards.DAY)
end

local function number(value: any, default: number): number
	return if type(value) == "number" and value == value then value else default
end

function Rewards.sanitizeDaily(data: any): DailyData
	data = if type(data) == "table" then data else {}
	return { streak = math.max(0, math.floor(number(data.streak, 0))), lastDay = math.floor(number(data.lastDay, -1)) }
end

function Rewards.sanitizePlaytime(data: any): PlaytimeData
	data = if type(data) == "table" then data else {}
	return {
		day = math.floor(number(data.day, -1)),
		seconds = math.max(0, number(data.seconds, 0)),
		claimed = math.clamp(math.floor(number(data.claimed, 0)), 0, #Rewards.Playtime),
	}
end

function Rewards.sanitizeReferral(data: any): ReferralData
	data = if type(data) == "table" then data else {}
	local invited = {}
	local count = 0
	if type(data.invited) == "table" then
		for key, value in data.invited do
			if value == true and type(key) == "string" and count < Rewards.Referral.maxTracked then
				invited[key] = true
				count += 1
			end
		end
	end
	return {
		invited = invited,
		count = math.max(count, math.floor(number(data.count, 0))),
		welcomed = data.welcomed == true,
		title = if type(data.title) == "string" and Rewards.Titles[data.title] then data.title else nil,
	}
end

-- Connexion quotidienne ---------------------------------------------------------------------------------

-- État du jour : peut-on réclamer, quel jour du calendrier (1..7), quelle série en cas de réclamation.
function Rewards.dailyStatus(data: DailyData, now: number): (boolean, number, number)
	local today = Rewards.dayIndex(now)
	if data.lastDay == today then
		-- déjà réclamée aujourd'hui : on montre le jour réclamé
		local index = ((math.max(1, data.streak) - 1) % #Rewards.Daily) + 1
		return false, index, data.streak
	end
	local streak = if data.lastDay == today - 1 then data.streak + 1 else 1
	local index = ((streak - 1) % #Rewards.Daily) + 1
	return true, index, streak
end

-- Réclame la récompense du jour : renvoie la récompense (nil si déjà réclamée) et la série.
function Rewards.claimDaily(data: DailyData, now: number): (Reward?, number)
	local can, index, streak = Rewards.dailyStatus(data, now)
	if not can then
		return nil, data.streak
	end
	data.streak = streak
	data.lastDay = Rewards.dayIndex(now)
	return Rewards.Daily[index], streak
end

-- Secondes avant la prochaine récompense quotidienne (0 si elle est disponible).
function Rewards.dailyWait(data: DailyData, now: number): number
	if (Rewards.dailyStatus(data, now)) then
		return 0
	end
	return (Rewards.dayIndex(now) + 1) * Rewards.DAY - now
end

-- Temps de jeu ------------------------------------------------------------------------------------------

-- Ajoute du temps de jeu (le compteur repart à zéro quand le jour change).
function Rewards.addPlaytime(data: PlaytimeData, now: number, seconds: number)
	local today = Rewards.dayIndex(now)
	if data.day ~= today then
		data.day = today
		data.seconds = 0
		data.claimed = 0
	end
	data.seconds += math.max(0, seconds)
end

-- Prochain cadeau : index (nil si tous réclamés aujourd'hui) et secondes restantes (0 = disponible).
function Rewards.nextPlaytime(data: PlaytimeData, now: number): (number?, number)
	local claimed = if data.day == Rewards.dayIndex(now) then data.claimed else 0
	local seconds = if data.day == Rewards.dayIndex(now) then data.seconds else 0
	local entry = Rewards.Playtime[claimed + 1]
	if not entry then
		return nil, 0
	end
	return claimed + 1, math.max(0, entry.at * 60 - seconds)
end

function Rewards.claimPlaytime(data: PlaytimeData, now: number): Reward?
	Rewards.addPlaytime(data, now, 0) -- change de jour si besoin
	local index, wait = Rewards.nextPlaytime(data, now)
	if not index or wait > 0 then
		return nil
	end
	data.claimed = index
	return Rewards.Playtime[index].reward
end

-- Parrainage --------------------------------------------------------------------------------------------

-- Enregistre un ami invité ; renvoie les récompenses gagnées (vide si cet ami a déjà été compté).
function Rewards.addReferral(data: ReferralData, friendUserId: number): { Reward }
	local key = tostring(friendUserId)
	if data.invited[key] or data.count >= Rewards.Referral.maxTracked then
		return {}
	end
	data.invited[key] = true
	data.count += 1
	local rewards = { Rewards.Referral.perFriend }
	for _, milestone in Rewards.Referral.milestones do
		if milestone.friends == data.count then
			table.insert(rewards, milestone.reward)
		end
	end
	return rewards
end

-- Prochain palier de parrainage (nil si tous atteints).
function Rewards.nextMilestone(count: number): any?
	for _, milestone in Rewards.Referral.milestones do
		if milestone.friends > count then
			return milestone
		end
	end
	return nil
end

-- Bonus de revenus pour `friends` amis présents sur le serveur.
function Rewards.friendMultiplier(friends: number): number
	return 1 + Rewards.FriendBonus.perFriend * math.clamp(friends, 0, Rewards.FriendBonus.max)
end

-- Montants -------------------------------------------------------------------------------------------------

function Rewards.creditAmount(reward: Reward, incomePerSecond: number): number
	if not reward.minutes then
		return 0
	end
	return math.max(reward.minimum or 0, math.floor(incomePerSecond * reward.minutes * 60))
end

-- Texte court d'une récompense, ex. « 10 min de revenus + Paquet Ingénieur ».
-- `packName` traduit un id de paquet en nom (Research.PackById).
function Rewards.describe(reward: Reward, packName: (string) -> string): string
	local parts = {}
	if reward.credits then
		table.insert(parts, "💰 " .. reward.credits .. " crédits")
	end
	if reward.minutes then
		table.insert(parts, "💰 " .. reward.minutes .. " min de revenus")
	end
	if reward.pack then
		table.insert(parts, "🧪 " .. packName(reward.pack))
	end
	if reward.boost then
		table.insert(parts, "⚡ Surcharge x2 " .. math.floor(reward.boost / 60) .. " min")
	end
	if reward.title and Rewards.Titles[reward.title] then
		table.insert(parts, "Titre « " .. Rewards.Titles[reward.title].text .. " »")
	end
	return table.concat(parts, " + ")
end

return Rewards
