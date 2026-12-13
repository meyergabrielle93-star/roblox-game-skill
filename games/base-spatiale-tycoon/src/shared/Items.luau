--[[
	Items — catalogue de tout ce qui s'achète dans une base, et plan de la base.

	Coordonnées LOCALES à la base (en studs) :
	  x : gauche/droite, de -70 à 70
	  z : de -80 (entrée, côté hub) à 80 (fond de la base)
	  y = 0 : le sol de la base

	Types d'objets (kind) :
	  "dropper"    foreuse : fait tomber un cristal de valeur `value` toutes les `interval` s sur un tapis
	  "upgrader"   scanner placé au-dessus d'un tapis : multiplie la valeur des cristaux qui passent (`mult`)
	  "line"       nouvelle ligne de production (tapis + raffinerie)
	  "passive"    bâtiment qui rapporte `passive` crédits par seconde
	  "multiplier" bâtiment qui multiplie TOUS les revenus de la base (`globalMult`)
	  "rocket"     fusée finale : débloque le saut hyperespace (renaissance)
	  "barrier"    barrière laser : blesse les ennemis qui la traversent (`damage` toutes les `cooldown` s)
	  "tower"      tour de contrôle avec un tireur : tire sur les ennemis à portée (`range`),
	               `damage` toutes les `interval` s ; peut être détruite (`health`) puis se répare

	`requires` : liste d'objets à posséder avant que le bouton d'achat n'apparaisse.
]]

export type Item = {
	id: string,
	order: number,
	name: string,
	description: string,
	kind: string,
	cost: number,
	requires: { string },
	tier: number,
	line: number?,
	x: number,
	z: number,
	padX: number,
	padZ: number,
	footprint: { x: number, z: number },
	value: number?,
	interval: number?,
	mult: number?,
	passive: number?,
	globalMult: number?,
	damage: number?,
	cooldown: number?,
	range: number?,
	health: number?,
	zone: { x: number, z: number, sx: number, sz: number, height: number }?,
	tech: string?, -- avancée scientifique nécessaire (voir Research.luau)
	group: string?, -- décorations : chantier auquel appartient l'étape
	areas: { { x: number, z: number, sx: number, sz: number } }?, -- emprises en plus de `footprint`
}

local Items = {}

-- Plan de la base -------------------------------------------------------------

Items.Layout = {
	Lines = {
		[1] = { z = -35, dropperZ = -45, padZ = -55 },
		[2] = { z = -2, dropperZ = 8, padZ = 18 },
	},
	Belt = { xMin = -60, xMax = 46, topY = 4, width = 6 },
	Refinery = { x = 54, sizeX = 16, sizeZ = 14 },
	Collector = { x = 43, sizeX = 6 }, -- zone où les cristaux sont convertis en crédits
	DropY = 7, -- hauteur d'apparition des cristaux
	ClaimPad = { x = 0, z = -68 },
	Spawn = { x = 0, z = -62 },
	Gate = { z = -78 },
	MeteorSpots = {
		{ x = -45, z = -18 },
		{ x = -20, z = -18 },
		{ x = 22, z = -18 },
		{ x = 45, z = -18 },
		{ x = -45, z = -66 },
		{ x = 45, z = -66 },
		{ x = -64, z = 30 },
		{ x = 64, z = 64 },
	},
	-- Coffre-fort de la base (toujours présent) : reçoit les revenus automatiques.
	Vault = { x = 58, z = 32, size = 10 },
	-- Centre de recherche (toujours présent) : terminal de recrutement + 6 places de scientifiques.
	Lab = { x = -62.5, z = 64, sx = 12, sz = 24 },
	-- Chantiers de décoration : emprise (x, z, sx, sz) et bouton d'achat commun (padX, padZ).
	Decor = {
		guard = { x = 29, z = -71, sx = 14, sz = 10, padX = 29, padZ = -61 }, -- poste de garde
		shuttle = { x = -33, z = -71, sx = 14, sz = 11, padX = -33, padZ = -61 }, -- aire de la navette
		garden = { x = 21, z = 38, sx = 12, sz = 14, padX = 21, padZ = 26 }, -- jardin
		statue = { x = -36.5, z = 38, sx = 10, sz = 12, padX = -36.5, padZ = 26 }, -- statue
		observatory = { x = -7.5, z = 38, sx = 10, sz = 12, padX = -7.5, padZ = 26 }, -- observatoire
		hangar = { x = 23, z = 65, sx = 12, sz = 18, padX = 23, padZ = 49 }, -- hangar à drones
		beacon = { x = -27, z = 64, sx = 8, sz = 14, padX = -27, padZ = 49 }, -- phare
		holo = { x = -1, z = 64, sx = 8, sz = 12, padX = -1, padZ = 49 }, -- hologramme
		ramparts = { padX = -63, padZ = 10 }, -- bouton des remparts (le long du mur gauche)
	},
	-- Remparts : murs pleins (avec fenêtres) juste à l'intérieur de la clôture de la base.
	Ramparts = {
		left = { x = -68.7, z = -14.1, sx = 1, sz = 128.2 }, -- s'arrête avant le centre de recherche
		right = { x = 68.7, z = 0, sx = 1, sz = 156.4 },
		back = { x = 0, z = 78.7, sx = 138.4, sz = 1 },
		frontLeft = { x = -42.6, z = -78.7, sx = 53.2, sz = 1 }, -- de l'angle au portail
		frontRight = { x = 42.6, z = -78.7, sx = 53.2, sz = 1 },
	},
}

local L = Items.Layout.Lines

-- Catalogue ---------------------------------------------------------------------
-- L'ordre de la liste = l'ordre "logique" de progression (utilisé par le guide).

local list: { any } = {
	-- Palier 1 — Avant-poste --------------------------------------------------
	{
		id = "drill_1", name = "Foreuse lunaire", kind = "dropper", tier = 1, line = 1, x = -52,
		cost = 0, value = 4, interval = 2.5, requires = {},
		description = "Extrait des cristaux de régolithe.",
	},
	{
		id = "drill_2", name = "Foreuse lunaire II", kind = "dropper", tier = 1, line = 1, x = -40,
		cost = 50, value = 6, interval = 2.5, requires = { "drill_1" },
		description = "Une deuxième foreuse sur la ligne 1.",
	},
	{
		id = "solar", name = "Panneaux solaires", kind = "passive", tier = 1, x = -50, z = 38,
		padX = -50, padZ = 26, footprint = { x = 14, z = 12 },
		cost = 180, passive = 3, requires = { "drill_1" },
		description = "Énergie gratuite, même sans tapis.",
	},
	{
		id = "drill_3", name = "Foreuse à plasma", kind = "dropper", tier = 1, line = 1, x = -28,
		cost = 400, value = 14, interval = 2.5, requires = { "drill_2" },
		description = "Fond la roche pour en extraire plus.",
	},
	{
		id = "scan_1", name = "Scanner de pureté", kind = "upgrader", tier = 1, line = 1, x = 12,
		cost = 900, mult = 1.5, requires = { "drill_3" },
		description = "Cristaux de la ligne 1 : valeur x1,5.",
	},
	{
		id = "barrier_gate", name = "Barrière laser (entrée)", kind = "barrier", tier = 1, x = 0, z = -78,
		padX = -20, padZ = -68, footprint = { x = 26, z = 4 },
		zone = { x = 0, z = -77, sx = 26, sz = 6, height = 14 },
		cost = 700, damage = 20, cooldown = 0.5, requires = {}, tech = "forcefields",
		description = "Blesse les ennemis qui franchissent l'entrée.",
	},
	{
		id = "tower_1", name = "Tour de contrôle Alpha", kind = "tower", tier = 2, x = -60, z = -70,
		padX = -60, padZ = -60, footprint = { x = 8, z = 8 },
		cost = 2500, damage = 8, range = 75, interval = 1.2, health = 300, requires = {}, tech = "robotics",
		description = "Un tireur protège l'entrée de la base.",
	},
	-- Palier 2 — Colonie --------------------------------------------------------
	{
		id = "habitat", name = "Module d'habitation", kind = "passive", tier = 2, x = -22, z = 38,
		padX = -22, padZ = 26, footprint = { x = 16, z = 8 },
		cost = 1800, passive = 12, requires = { "solar", "scan_1" },
		description = "Des colons s'installent et travaillent.",
	},
	{
		id = "drill_4", name = "Foreuse cristalline", kind = "dropper", tier = 2, line = 1, x = -16,
		cost = 3500, value = 40, interval = 2.5, requires = { "scan_1" },
		description = "Extrait des cristaux purs.",
	},
	{
		id = "line_2", name = "Seconde ligne d'extraction", kind = "line", tier = 2, line = 2,
		x = -7, z = -2, padX = 0, padZ = -18, footprint = { x = 106, z = 6 },
		cost = 7500, requires = { "drill_4" },
		description = "Un nouveau tapis et une raffinerie.",
	},
	{
		id = "tower_2", name = "Tour de contrôle Bêta", kind = "tower", tier = 2, x = 60, z = -70,
		padX = 60, padZ = -60, footprint = { x = 8, z = 8 },
		cost = 9000, damage = 10, range = 80, interval = 1.0, health = 400, requires = { "tower_1" }, tech = "robotics",
		description = "Deuxième tour, de l'autre côté de l'entrée.",
	},
	{
		id = "drill_5", name = "Foreuse quantique", kind = "dropper", tier = 2, line = 2, x = -52,
		cost = 11000, value = 90, interval = 2.5, requires = { "line_2" },
		description = "Première foreuse de la ligne 2.",
	},
	{
		id = "greenhouse", name = "Serre hydroponique", kind = "passive", tier = 2, x = 6, z = 38,
		padX = 6, padZ = 26, footprint = { x = 14, z = 12 },
		cost = 18000, passive = 55, requires = { "habitat", "line_2" },
		description = "Nourriture pour toute la colonie.",
	},
	{
		id = "laser_2", name = "Laser de raffinage", kind = "upgrader", tier = 2, line = 2, x = 12,
		cost = 28000, mult = 2, requires = { "drill_5" },
		description = "Cristaux de la ligne 2 : valeur x2.",
	},
	-- Palier 3 — Station ---------------------------------------------------------
	{
		id = "drill_6", name = "Foreuse à fusion", kind = "dropper", tier = 3, line = 2, x = -40,
		cost = 45000, value = 200, interval = 2.5, requires = { "laser_2" },
		description = "Chauffe le noyau de l'astéroïde.",
	},
	{
		id = "barrier_vault", name = "Barrière laser du coffre", kind = "barrier", tier = 3, x = 58, z = 32,
		padX = 44, padZ = 30, footprint = { x = 18, z = 18 },
		zone = { x = 58, z = 32, sx = 18, sz = 18, height = 10 },
		cost = 40000, damage = 6, cooldown = 0.5, requires = { "barrier_gate" }, tech = "vaultshield",
		description = "Les pilleurs souffrent autour du coffre.",
	},
	{
		id = "lab", name = "Laboratoire de recherche", kind = "multiplier", tier = 3, x = 34, z = 38,
		padX = 34, padZ = 26, footprint = { x = 12, z = 12 },
		cost = 70000, globalMult = 1.25, requires = { "greenhouse" },
		description = "+25 % sur TOUS les revenus de la base.",
	},
	{
		id = "antenna", name = "Antenne de communication", kind = "passive", tier = 3, x = 10, z = 64,
		padX = 10, padZ = 49, footprint = { x = 10, z = 10 },
		cost = 110000, passive = 180, requires = { "lab" },
		description = "Vend vos données à la Terre.",
	},
	{
		id = "tower_3", name = "Tour de contrôle Gamma", kind = "tower", tier = 3, x = -64, z = -18,
		padX = -54, padZ = -18, footprint = { x = 8, z = 8 },
		cost = 120000, damage = 14, range = 85, interval = 0.9, health = 600, requires = { "tower_2" }, tech = "targeting",
		description = "Surveille le flanc gauche de la base.",
	},
	{
		id = "drill_7", name = "Foreuse à antimatière", kind = "dropper", tier = 3, line = 1, x = -4,
		cost = 170000, value = 500, interval = 2.5, requires = { "drill_6" },
		description = "Instable... mais très rentable.",
	},
	{
		id = "dome", name = "Dôme biosphère", kind = "passive", tier = 3, x = -44, z = 64,
		padX = -44, padZ = 49, footprint = { x = 22, z = 22 },
		cost = 260000, passive = 420, requires = { "antenna" },
		description = "Une forêt entière sous verre.",
	},
	{
		id = "accel_1", name = "Accélérateur de particules", kind = "upgrader", tier = 3, line = 1, x = 26,
		cost = 380000, mult = 2.5, requires = { "drill_7" },
		description = "Cristaux de la ligne 1 : valeur x2,5.",
	},
	-- Palier 4 — Métropole -------------------------------------------------------
	{
		id = "drill_8", name = "Extracteur stellaire", kind = "dropper", tier = 4, line = 2, x = -28,
		cost = 560000, value = 1200, interval = 2.5, requires = { "accel_1" },
		description = "Aspire la poussière d'étoile.",
	},
	{
		id = "reactor", name = "Réacteur à fusion", kind = "multiplier", tier = 4, x = -14, z = 64,
		padX = -14, padZ = 49, footprint = { x = 14, z = 14 },
		cost = 850000, globalMult = 1.5, requires = { "dome" },
		description = "+50 % sur TOUS les revenus de la base.",
	},
	{
		id = "tower_4", name = "Tour de contrôle Delta", kind = "tower", tier = 4, x = 64, z = -18,
		padX = 54, padZ = -18, footprint = { x = 8, z = 8 },
		cost = 700000, damage = 18, range = 90, interval = 0.8, health = 800, requires = { "tower_3" }, tech = "targeting",
		description = "La tour la plus puissante, côté coffre.",
	},
	{
		id = "launchpad", name = "Rampe de lancement", kind = "passive", tier = 4, x = 42, z = 64,
		padX = 36, padZ = 49, footprint = { x = 22, z = 22 },
		cost = 1300000, passive = 1500, requires = { "reactor" },
		description = "Le port spatial de la base.",
	},
	{
		id = "drill_9", name = "Foreuse à matière noire", kind = "dropper", tier = 4, line = 2, x = -16,
		cost = 2000000, value = 3000, interval = 2.5, requires = { "drill_8" },
		description = "La foreuse ultime.",
	},
	{
		id = "prism_2", name = "Prisme stellaire", kind = "upgrader", tier = 4, line = 2, x = 26,
		cost = 3000000, mult = 2, requires = { "drill_9" },
		description = "Cristaux de la ligne 2 : valeur x2 de plus.",
	},
	{
		id = "rocket", name = "Fusée interstellaire", kind = "rocket", tier = 4, x = 42, z = 64,
		padX = 50, padZ = 49, footprint = { x = 8, z = 8 },
		cost = 6000000, requires = { "launchpad", "prism_2" },
		description = "Débloque le SAUT HYPERESPACE !",
	},

	-- Décorations ------------------------------------------------------------------
	-- Pas de revenus : de petits achats pas chers entre deux gros bâtiments.
	-- Poste de garde (à droite de l'entrée)
	{ id = "guard_floor", name = "Dalle du poste de garde", kind = "decor", group = "guard", cost = 60, requires = { "drill_2" },
		description = "Les fondations d'un petit poste de garde." },
	{ id = "guard_walls", name = "Murs du poste de garde", kind = "decor", group = "guard", cost = 150, requires = { "guard_floor", "solar" },
		description = "Des murs en métal, avec une porte." },
	{ id = "guard_windows", name = "Fenêtres du poste de garde", kind = "decor", group = "guard", cost = 300, requires = { "guard_walls", "drill_3" },
		description = "Des vitres pour surveiller l'entrée." },
	{ id = "guard_roof", name = "Toit du poste de garde", kind = "decor", group = "guard", cost = 500, requires = { "guard_windows", "scan_1" },
		description = "Un toit, une antenne et de la lumière." },
	{ id = "guard_sign", name = "Enseigne du poste de garde", kind = "decor", group = "guard", cost = 900, requires = { "guard_roof", "habitat" },
		description = "Une enseigne et un projecteur sur le toit." },
	-- Navette (à gauche de l'entrée)
	{ id = "shuttle_pad", name = "Aire d'atterrissage", kind = "decor", group = "shuttle", cost = 1200, requires = { "drill_4" },
		description = "Une piste pour poser une navette." },
	{ id = "shuttle_lights", name = "Balises d'atterrissage", kind = "decor", group = "shuttle", cost = 2000, requires = { "shuttle_pad", "line_2" },
		description = "Des balises et deux mâts d'éclairage." },
	{ id = "shuttle_ship", name = "Navette de la base", kind = "decor", group = "shuttle", cost = 4000, requires = { "shuttle_lights", "drill_5" },
		description = "Une navette aux couleurs de la base." },
	-- Remparts (tout autour de la base)
	{ id = "rampart_left", name = "Rempart gauche", kind = "decor", group = "ramparts", cost = 3000, requires = { "drill_5" },
		description = "Un vrai mur le long du côté gauche." },
	{ id = "rampart_right", name = "Rempart droit", kind = "decor", group = "ramparts", cost = 5000, requires = { "rampart_left", "greenhouse" },
		description = "Un vrai mur le long du côté droit." },
	{ id = "rampart_back", name = "Rempart du fond", kind = "decor", group = "ramparts", cost = 7000, requires = { "rampart_right", "laser_2" },
		description = "Un vrai mur au fond de la base." },
	{ id = "rampart_front", name = "Remparts de l'entrée", kind = "decor", group = "ramparts", cost = 9000, requires = { "rampart_back", "drill_6" },
		description = "Ferme l'avant de la base, jusqu'au portail." },
	{ id = "rampart_windows", name = "Baies vitrées des remparts", kind = "decor", group = "ramparts", cost = 14000, requires = { "rampart_front", "lab" },
		description = "Des vitres dans toutes les ouvertures." },
	{ id = "rampart_lights", name = "Projecteurs des remparts", kind = "decor", group = "ramparts", cost = 20000, requires = { "rampart_windows", "antenna" },
		description = "Des projecteurs tout le long des murs." },
	-- Jardin (entre la serre et le laboratoire)
	{ id = "garden_paving", name = "Place pavée", kind = "decor", group = "garden", cost = 4000, requires = { "greenhouse" },
		description = "Une petite place dallée." },
	{ id = "garden_benches", name = "Bancs et lampadaires", kind = "decor", group = "garden", cost = 6000, requires = { "garden_paving", "laser_2" },
		description = "De quoi se reposer entre deux raids." },
	{ id = "garden_crystals", name = "Jardin de cristaux", kind = "decor", group = "garden", cost = 10000, requires = { "garden_benches", "drill_6" },
		description = "Des bacs de plantes et de cristaux lumineux." },
	{ id = "garden_fountain", name = "Fontaine de plasma", kind = "decor", group = "garden", cost = 18000, requires = { "garden_crystals", "lab" },
		description = "Le centre de la place." },
	-- Statue (entre les panneaux solaires et l'habitat)
	{ id = "statue_base", name = "Socle de la statue", kind = "decor", group = "statue", cost = 15000, requires = { "lab" },
		description = "Un socle en pierre pour un héros." },
	{ id = "statue", name = "Statue d'astronaute", kind = "decor", group = "statue", cost = 25000, requires = { "statue_base", "antenna" },
		description = "En l'honneur des premiers colons." },
	{ id = "statue_flags", name = "Drapeaux d'honneur", kind = "decor", group = "statue", cost = 35000, requires = { "statue", "drill_7" },
		description = "Deux drapeaux et des projecteurs." },
	-- Observatoire (entre l'habitat et la serre)
	{ id = "obs_base", name = "Tour de l'observatoire", kind = "decor", group = "observatory", cost = 30000, requires = { "antenna" },
		description = "La base d'un observatoire." },
	{ id = "obs_dome", name = "Coupole de l'observatoire", kind = "decor", group = "observatory", cost = 50000, requires = { "obs_base", "drill_7" },
		description = "Une coupole vitrée." },
	{ id = "obs_telescope", name = "Télescope géant", kind = "decor", group = "observatory", cost = 80000, requires = { "obs_dome", "dome" },
		description = "Pour observer les bases ennemies..." },
	-- Hangar (entre l'antenne et la rampe de lancement)
	{ id = "hangar_frame", name = "Charpente du hangar", kind = "decor", group = "hangar", cost = 60000, requires = { "dome" },
		description = "La structure d'acier d'un hangar." },
	{ id = "hangar_walls", name = "Murs et toit du hangar", kind = "decor", group = "hangar", cost = 90000, requires = { "hangar_frame", "accel_1" },
		description = "Ferme le hangar." },
	{ id = "hangar_drones", name = "Drones de maintenance", kind = "decor", group = "hangar", cost = 130000, requires = { "hangar_walls", "drill_8" },
		description = "Des drones, des caisses et un établi." },
	-- Phare (entre le dôme et le réacteur)
	{ id = "beacon_tower", name = "Pylône du phare", kind = "decor", group = "beacon", cost = 150000, requires = { "reactor" },
		description = "Un grand pylône métallique." },
	{ id = "beacon_light", name = "Lanterne du phare", kind = "decor", group = "beacon", cost = 300000, requires = { "beacon_tower", "drill_9" },
		description = "Une lumière visible de toute la carte." },
	-- Hologramme (entre le réacteur et l'antenne)
	{ id = "holo_base", name = "Plateforme holographique", kind = "decor", group = "holo", cost = 220000, requires = { "launchpad" },
		description = "Une plateforme et sa console." },
	{ id = "holo_projector", name = "Hologramme de la planète", kind = "decor", group = "holo", cost = 450000, requires = { "holo_base", "prism_2" },
		description = "La planète en hologramme géant." },
}

-- Normalisation : positions et emprises calculées pour les objets placés sur un tapis.
for index, item in list do
	item.order = index
	if item.kind == "dropper" then
		local line = L[item.line]
		item.z = line.dropperZ
		item.padX = item.x
		item.padZ = line.padZ
		item.footprint = { x = 6, z = 6 }
	elseif item.kind == "upgrader" then
		local line = L[item.line]
		item.z = line.z
		item.padX = item.x
		item.padZ = line.padZ
		item.footprint = { x = 3, z = 11 }
	elseif item.kind == "decor" then
		item.tier = item.tier or 1
		local ramparts = Items.Layout.Ramparts
		local spot = Items.Layout.Decor[item.group]
		item.padX, item.padZ = spot.padX, spot.padZ
		if item.group == "ramparts" then
			-- chaque rempart couvre un côté ; les vitres et projecteurs couvrent tous les remparts
			local segments = if item.id == "rampart_left"
				then { ramparts.left }
				elseif item.id == "rampart_right" then { ramparts.right }
				elseif item.id == "rampart_back" then { ramparts.back }
				elseif item.id == "rampart_front" then { ramparts.frontLeft, ramparts.frontRight }
				else { ramparts.left, ramparts.right, ramparts.back, ramparts.frontLeft, ramparts.frontRight }
			local main = segments[1]
			item.x, item.z = main.x, main.z
			item.footprint = { x = main.sx, z = main.sz }
			item.areas = segments
		else
			item.x, item.z = spot.x, spot.z
			item.footprint = { x = spot.sx, z = spot.sz }
		end
	end
end

Items.List = list :: { Item }
Items.ById = {} :: { [string]: Item }
for _, item in Items.List do
	assert(Items.ById[item.id] == nil, "Objet en double : " .. item.id)
	Items.ById[item.id] = item
end

function Items.get(id: string): Item?
	return Items.ById[id]
end

return Items
