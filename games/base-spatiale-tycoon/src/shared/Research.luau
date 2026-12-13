--[[
	Research — les scientifiques et les avancées scientifiques (module pur, testable hors Roblox).

	  - On recrute des scientifiques en ouvrant un PAQUET (payé en crédits). Le paquet tire au sort
	    une rareté selon ses chances (affichées en jeu). Plus le paquet est cher, meilleures sont les chances.
	  - Chaque scientifique produit des points de recherche (PR) par seconde selon sa rareté.
	  - Les PR font avancer la recherche en cours. Une avancée terminée débloque des armes,
	    des défenses ou un bonus de revenus.
	  - Le labo accueille au plus `maxScientists` scientifiques : on garde toujours les meilleurs.
	  - Un pilleur vole une partie de la recherche en cours de la base pillée, qui s'ajoute
	    à la recherche que SON équipe mène au moment du braquage.
]]

local Research = {}

-- Réglages --------------------------------------------------------------------------------

Research.maxScientists = 6
Research.dismissRefund = 0.25 -- un scientifique renvoyé (labo plein de meilleurs) rembourse 25 % du paquet
Research.raidPercent = 0.25 -- part de la recherche en cours volée lors d'un pillage
Research.raidMinimum = 20 -- en dessous de 20 PR, rien à voler

-- Raretés ---------------------------------------------------------------------------------

export type Rarity = {
	id: string,
	name: string,
	speed: number, -- points de recherche par seconde
	color: { number },
}

Research.Rarities = {
	{ id = "common", name = "Commun", speed = 1, color = { 190, 195, 205 } },
	{ id = "rare", name = "Rare", speed = 3, color = { 60, 150, 255 } },
	{ id = "epic", name = "Épique", speed = 8, color = { 175, 95, 255 } },
	{ id = "legendary", name = "Légendaire", speed = 20, color = { 255, 195, 40 } },
	{ id = "mythic", name = "Mythique", speed = 50, color = { 255, 70, 120 } },
} :: { Rarity }

Research.RarityById = {} :: { [string]: Rarity }
Research.RarityRank = {} :: { [string]: number }
for index, rarity in Research.Rarities do
	Research.RarityById[rarity.id] = rarity
	Research.RarityRank[rarity.id] = index
end

-- Paquets ------------------------------------------------------------------------------------
-- Prix = le plus grand entre `minCost` et `incomeSeconds` secondes de revenus de la base :
-- un paquet reste intéressant du début à la fin de la partie.
-- `odds` en pourcentage (total 100), affichés dans le jeu.

export type Pack = {
	id: string,
	name: string,
	description: string,
	minCost: number,
	incomeSeconds: number,
	odds: { [string]: number },
}

Research.Packs = {
	{
		id = "intern",
		name = "Paquet Stagiaire",
		description = "Surtout des scientifiques communs.",
		minCost = 150,
		incomeSeconds = 45,
		odds = { common = 75, rare = 22, epic = 3 },
	},
	{
		id = "researcher",
		name = "Paquet Chercheur",
		description = "De bonnes chances d'obtenir un Rare ou un Épique.",
		minCost = 1500,
		incomeSeconds = 240,
		odds = { common = 35, rare = 45, epic = 17, legendary = 3 },
	},
	{
		id = "nobel",
		name = "Paquet Prix Nobel",
		description = "Jamais de Commun, et une chance de Mythique !",
		minCost = 12000,
		incomeSeconds = 900,
		odds = { rare = 30, epic = 45, legendary = 20, mythic = 5 },
	},
} :: { Pack }

Research.PackById = {} :: { [string]: Pack }
for _, pack in Research.Packs do
	Research.PackById[pack.id] = pack
end

-- Arbre des avancées ---------------------------------------------------------------------------
-- `cost` en points de recherche. `requires` : avancées à terminer avant.
-- Ce que débloque une avancée est décrit ici et appliqué ailleurs :
--   armes      -> Weapons.luau (champ `tech`)
--   défenses   -> Items.luau (champ `tech`)
--   `incomeBonus` -> multiplicateur de revenus (Economy.teamMultiplier)

export type Tech = {
	id: string,
	name: string,
	description: string,
	cost: number,
	requires: { string },
	incomeBonus: number?,
}

Research.Techs = {
	{
		id = "automation",
		name = "Automatisation",
		description = "+10 % de revenus.",
		cost = 200,
		requires = {},
		incomeBonus = 1.1,
	},
	{
		id = "optics",
		name = "Optique laser",
		description = "Débloque le Pistolet laser.",
		cost = 400,
		requires = {},
	},
	{
		id = "forcefields",
		name = "Champs de force",
		description = "Débloque la Barrière laser de l'entrée.",
		cost = 800,
		requires = {},
	},
	{
		id = "robotics",
		name = "Robotique de combat",
		description = "Débloque les Tours de contrôle Alpha et Bêta.",
		cost = 2000,
		requires = { "forcefields" },
	},
	{
		id = "plasma",
		name = "Plasma contrôlé",
		description = "Débloque le Fusil à plasma.",
		cost = 4000,
		requires = { "optics" },
	},
	{
		id = "coldfusion",
		name = "Fusion froide",
		description = "+15 % de revenus.",
		cost = 6000,
		requires = { "automation" },
		incomeBonus = 1.15,
	},
	{
		id = "vaultshield",
		name = "Bouclier de coffre",
		description = "Débloque la Barrière laser du coffre.",
		cost = 9000,
		requires = { "forcefields" },
	},
	{
		id = "ions",
		name = "Physique des ions",
		description = "Débloque le Canon à ions.",
		cost = 15000,
		requires = { "plasma" },
	},
	{
		id = "targeting",
		name = "IA de visée",
		description = "Débloque les Tours de contrôle Gamma et Delta.",
		cost = 25000,
		requires = { "robotics" },
	},
	{
		id = "railgun",
		name = "Électromagnétisme",
		description = "Débloque le Fusil à rail.",
		cost = 40000,
		requires = { "ions" },
	},
} :: { Tech }

Research.TechById = {} :: { [string]: Tech }
for _, tech in Research.Techs do
	Research.TechById[tech.id] = tech
end

-- État sauvegardé ---------------------------------------------------------------------------------

export type Scientist = { id: number, rarity: string, name: string }

export type State = {
	current: string?, -- avancée en cours
	progress: { [string]: number }, -- PR accumulés par avancée
	done: { [string]: boolean },
	scientists: { Scientist },
	nextId: number,
}

function Research.newState(): State
	return { current = nil, progress = {}, done = {}, scientists = {}, nextId = 1 }
end

-- Nettoie un état chargé (types incorrects, avancées supprimées du jeu...).
function Research.sanitize(state: any): State
	if type(state) ~= "table" then
		return Research.newState()
	end
	if type(state.progress) ~= "table" then
		state.progress = {}
	end
	if type(state.done) ~= "table" then
		state.done = {}
	end
	if type(state.scientists) ~= "table" then
		state.scientists = {}
	end
	if type(state.nextId) ~= "number" then
		state.nextId = 1
	end
	if state.current ~= nil and not Research.TechById[state.current] then
		state.current = nil
	end
	local clean = {}
	for _, scientist in state.scientists do
		if type(scientist) == "table" and Research.RarityById[scientist.rarity] then
			table.insert(clean, scientist)
		end
	end
	state.scientists = clean
	return state
end

-- Calculs -------------------------------------------------------------------------------------------

function Research.packCost(pack: Pack, incomePerSecond: number): number
	return math.max(pack.minCost, math.floor(incomePerSecond * pack.incomeSeconds))
end

-- Tire une rareté : `roll` est un nombre aléatoire dans [0, 1[.
function Research.rollRarity(pack: Pack, roll: number): string
	local threshold = roll * 100
	local cumulative = 0
	local last = "common"
	for _, rarity in Research.Rarities do
		local chance = pack.odds[rarity.id] or 0
		if chance > 0 then
			cumulative += chance
			last = rarity.id
			if threshold < cumulative then
				return rarity.id
			end
		end
	end
	return last
end

function Research.speed(scientist: Scientist): number
	local rarity = Research.RarityById[scientist.rarity]
	return if rarity then rarity.speed else 0
end

-- Points de recherche produits par seconde par tout le labo.
function Research.rate(scientists: { Scientist }): number
	local total = 0
	for _, scientist in scientists do
		total += Research.speed(scientist)
	end
	return total
end

-- Ajoute un scientifique ; si le labo est plein, on garde les meilleurs.
-- Renvoie true si le nouveau scientifique est gardé.
function Research.addScientist(scientists: { Scientist }, scientist: Scientist, max: number?): boolean
	table.insert(scientists, scientist)
	table.sort(scientists, function(a, b)
		local ra, rb = Research.RarityRank[a.rarity] or 0, Research.RarityRank[b.rarity] or 0
		if ra ~= rb then
			return ra > rb
		end
		return a.id < b.id -- à rareté égale, les plus anciens restent
	end)
	local limit = max or Research.maxScientists
	local kept = true
	while #scientists > limit do
		local removed = table.remove(scientists) :: Scientist
		if removed == scientist then
			kept = false
		end
	end
	return kept
end

function Research.isAvailable(techId: string, done: { [string]: boolean }): boolean
	local tech = Research.TechById[techId]
	if not tech or done[techId] then
		return false
	end
	for _, requirement in tech.requires do
		if not done[requirement] then
			return false
		end
	end
	return true
end

-- Avancée disponible la moins chère (choisie automatiquement quand rien n'est en cours).
function Research.nextAvailable(done: { [string]: boolean }): Tech?
	local best: Tech? = nil
	for _, tech in Research.Techs do
		if Research.isAvailable(tech.id, done) and (not best or tech.cost < best.cost) then
			best = tech
		end
	end
	return best
end

-- Multiplicateur de revenus apporté par les avancées terminées.
function Research.incomeBonus(done: { [string]: boolean }): number
	local bonus = 1
	for _, tech in Research.Techs do
		if done[tech.id] and tech.incomeBonus then
			bonus *= tech.incomeBonus
		end
	end
	return bonus
end

-- Points de recherche qu'un pilleur peut voler sur la recherche en cours d'une base.
function Research.stealAmount(state: State): number
	local current = state.current
	if not current then
		return 0
	end
	local amount = math.floor((state.progress[current] or 0) * Research.raidPercent)
	return if amount >= Research.raidMinimum then amount else 0
end

-- Ajoute des points à une avancée. Renvoie true si elle vient d'être terminée.
function Research.addProgress(state: State, techId: string, amount: number): boolean
	local tech = Research.TechById[techId]
	if not tech or state.done[techId] or amount <= 0 then
		return false
	end
	local value = (state.progress[techId] or 0) + amount
	if value >= tech.cost then
		state.progress[techId] = nil
		state.done[techId] = true
		if state.current == techId then
			state.current = nil
		end
		return true
	end
	state.progress[techId] = value
	return false
end

return Research
