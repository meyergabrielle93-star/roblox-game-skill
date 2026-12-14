--[[
	Research — les scientifiques et les avancées scientifiques (module pur, testable hors Roblox).

	  - À la BOUTIQUE (entre la station et l'Arène), on ouvre des PAQUETS de cartes (payés en crédits).
	    Il y a 5 paquets, de plus en plus chers. Chaque paquet contient 5 scientifiques différents,
	    un par rareté : Commun 40 %, Rare 30 %, Épique 20 %, Légendaire 9 %, Mythique 1 %.
	    Soit 25 scientifiques à collectionner. Les chances sont affichées en jeu.
	  - Chaque scientifique produit des points de recherche (PR) par seconde : plus le paquet est cher
	    et plus le scientifique est rare, plus il est rapide.
	  - Les PR font avancer la recherche en cours. Une avancée terminée débloque des armes,
	    des défenses ou un bonus de revenus.
	  - Le labo (au sous-sol de la tour) accueille au plus `maxScientists` scientifiques : on garde
	    toujours les plus rapides. Seuls ceux qui ont un poste de travail cherchent : `baseSlots` postes
	    au départ, les autres s'achètent (objets "labslot" dans Items.luau).
	  - Les avancées terminées sont CONSERVÉES après un saut hyperespace (comme les scientifiques).
	  - Un pilleur vole une partie de la recherche en cours de la base pillée, qui s'ajoute
	    à la recherche que SON équipe mène au moment du braquage.
]]

local Config = require(script.Parent.Config)

local Research = {}

-- Réglages --------------------------------------------------------------------------------

Research.maxScientists = 8
Research.baseSlots = 3 -- postes de travail au départ (les autres s'achètent au sous-sol)
Research.dismissRefund = 0.25 -- un scientifique renvoyé (labo plein de meilleurs) rembourse 25 % du paquet
Research.raidPercent = 0.25 -- part de la recherche en cours volée lors d'un pillage
Research.raidMinimum = 20 -- en dessous de 20 PR, rien à voler

-- Raretés ---------------------------------------------------------------------------------
-- `chance` : probabilité (en %) de tirer le scientifique de cette rareté dans un paquet. Total : 100.

export type Rarity = {
	id: string,
	name: string,
	chance: number,
	color: { number },
}

Research.Rarities = {
	{ id = "common", name = "Commun", chance = 40, color = { 190, 195, 205 } },
	{ id = "rare", name = "Rare", chance = 30, color = { 60, 150, 255 } },
	{ id = "epic", name = "Épique", chance = 20, color = { 175, 95, 255 } },
	{ id = "legendary", name = "Légendaire", chance = 9, color = { 255, 195, 40 } },
	{ id = "mythic", name = "Mythique", chance = 1, color = { 255, 70, 120 } },
} :: { Rarity }

Research.RarityById = {} :: { [string]: Rarity }
Research.RarityRank = {} :: { [string]: number }
for index, rarity in Research.Rarities do
	Research.RarityById[rarity.id] = rarity
	Research.RarityRank[rarity.id] = index
end

-- Paquets ------------------------------------------------------------------------------------
-- `cost` : prix en crédits (multiplié comme les bâtiments après chaque saut hyperespace).

export type Pack = {
	id: string,
	name: string,
	description: string,
	cost: number,
	color: { number },
	scientists: { ScientistType }, -- rempli plus bas à partir de Research.Scientists, du Commun au Mythique
}

-- Les 25 scientifiques ------------------------------------------------------------------------
-- `speed` : points de recherche par seconde.

export type ScientistType = {
	id: string,
	name: string,
	title: string,
	pack: string,
	rarity: string,
	speed: number,
}

Research.Packs = {
	{
		id = "intern",
		name = "Paquet Stagiaire",
		description = "Des débutants motivés. Parfait pour lancer son labo.",
		cost = 250,
		color = { 120, 200, 140 },
		scientists = {},
	},
	{
		id = "lab",
		name = "Paquet Laboratoire",
		description = "Chimistes, électroniciens et astronomes.",
		cost = 5000,
		color = { 60, 170, 255 },
		scientists = {},
	},
	{
		id = "engineer",
		name = "Paquet Ingénieur",
		description = "Les spécialistes des fusées et des robots.",
		cost = 60000,
		color = { 255, 150, 50 },
		scientists = {},
	},
	{
		id = "nobel",
		name = "Paquet Prix Nobel",
		description = "Les plus grands esprits de la galaxie.",
		cost = 600000,
		color = { 255, 205, 60 },
		scientists = {},
	},
	{
		id = "galactic",
		name = "Paquet Galactique",
		description = "Des savants venus d'ailleurs. Très, très rapides.",
		cost = 3000000,
		color = { 255, 80, 200 },
		scientists = {},
	},
} :: { Pack }

Research.Scientists = {
	-- Paquet Stagiaire
	{ id = "leo", name = "Léo Tournevis", title = "Stagiaire bricoleur", pack = "intern", rarity = "common", speed = 1 },
	{ id = "zoe", name = "Zoé Pipette", title = "Laborantine", pack = "intern", rarity = "rare", speed = 1.5 },
	{ id = "max", name = "Max Boulon", title = "Technicien", pack = "intern", rarity = "epic", speed = 2.5 },
	{ id = "nina", name = "Nina Calcul", title = "Mathématicienne prodige", pack = "intern", rarity = "legendary", speed = 4 },
	{ id = "gribouille", name = "Professeur Gribouille", title = "Génie distrait", pack = "intern", rarity = "mythic", speed = 8 },
	-- Paquet Laboratoire
	{ id = "hugo", name = "Hugo Éprouvette", title = "Chimiste", pack = "lab", rarity = "common", speed = 2 },
	{ id = "clara", name = "Clara Circuit", title = "Électronicienne", pack = "lab", rarity = "rare", speed = 3 },
	{ id = "sam", name = "Sam Orbite", title = "Astronome", pack = "lab", rarity = "epic", speed = 5 },
	{ id = "iris", name = "Iris Quasar", title = "Astrophysicienne", pack = "lab", rarity = "legendary", speed = 8 },
	{ id = "nebula", name = "Docteure Nébula", title = "Exploratrice des nébuleuses", pack = "lab", rarity = "mythic", speed = 16 },
	-- Paquet Ingénieur
	{ id = "tom", name = "Tom Propulseur", title = "Motoriste de fusées", pack = "engineer", rarity = "common", speed = 4 },
	{ id = "lina", name = "Lina Robotix", title = "Roboticienne", pack = "engineer", rarity = "rare", speed = 6 },
	{ id = "axel", name = "Axel Plasma", title = "Physicien des plasmas", pack = "engineer", rarity = "epic", speed = 10 },
	{ id = "ada", name = "Ada Cosmos", title = "Ingénieure en chef", pack = "engineer", rarity = "legendary", speed = 16 },
	{ id = "vega", name = "Commandante Vega", title = "Pilote d'essai", pack = "engineer", rarity = "mythic", speed = 32 },
	-- Paquet Prix Nobel
	{ id = "victor", name = "Victor Ionique", title = "Spécialiste des ions", pack = "nobel", rarity = "common", speed = 8 },
	{ id = "maya", name = "Maya Fusion", title = "Physicienne nucléaire", pack = "nobel", rarity = "rare", speed = 12 },
	{ id = "oscar", name = "Oscar Gravité", title = "Théoricien de la gravité", pack = "nobel", rarity = "epic", speed = 20 },
	{ id = "elsa", name = "Elsa Antimatière", title = "Chercheuse en antimatière", pack = "nobel", rarity = "legendary", speed = 32 },
	{ id = "quantik", name = "Professeur Quantik", title = "Maître du quantique", pack = "nobel", rarity = "mythic", speed = 64 },
	-- Paquet Galactique
	{ id = "r12", name = "Unité R-12", title = "Robot assistant", pack = "galactic", rarity = "common", speed = 15 },
	{ id = "xena", name = "Xéna Hyperdrive", title = "Navigatrice interstellaire", pack = "galactic", rarity = "rare", speed = 24 },
	{ id = "clone", name = "Le Clone du Professeur", title = "Expérience réussie (ou presque)", pack = "galactic", rarity = "epic", speed = 40 },
	{ id = "oracle", name = "Oracle Stellaire", title = "Lit l'avenir dans les étoiles", pack = "galactic", rarity = "legendary", speed = 64 },
	{ id = "omega", name = "Cerveau Cosmique Ω", title = "Intelligence venue d'ailleurs", pack = "galactic", rarity = "mythic", speed = 128 },
} :: { ScientistType }

Research.PackById = {} :: { [string]: Pack }
Research.ScientistById = {} :: { [string]: ScientistType }
for _, pack in Research.Packs do
	Research.PackById[pack.id] = pack
end
for _, scientist in Research.Scientists do
	Research.ScientistById[scientist.id] = scientist
	table.insert(Research.PackById[scientist.pack].scientists, scientist)
end
for _, pack in Research.Packs do
	table.sort(pack.scientists, function(a, b)
		return Research.RarityRank[a.rarity] < Research.RarityRank[b.rarity]
	end)
end

-- Scientifiques exclusifs de saison (passe de saison) : jamais dans les paquets de la Boutique,
-- et pas plus rapides qu'un Légendaire du Paquet Prix Nobel (rien de payant ne fait gagner).
-- Leur « paquet » ne sert qu'à la couleur du chapeau et de la carte.
Research.SeasonPacks = {
	{
		id = "noel",
		name = "Saison Noël Galactique",
		description = "Scientifiques exclusifs de la saison 1.",
		cost = 0,
		color = { 200, 45, 55 },
		scientists = {},
	},
} :: { Pack }

Research.SeasonScientists = {
	{ id = "lutin", name = "Lutin Ingénieur", title = "Fabricant de jouets spatiaux", pack = "noel", rarity = "epic", speed = 10 },
	{ id = "santa", name = "Père Noël Quantique", title = "Livre toutes les bases en une nuit", pack = "noel", rarity = "mythic", speed = 32 },
} :: { ScientistType }

for _, pack in Research.SeasonPacks do
	Research.PackById[pack.id] = pack
end
for _, scientist in Research.SeasonScientists do
	Research.ScientistById[scientist.id] = scientist
	table.insert(Research.PackById[scientist.pack].scientists, scientist)
end

-- Arbre des avancées ---------------------------------------------------------------------------
-- `cost` en points de recherche. `requires` : avancées à terminer avant.
-- Ce que débloque une avancée est décrit ici et appliqué ailleurs :
--   armes      -> Weapons.luau (champ `tech`)
--   défenses   -> Items.luau (champ `tech`)
--   armures, jet pack -> Gear.luau (champ `tech`)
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
		cost = 150,
		requires = {},
		incomeBonus = 1.1,
	},
	{
		id = "optics",
		name = "Optique laser",
		description = "Débloque le Pistolet laser.",
		cost = 300,
		requires = {},
	},
	{
		id = "forcefields",
		name = "Champs de force",
		description = "Débloque la Barrière laser de l'entrée.",
		cost = 600,
		requires = {},
	},
	{
		id = "alloys",
		name = "Alliages légers",
		description = "Débloque la Combinaison renforcée (-10 % de dégâts).",
		cost = 1200,
		requires = {},
	},
	{
		id = "robotics",
		name = "Robotique de combat",
		description = "Débloque les Tours de contrôle Alpha et Bêta.",
		cost = 2500,
		requires = { "forcefields" },
	},
	{
		id = "plasma",
		name = "Plasma contrôlé",
		description = "Débloque le Fusil à plasma.",
		cost = 6000,
		requires = { "optics" },
	},
	{
		id = "titanium",
		name = "Métallurgie du titane",
		description = "Débloque l'Armure en titane (-15 % de dégâts, +15 PV).",
		cost = 9000,
		requires = { "alloys" },
	},
	{
		id = "propulsion",
		name = "Propulsion ionique",
		description = "Débloque le Jet pack.",
		cost = 10000,
		requires = { "alloys" },
	},
	{
		id = "coldfusion",
		name = "Fusion froide",
		description = "+15 % de revenus.",
		cost = 12000,
		requires = { "automation" },
		incomeBonus = 1.15,
	},
	{
		id = "vaultshield",
		name = "Bouclier de coffre",
		description = "Débloque la Barrière laser du coffre.",
		cost = 20000,
		requires = { "forcefields" },
	},
	{
		id = "exoskeleton",
		name = "Exosquelettes",
		description = "Débloque l'Exo-armure (-20 % de dégâts, +30 PV).",
		cost = 30000,
		requires = { "titanium", "robotics" },
	},
	{
		id = "ions",
		name = "Physique des ions",
		description = "Débloque le Canon à ions.",
		cost = 40000,
		requires = { "plasma" },
	},
	{
		id = "targeting",
		name = "IA de visée",
		description = "Débloque les Tours de contrôle Gamma et Delta.",
		cost = 70000,
		requires = { "robotics" },
	},
	{
		id = "quantumarmor",
		name = "Blindage quantique",
		description = "Débloque l'Armure quantique (-25 % de dégâts, +50 PV).",
		cost = 90000,
		requires = { "exoskeleton" },
	},
	{
		id = "railgun",
		name = "Électromagnétisme",
		description = "Débloque le Fusil à rail.",
		cost = 120000,
		requires = { "ions" },
	},
} :: { Tech }

-- Les coûts ci-dessus sont multipliés par `costScale` (pour régler la durée de toute la recherche).
Research.costScale = 12
for _, tech in Research.Techs do
	tech.cost = math.floor(tech.cost * Research.costScale)
end

Research.TechById = {} :: { [string]: Tech }
for _, tech in Research.Techs do
	Research.TechById[tech.id] = tech
end

-- État sauvegardé ---------------------------------------------------------------------------------

-- Un scientifique du labo : `kind` = identifiant de son type (Research.Scientists).
export type Scientist = { id: number, kind: string }

export type State = {
	current: string?, -- avancée en cours
	progress: { [string]: number }, -- PR accumulés par avancée
	done: { [string]: boolean },
	scientists: { Scientist },
	discovered: { [string]: boolean }, -- collection : types déjà obtenus au moins une fois
	nextId: number,
}

function Research.newState(): State
	return { current = nil, progress = {}, done = {}, scientists = {}, discovered = {}, nextId = 1 }
end

-- Anciennes sauvegardes (scientifiques par rareté seule) : on prend le type à la vitesse la plus proche.
local LEGACY_SPEED = { common = 1, rare = 3, epic = 8, legendary = 20, mythic = 50 }
local function legacyKind(rarityId: string): string?
	local speed = LEGACY_SPEED[rarityId]
	if not speed then
		return nil
	end
	local best: ScientistType? = nil
	for _, scientist in Research.Scientists do
		if not best or math.abs(scientist.speed - speed) < math.abs(best.speed - speed) then
			best = scientist
		end
	end
	return best and best.id
end

-- Nettoie un état chargé (types incorrects, avancées ou scientifiques supprimés du jeu...).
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
	if type(state.discovered) ~= "table" then
		state.discovered = {}
	end
	if type(state.nextId) ~= "number" then
		state.nextId = 1
	end
	if state.current ~= nil and not Research.TechById[state.current] then
		state.current = nil
	end
	local clean = {}
	for _, scientist in state.scientists do
		if type(scientist) ~= "table" then
			continue
		end
		local kind = scientist.kind
		if type(kind) ~= "string" or not Research.ScientistById[kind] then
			kind = if type(scientist.rarity) == "string" then legacyKind(scientist.rarity) else nil
		end
		if kind then
			local id = if type(scientist.id) == "number" then scientist.id else state.nextId
			state.nextId = math.max(state.nextId, id + 1)
			table.insert(clean, { id = id, kind = kind })
			state.discovered[kind] = true
		end
	end
	state.scientists = clean
	for kind in state.discovered do
		if not Research.ScientistById[kind] then
			state.discovered[kind] = nil
		end
	end
	return state
end

-- Calculs -------------------------------------------------------------------------------------------

function Research.packCost(pack: Pack, rebirths: number): number
	return math.floor(pack.cost * Config.RebirthCostScale ^ rebirths)
end

-- Chance (en %) d'obtenir un scientifique en ouvrant son paquet.
function Research.chance(scientist: ScientistType): number
	return Research.RarityById[scientist.rarity].chance
end

-- Tire un scientifique du paquet : `roll` est un nombre aléatoire dans [0, 1[.
function Research.rollScientist(pack: Pack, roll: number): ScientistType
	local threshold = roll * 100
	local cumulative = 0
	for _, scientist in pack.scientists do
		cumulative += Research.chance(scientist)
		if threshold < cumulative then
			return scientist
		end
	end
	return pack.scientists[#pack.scientists]
end

function Research.speed(scientist: Scientist): number
	local kind = Research.ScientistById[scientist.kind]
	return if kind then kind.speed else 0
end

-- Tirage limité aux raretés `minRarity` et au-delà (pack de départ). Chances renormalisées.
function Research.oddsAtLeast(pack: Pack, minRarity: string): { { scientist: ScientistType, chance: number } }
	local minRank = Research.RarityRank[minRarity] or 1
	local total = 0
	for _, scientist in pack.scientists do
		if Research.RarityRank[scientist.rarity] >= minRank then
			total += Research.chance(scientist)
		end
	end
	local list = {}
	for _, scientist in pack.scientists do
		if Research.RarityRank[scientist.rarity] >= minRank then
			table.insert(list, { scientist = scientist, chance = Research.chance(scientist) / total * 100 })
		end
	end
	return list
end

function Research.rollAtLeast(pack: Pack, minRarity: string, roll: number): ScientistType
	local odds = Research.oddsAtLeast(pack, minRarity)
	local threshold = roll * 100
	local cumulative = 0
	for _, entry in odds do
		cumulative += entry.chance
		if threshold < cumulative then
			return entry.scientist
		end
	end
	return odds[#odds].scientist
end

-- Points de recherche produits par seconde par le labo : les `slots` scientifiques les plus rapides
-- (ceux qui ont un poste de travail), multipliés par `multiplier` (supercalculateurs...).
-- La liste est toujours triée du plus rapide au plus lent (voir addScientist).
function Research.rate(scientists: { Scientist }, slots: number?, multiplier: number?): number
	local limit = slots or Research.maxScientists
	local total = 0
	for index, scientist in scientists do
		if index > limit then
			break
		end
		total += Research.speed(scientist)
	end
	return total * (multiplier or 1)
end

-- Vitesse en texte : "1,5" ou "16".
function Research.speedText(speed: number): string
	if speed % 1 == 0 then
		return tostring(math.floor(speed))
	end
	return (string.gsub(string.format("%.1f", speed), "%.", ","))
end

-- Vitesse moyenne d'un scientifique tiré dans un paquet.
function Research.expectedSpeed(pack: Pack): number
	local total = 0
	for _, scientist in pack.scientists do
		total += scientist.speed * Research.chance(scientist) / 100
	end
	return total
end

-- Ajoute un scientifique ; si le labo est plein, on garde les plus rapides.
-- Renvoie true si le nouveau scientifique est gardé.
function Research.addScientist(scientists: { Scientist }, scientist: Scientist, max: number?): boolean
	table.insert(scientists, scientist)
	table.sort(scientists, function(a, b)
		local sa, sb = Research.speed(a), Research.speed(b)
		if sa ~= sb then
			return sa > sb
		end
		return a.id < b.id -- à vitesse égale, les plus anciens restent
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

-- Nombre de scientifiques différents déjà obtenus (sur 25).
function Research.collectionCount(discovered: { [string]: boolean }): number
	local count = 0
	for _, scientist in Research.Scientists do
		if discovered[scientist.id] then
			count += 1
		end
	end
	return count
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
