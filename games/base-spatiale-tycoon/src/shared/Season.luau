--[[
	Season — passe de saison (logique pure, testée hors de Roblox).

	Saison 1 : « Noël Galactique » (du 1er décembre 2026 au 31 janvier 2027 inclus, UTC).

	  - 30 paliers. Chaque palier coûte 250 ⭐ Étoiles de Noël.
	  - On gagne des étoiles en jouant (2 par minute de jeu) et surtout avec les défis :
	    3 défis quotidiens (renouvelés à minuit UTC) et 3 défis hebdomadaires (renouvelés le lundi).
	    Un défi terminé donne ses étoiles tout de suite.
	  - Chaque palier a une récompense gratuite et une récompense premium (passe premium, Robux).
	    Les récompenses se récupèrent dans le menu 🎄 Saison, jusqu'à 7 jours après la fin de la saison.
	  - Calendrier des 12 jours de Noël (du 24 décembre au 4 janvier) : un cadeau par jour,
	    à récupérer le jour même.

	Les objets de saison (thème, skins, traînée, titres, scientifiques exclusifs) restent pour toujours,
	mais ne seront plus jamais disponibles après la saison. Rien de payant ne fait gagner les combats :
	les skins sont purement visuels et les scientifiques exclusifs ne sont pas plus rapides que les
	Légendaires.
]]

local Season = {}

export type Reward = {
	minutes: number?, -- crédits : N minutes de revenus de la base...
	minimum: number?, -- ... au moins
	pack: string?, -- paquet de scientifique (Research.Packs)
	boost: number?, -- secondes de Surcharge x2
	stars: number?, -- étoiles de saison
	cosmetic: string?, -- objet de saison (Season.Cosmetics)
	scientist: string?, -- scientifique exclusif (Research.SeasonScientists)
}

export type Quest = {
	id: string,
	text: string, -- « %d » est remplacé par l'objectif
	stat: string, -- action suivie (voir SeasonService.progress)
	target: number,
	stars: number,
}

export type QuestState = { period: number, ids: { string }, progress: { [string]: number }, done: { [string]: boolean } }

export type Data = {
	id: string,
	stars: number,
	premium: boolean,
	claimedFree: { [string]: boolean },
	claimedPremium: { [string]: boolean },
	daily: QuestState,
	weekly: QuestState,
	calendar: { [string]: boolean },
	playSeconds: number,
	introSeen: boolean, -- cinématique d'annonce de la saison déjà vue
}

Season.DAY = 86400

Season.Current = {
	id = "noel2026",
	number = 1,
	name = "Noël Galactique",
	icon = "🎄",
	starName = "Étoiles de Noël",
	story = "Le Père Noël spatial fait sa tournée des bases dans son traîneau-fusée tiré par des rennes-robots !",
	startsAt = 1796083200, -- 1er décembre 2026, 00:00 UTC
	endsAt = 1801440000, -- 1er février 2027, 00:00 UTC (la saison dure jusqu'au 31 janvier inclus)
	claimGrace = 7 * 86400, -- récompenses encore récupérables 7 jours après la fin
	tiers = 30,
	starsPerTier = 250,
	starsPerMinute = 2, -- en jouant
	tierSkip = 5, -- paliers ajoutés par le produit « +5 paliers »
}

-- Objets de saison -------------------------------------------------------------------------------------
-- kind : theme (thème de base), armorSkin, jetpackSkin, trail, title.

Season.Cosmetics = {
	snowTrail = { kind = "trail", name = "Traînée de flocons", short = "Flocons", icon = "❄️" },
	xmasTheme = { kind = "theme", name = "Thème Noël Galactique", short = "Thème Noël", icon = "🎄", theme = "xmas" },
	workshopTheme = { kind = "theme", name = "Skin de base « Atelier du Père Noël »", short = "Atelier", icon = "🎁", theme = "workshop" },
	sleighJetpack = { kind = "jetpackSkin", name = "Jet pack traîneau", short = "Traîneau", icon = "🛷" },
	santaArmor = { kind = "armorSkin", name = "Armure du Père Noël spatial", short = "Armure", icon = "🎅" },
	titleExplorer = { kind = "title", name = "Titre « ❄️ Explorateur d'hiver »", short = "Titre", icon = "❄️", text = "❄️ Explorateur d'hiver", color = { 170, 220, 255 } },
	titleElf = { kind = "title", name = "Titre « 🎅 Lutin de l'espace »", short = "Titre", icon = "🎅", text = "🎅 Lutin de l'espace", color = { 255, 110, 110 } },
} :: { [string]: { kind: string, name: string, short: string?, icon: string, theme: string?, text: string?, color: { number }? } }

-- Emplacements d'équipement (un objet porté par emplacement)
Season.Slots = { "title", "armorSkin", "jetpackSkin", "trail" }

-- Paliers ------------------------------------------------------------------------------------------------

Season.Free = {
	-- de toutes petites surprises à chaque palier...
	{ minutes = 2, minimum = 300 },
	{ boost = 5 * 60 },
	{ pack = "lab" },
	{ minutes = 3, minimum = 500 },
	{ boost = 5 * 60 },
	{ minutes = 3, minimum = 800 },
	{ pack = "lab" },
	{ boost = 5 * 60 },
	{ minutes = 4, minimum = 1200 },
	{ cosmetic = "titleExplorer" },
	{ minutes = 4, minimum = 1500 },
	{ boost = 5 * 60 },
	{ pack = "lab" },
	{ minutes = 5, minimum = 2000 },
	{ boost = 10 * 60 },
	{ minutes = 5, minimum = 2500 },
	{ pack = "lab" },
	{ boost = 10 * 60 },
	{ minutes = 5, minimum = 3000 },
	{ pack = "lab" },
	{ minutes = 6, minimum = 3500 },
	{ boost = 10 * 60 },
	{ pack = "lab" },
	{ minutes = 6, minimum = 4000 },
	{ boost = 10 * 60 },
	{ minutes = 8, minimum = 5000 },
	{ pack = "lab" },
	{ boost = 10 * 60 },
	{ minutes = 8, minimum = 6000 },
	-- ... et le grand cadeau gratuit au dernier palier
	{ cosmetic = "workshopTheme" },
} :: { Reward }

Season.Premium = {
	{ cosmetic = "snowTrail" },
	{ minutes = 10, minimum = 1500 },
	{ pack = "engineer" },
	{ boost = 20 * 60 },
	{ cosmetic = "xmasTheme" },
	{ minutes = 15, minimum = 3000 },
	{ pack = "engineer" },
	{ cosmetic = "titleElf" },
	{ boost = 20 * 60 },
	{ cosmetic = "sleighJetpack" },
	{ minutes = 20, minimum = 6000 },
	{ pack = "nobel" },
	{ boost = 30 * 60 },
	{ minutes = 25, minimum = 8000 },
	{ cosmetic = "santaArmor" },
	{ pack = "nobel" },
	{ minutes = 30, minimum = 12000 },
	{ boost = 30 * 60 },
	{ pack = "nobel" },
	{ scientist = "lutin" },
	{ pack = "galactic" },
	{ boost = 45 * 60 },
	{ minutes = 45, minimum = 20000 },
	{ pack = "nobel" },
	{ pack = "galactic" },
	{ minutes = 60, minimum = 30000 },
	{ boost = 60 * 60 },
	{ pack = "galactic" },
	{ minutes = 60, minimum = 40000, pack = "nobel" },
	{ scientist = "santa" },
} :: { Reward }

-- Défis ------------------------------------------------------------------------------------------------
-- stat : purchases, meteors, packs, kills, raids, events, eventWins, captures, minutes, gifts.

Season.DailyQuests = {
	{ id = "d_build", text = "Achète %d constructions ou décorations", stat = "purchases", target = 5, stars = 60 },
	{ id = "d_meteor", text = "Récolte %d météorites", stat = "meteors", target = 3, stars = 60 },
	{ id = "d_pack", text = "Ouvre %d paquets de scientifiques à la Boutique", stat = "packs", target = 2, stars = 60 },
	{ id = "d_kill", text = "Élimine %d adversaires", stat = "kills", target = 3, stars = 70 },
	{ id = "d_raid", text = "Pille %d base ennemie", stat = "raids", target = 1, stars = 80 },
	{ id = "d_event", text = "Participe à %d événement de l'Arène", stat = "events", target = 1, stars = 70 },
	{ id = "d_play", text = "Joue %d minutes", stat = "minutes", target = 20, stars = 60 },
	{ id = "d_capture", text = "Prends %d fois le drapeau de l'Arène", stat = "captures", target = 1, stars = 70 },
} :: { Quest }

Season.WeeklyQuests = {
	{ id = "w_build", text = "Achète %d constructions ou décorations", stat = "purchases", target = 40, stars = 300 },
	{ id = "w_raid", text = "Pille %d bases ennemies", stat = "raids", target = 5, stars = 400 },
	{ id = "w_kill", text = "Élimine %d adversaires", stat = "kills", target = 20, stars = 400 },
	{ id = "w_event", text = "Participe à %d événements de l'Arène", stat = "events", target = 5, stars = 400 },
	{ id = "w_win", text = "Gagne %d événement de l'Arène", stat = "eventWins", target = 1, stars = 450 },
	{ id = "w_pack", text = "Ouvre %d paquets de scientifiques à la Boutique", stat = "packs", target = 15, stars = 350 },
	{ id = "w_play", text = "Joue %d minutes", stat = "minutes", target = 180, stars = 350 },
	{ id = "w_gifts", text = "Livre %d cadeaux du Père Noël (événement de l'Arène)", stat = "gifts", target = 6, stars = 400 },
} :: { Quest }

Season.QuestsPerDay = 3
Season.QuestsPerWeek = 3

Season.QuestById = {} :: { [string]: Quest }
for _, list in { Season.DailyQuests, Season.WeeklyQuests } do
	for _, quest in list do
		Season.QuestById[quest.id] = quest
	end
end

-- Calendrier des 12 jours de Noël ------------------------------------------------------------------------

Season.Calendar = {
	startDay = 20811, -- 24 décembre 2026 (jours depuis le 1er janvier 1970, UTC)
	rewards = {
		{ stars = 150, minutes = 5, minimum = 1000 },
		{ pack = "engineer" },
		{ stars = 200, boost = 15 * 60 },
		{ minutes = 15, minimum = 4000 },
		{ stars = 200, pack = "lab" },
		{ boost = 30 * 60 },
		{ stars = 250, minutes = 15, minimum = 5000 },
		{ pack = "nobel" },
		{ stars = 250, boost = 20 * 60 },
		{ minutes = 30, minimum = 10000 },
		{ stars = 300, pack = "nobel" },
		{ stars = 400, pack = "galactic" },
	} :: { Reward },
}

-- Dates ------------------------------------------------------------------------------------------------

function Season.dayIndex(time: number): number
	return math.floor(time / Season.DAY)
end

-- Semaine (commence le lundi, UTC). Le 1er janvier 1970 était un jeudi.
function Season.weekIndex(time: number): number
	return math.floor((Season.dayIndex(time) + 3) / 7)
end

function Season.isActive(time: number): boolean
	return time >= Season.Current.startsAt and time < Season.Current.endsAt
end

-- Peut-on encore récupérer les récompenses de la saison ?
function Season.canClaim(time: number): boolean
	return time >= Season.Current.startsAt and time < Season.Current.endsAt + Season.Current.claimGrace
end

function Season.secondsLeft(time: number): number
	return math.max(0, Season.Current.endsAt - time)
end

-- Jour du calendrier des 12 jours (1 à 12), nil en dehors.
function Season.calendarDay(time: number): number?
	local index = Season.dayIndex(time) - Season.Calendar.startDay + 1
	if index >= 1 and index <= #Season.Calendar.rewards then
		return index
	end
	return nil
end

-- Paliers ------------------------------------------------------------------------------------------------

function Season.maxStars(): number
	return Season.Current.tiers * Season.Current.starsPerTier
end

-- Palier atteint (0 à 30) et étoiles déjà gagnées dans le palier suivant.
function Season.tierOf(stars: number): (number, number)
	local tier = math.clamp(math.floor(stars / Season.Current.starsPerTier), 0, Season.Current.tiers)
	local into = if tier >= Season.Current.tiers then 0 else stars - tier * Season.Current.starsPerTier
	return tier, into
end

function Season.rewardAt(track: string, tier: number): Reward?
	local list = if track == "premium" then Season.Premium else Season.Free
	return list[tier]
end

local function claimedSet(data: Data, track: string): { [string]: boolean }
	return if track == "premium" then data.claimedPremium else data.claimedFree
end

-- Récompenses récupérables : { { track, tier } } dans l'ordre des paliers.
function Season.claimable(data: Data): { { track: string, tier: number } }
	local list = {}
	local tier = Season.tierOf(data.stars)
	for index = 1, tier do
		if not data.claimedFree[tostring(index)] then
			table.insert(list, { track = "free", tier = index })
		end
		if data.premium and not data.claimedPremium[tostring(index)] then
			table.insert(list, { track = "premium", tier = index })
		end
	end
	return list
end

function Season.isClaimed(data: Data, track: string, tier: number): boolean
	return claimedSet(data, track)[tostring(tier)] == true
end

function Season.markClaimed(data: Data, track: string, tier: number)
	claimedSet(data, track)[tostring(tier)] = true
end

-- Ajoute des étoiles (plafonnées au dernier palier). Renvoie les paliers nouvellement atteints.
function Season.addStars(data: Data, amount: number): { number }
	local before = Season.tierOf(data.stars)
	data.stars = math.clamp(data.stars + math.max(0, amount), 0, Season.maxStars())
	local after = Season.tierOf(data.stars)
	local reached = {}
	for tier = before + 1, after do
		table.insert(reached, tier)
	end
	return reached
end

-- Défis ------------------------------------------------------------------------------------------------

-- Choisit `count` défis différents d'une liste, de façon stable pour un joueur et une période.
function Season.pickQuests(list: { Quest }, count: number, period: number, userId: number): { string }
	-- petit générateur pseudo-aléatoire déterministe (identique sur le serveur et dans les tests)
	local seed = (period * 7919 + userId * 104729) % 2147483647
	if seed <= 0 then
		seed += 2147483646
	end
	local function nextRandom(): number
		seed = (seed * 48271) % 2147483647
		return seed / 2147483647
	end
	local pool = {}
	for index = 1, #list do
		pool[index] = list[index].id
	end
	local picked = {}
	for _ = 1, math.min(count, #pool) do
		local index = math.clamp(math.floor(nextRandom() * #pool) + 1, 1, #pool)
		table.insert(picked, pool[index])
		table.remove(pool, index)
	end
	return picked
end

local function newQuestState(period: number, ids: { string }): QuestState
	return { period = period, ids = ids, progress = {}, done = {} }
end

-- Met les défis à jour pour la période en cours (nouveaux défis à minuit / le lundi).
function Season.refreshQuests(data: Data, time: number, userId: number)
	local day = Season.dayIndex(time)
	if data.daily.period ~= day then
		data.daily = newQuestState(day, Season.pickQuests(Season.DailyQuests, Season.QuestsPerDay, day, userId))
	end
	local week = Season.weekIndex(time)
	if data.weekly.period ~= week then
		data.weekly = newQuestState(week, Season.pickQuests(Season.WeeklyQuests, Season.QuestsPerWeek, week, userId))
	end
end

-- Avance les défis qui suivent `stat`. Renvoie les défis terminés à cette occasion.
function Season.progress(data: Data, stat: string, amount: number): { Quest }
	local completed = {}
	for _, state in { data.daily, data.weekly } do
		for _, id in state.ids do
			local quest = Season.QuestById[id]
			if quest and quest.stat == stat and not state.done[id] then
				local value = math.min(quest.target, (state.progress[id] or 0) + amount)
				state.progress[id] = value
				if value >= quest.target then
					state.done[id] = true
					table.insert(completed, quest)
				end
			end
		end
	end
	return completed
end

function Season.questText(quest: Quest): string
	return (string.gsub(quest.text, "%%d", tostring(quest.target)))
end

-- Sauvegarde ------------------------------------------------------------------------------------------------

function Season.newData(): Data
	return {
		id = Season.Current.id,
		stars = 0,
		premium = false,
		claimedFree = {},
		claimedPremium = {},
		daily = newQuestState(-1, {}),
		weekly = newQuestState(-1, {}),
		calendar = {},
		playSeconds = 0,
		introSeen = false,
	}
end

local function number(value: any, default: number): number
	return if type(value) == "number" and value == value then value else default
end

local function boolSet(value: any, valid: (string) -> boolean): { [string]: boolean }
	local set = {}
	if type(value) == "table" then
		for key, flag in value do
			if flag == true and type(key) == "string" and valid(key) then
				set[key] = true
			end
		end
	end
	return set
end

local function sanitizeQuests(value: any, list: { Quest }): QuestState
	value = if type(value) == "table" then value else {}
	local allowed = {}
	for _, quest in list do
		allowed[quest.id] = quest
	end
	local ids = {}
	if type(value.ids) == "table" then
		for _, id in value.ids do
			if type(id) == "string" and allowed[id] and not table.find(ids, id) then
				table.insert(ids, id)
			end
		end
	end
	local progress = {}
	if type(value.progress) == "table" then
		for id, amount in value.progress do
			if type(id) == "string" and allowed[id] and type(amount) == "number" and amount == amount then
				progress[id] = math.clamp(amount, 0, allowed[id].target)
			end
		end
	end
	return {
		period = math.floor(number(value.period, -1)),
		ids = ids,
		progress = progress,
		done = boolSet(value.done, function(id)
			return allowed[id] ~= nil
		end),
	}
end

-- Nettoie les données de saison chargées ; une autre saison (ou rien) repart de zéro.
function Season.sanitize(value: any): Data
	if type(value) ~= "table" or value.id ~= Season.Current.id then
		return Season.newData()
	end
	local function validTier(key: string): boolean
		local tier = tonumber(key)
		return tier ~= nil and tier >= 1 and tier <= Season.Current.tiers and tier == math.floor(tier)
	end
	return {
		id = Season.Current.id,
		stars = math.clamp(number(value.stars, 0), 0, Season.maxStars()),
		premium = value.premium == true,
		claimedFree = boolSet(value.claimedFree, validTier),
		claimedPremium = boolSet(value.claimedPremium, validTier),
		daily = sanitizeQuests(value.daily, Season.DailyQuests),
		weekly = sanitizeQuests(value.weekly, Season.WeeklyQuests),
		calendar = boolSet(value.calendar, function(key)
			local day = tonumber(key)
			return day ~= nil and day >= 1 and day <= #Season.Calendar.rewards
		end),
		playSeconds = math.max(0, number(value.playSeconds, 0)),
		introSeen = value.introSeen == true,
	}
end

-- Objets possédés / portés (permanents, toutes saisons confondues).
export type Wardrobe = { owned: { [string]: boolean }, equipped: { [string]: string } }

function Season.sanitizeWardrobe(value: any): Wardrobe
	value = if type(value) == "table" then value else {}
	local owned = boolSet(value.owned, function(id)
		return Season.Cosmetics[id] ~= nil
	end)
	local equipped = {}
	if type(value.equipped) == "table" then
		for _, slot in Season.Slots do
			local id = value.equipped[slot]
			local cosmetic = if type(id) == "string" then Season.Cosmetics[id] else nil
			if cosmetic and cosmetic.kind == slot and owned[id] then
				equipped[slot] = id
			end
		end
	end
	return { owned = owned, equipped = equipped }
end

-- Textes ------------------------------------------------------------------------------------------------

-- Texte d'une récompense. `packName(id)` et `scientistName(id)` traduisent les identifiants.
function Season.describe(reward: Reward, packName: (string) -> string, scientistName: (string) -> string): string
	local parts = {}
	if reward.stars then
		table.insert(parts, "⭐ " .. reward.stars .. " étoiles")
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
	if reward.cosmetic and Season.Cosmetics[reward.cosmetic] then
		local cosmetic = Season.Cosmetics[reward.cosmetic]
		table.insert(parts, cosmetic.icon .. " " .. cosmetic.name)
	end
	if reward.scientist then
		table.insert(parts, "👩‍🔬 " .. scientistName(reward.scientist) .. " (exclusif)")
	end
	return table.concat(parts, " + ")
end

-- La récompense a-t-elle besoin d'une base (crédits, paquet, Surcharge, scientifique) ?
function Season.needsBase(reward: Reward): boolean
	return reward.minutes ~= nil or reward.pack ~= nil or reward.boost ~= nil or reward.scientist ~= nil
end

return Season
