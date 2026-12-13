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
	  "floor"      niveau de la tour du QG (1er étage, 2e étage, toit terrasse) : murs, sol, ascenseur
	  "labslot"    poste de travail au sous-sol : un scientifique de plus cherche en même temps
	  "research"   machine du sous-sol : multiplie la vitesse de la recherche (`researchMult`)
	  "decor"      décoration (murs, fenêtres, toit, jardin...) : aucun revenu, juste pour embellir
	               la base. Les décorations d'un même `group` (un « chantier ») se construisent
	               étape par étape sur UN SEUL bouton : l'étape suivante apparaît au même endroit.

	`requires` : liste d'objets à posséder avant que le bouton d'achat n'apparaisse.
	`level` : niveau de l'objet (-1 = sous-sol, 0 = sol, 1 et 2 = étages, 3 = toit de la tour).
]]

local Config = require(script.Parent.Config)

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
	padLevel: number, -- niveau du bouton d'achat (un étage s'achète depuis le niveau du dessous)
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
	level: number, -- -1 sous-sol, 0 sol (par défaut), 1-2 étages, 3 toit terrasse
	researchMult: number?, -- "research" : multiplicateur de la vitesse de recherche
	slot: number?, -- "labslot" : numéro du poste de travail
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
	--[[
		Tour du QG, collée au fond de la base (z > 80), côté droit. Toujours présents : le sous-sol
		(centre de recherche) et le rez-de-chaussée. Les étages 1 et 2 puis le toit terrasse s'achètent.
		On passe d'un niveau à l'autre par l'ascenseur (au fond à droite de chaque niveau).
	]]
	Tower = {
		x1 = -40, x2 = 60, z1 = 80.5, z2 = 116, -- emprise extérieure (le mur avant longe le mur du fond)
		wall = 1, -- épaisseur des murs
		levelHeight = 14,
		basementY = -20, -- sol du sous-sol (sous le sol de la planète)
		roofLevel = 3,
		door = { x = 42, width = 12, height = 10 }, -- porte du rez-de-chaussée, dans le mur du fond de la base
		elevator = { x = 54.5, z = 110, sx = 9, sz = 10 }, -- cage d'ascenseur (à tous les niveaux)
		landing = { x = 53.5, z = 102, sx = 11, sz = 6 }, -- palier devant l'ascenseur (toujours libre)
	},
	-- Centre de recherche, au sous-sol (toujours présent) : terminal de recrutement tourné vers
	-- l'ascenseur et 8 postes de travail (2 rangées). Les 3 premiers postes sont offerts.
	Lab = {
		level = -1,
		terminal = { x = 34, z = 98 },
		slots = {
			{ x = -2, z = 90 }, { x = 6, z = 90 }, { x = 14, z = 90 }, { x = 22, z = 90 },
			{ x = -2, z = 106 }, { x = 6, z = 106 }, { x = 14, z = 106 }, { x = 22, z = 106 },
		},
		-- scientifiques sans poste : ils attendent près du terminal
		waiting = { { x = 28, z = 105 }, { x = 31, z = 105 }, { x = 28, z = 109 }, { x = 31, z = 109 }, { x = 29.5, z = 113 } },
	},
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
		back = { x = -16.6, z = 78.7, sx = 105.2, sz = 1 }, -- jusqu'à la porte de la tour (x = 36)
		backRight = { x = 58.6, z = 78.7, sx = 21.2, sz = 1 }, -- de la porte (x = 48) à l'angle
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
		id = "control_room", name = "Salle de contrôle", kind = "passive", tier = 1, level = 0, x = 24, z = 105,
		padX = 24, padZ = 90, footprint = { x = 14, z = 14 }, passive = 5,
		cost = 1200, requires = { "scan_1" },
		description = "Le cœur du QG, au rez-de-chaussée.",
	},
	{
		id = "labslot_4", name = "Poste de recherche n°4", kind = "labslot", tier = 1, level = -1, x = 22, z = 90.6,
		padX = 6, padZ = 84, footprint = { x = 3.2, z = 3.6 }, slot = 4,
		cost = 400, requires = { "drill_3" },
		description = "Un scientifique de plus cherche en même temps (4 postes).",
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
		id = "infirmary", name = "Infirmerie", kind = "passive", tier = 2, level = 0, x = 6, z = 105,
		padX = 6, padZ = 90, footprint = { x = 14, z = 14 }, passive = 18,
		cost = 5000, requires = { "drill_4" },
		description = "Soigne les colons fatigués.",
	},
	{
		id = "labslot_5", name = "Poste de recherche n°5", kind = "labslot", tier = 2, level = -1, x = -2, z = 106.6,
		padX = 6, padZ = 84, footprint = { x = 3.2, z = 3.6 }, slot = 5,
		cost = 3000, requires = { "labslot_4", "habitat" },
		description = "Un scientifique de plus cherche en même temps (5 postes).",
	},
	{
		id = "line_2", name = "Seconde ligne d'extraction", kind = "line", tier = 2, line = 2,
		x = -7, z = -2, padX = 0, padZ = -18, footprint = { x = 106, z = 6 },
		cost = 7500, requires = { "drill_4" },
		description = "Un nouveau tapis et une raffinerie.",
	},
	{
		id = "server_room", name = "Salle des serveurs", kind = "passive", tier = 2, level = 0, x = -12, z = 105,
		padX = -12, padZ = 90, footprint = { x = 14, z = 14 }, passive = 40,
		cost = 13000, requires = { "line_2" },
		description = "Vend de la puissance de calcul.",
	},
	{
		id = "supercomputer", name = "Supercalculateur", kind = "research", tier = 2, level = -1, x = -30, z = 98,
		padX = -30, padZ = 84, footprint = { x = 14, z = 20 }, researchMult = 1.25,
		cost = 8000, requires = { "line_2" },
		description = "Recherche +25 % plus rapide.",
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
		id = "cafeteria", name = "Cafétéria spatiale", kind = "passive", tier = 2, level = 0, x = -30, z = 105,
		padX = -30, padZ = 90, footprint = { x = 14, z = 14 }, passive = 65,
		cost = 24000, requires = { "greenhouse" },
		description = "Des repas chauds pour toute la base.",
	},
	{
		id = "laser_2", name = "Laser de raffinage", kind = "upgrader", tier = 2, line = 2, x = 12,
		cost = 28000, mult = 2, requires = { "drill_5" },
		description = "Cristaux de la ligne 2 : valeur x2.",
	},
	{
		id = "floor_1", name = "Premier étage", kind = "floor", tier = 2, level = 1, x = 10, z = 98,
		padX = 40, padZ = 108, footprint = { x = 100, z = 35.5 }, padLevel = 0,
		cost = 35000, requires = { "laser_2", "server_room" },
		description = "Ajoute un étage à la tour du QG.",
	},
	-- Palier 3 — Station ---------------------------------------------------------
	{
		id = "drill_6", name = "Foreuse à fusion", kind = "dropper", tier = 3, line = 2, x = -40,
		cost = 45000, value = 200, interval = 2.5, requires = { "laser_2" },
		description = "Chauffe le noyau de l'astéroïde.",
	},
	{
		id = "offices", name = "Bureaux de la colonie", kind = "passive", tier = 3, level = 1, x = 24, z = 105,
		padX = 24, padZ = 90, footprint = { x = 14, z = 14 }, passive = 115,
		cost = 50000, requires = { "floor_1" },
		description = "L'administration de la colonie.",
	},
	{
		id = "simulation", name = "Salle de simulation", kind = "passive", tier = 3, level = 1, x = 6, z = 105,
		padX = 6, padZ = 90, footprint = { x = 14, z = 14 }, passive = 180,
		cost = 85000, requires = { "floor_1", "drill_6" },
		description = "Entraîne les pilotes.",
	},
	{
		id = "labslot_6", name = "Poste de recherche n°6", kind = "labslot", tier = 3, level = -1, x = 6, z = 106.6,
		padX = 6, padZ = 84, footprint = { x = 3.2, z = 3.6 }, slot = 6,
		cost = 25000, requires = { "labslot_5", "drill_5" },
		description = "Un scientifique de plus cherche en même temps (6 postes).",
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
		id = "command_center", name = "Centre de commandement", kind = "multiplier", tier = 3, level = 1, x = -12, z = 105,
		padX = -12, padZ = 90, footprint = { x = 14, z = 14 }, globalMult = 1.1,
		cost = 160000, requires = { "floor_1", "lab" },
		description = "+10 % sur TOUS les revenus de la base.",
	},
	{
		id = "antenna", name = "Antenne de communication", kind = "passive", tier = 3, x = 10, z = 64,
		padX = 10, padZ = 49, footprint = { x = 10, z = 10 },
		cost = 110000, passive = 180, requires = { "lab" },
		description = "Vend vos données à la Terre.",
	},
	{
		id = "dormitory", name = "Dortoirs", kind = "passive", tier = 3, level = 1, x = -30, z = 105,
		padX = -30, padZ = 90, footprint = { x = 14, z = 14 }, passive = 330,
		cost = 220000, requires = { "floor_1", "antenna" },
		description = "Plus de colons, plus de travail.",
	},
	{
		id = "labslot_7", name = "Poste de recherche n°7", kind = "labslot", tier = 3, level = -1, x = 14, z = 106.6,
		padX = 6, padZ = 84, footprint = { x = 3.2, z = 3.6 }, slot = 7,
		cost = 150000, requires = { "labslot_6", "antenna" },
		description = "Un scientifique de plus cherche en même temps (7 postes).",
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
		id = "floor_2", name = "Deuxième étage", kind = "floor", tier = 3, level = 2, x = 10, z = 98,
		padX = 40, padZ = 108, footprint = { x = 100, z = 35.5 }, padLevel = 1,
		cost = 300000, requires = { "floor_1", "dome" },
		description = "Ajoute un deuxième étage à la tour.",
	},
	{
		id = "quantum", name = "Ordinateur quantique", kind = "research", tier = 3, level = -1, x = -13, z = 99,
		padX = -13, padZ = 84, footprint = { x = 10, z = 16 }, researchMult = 1.5,
		cost = 400000, requires = { "supercomputer", "dome" },
		description = "Recherche +50 % plus rapide.",
	},
	{
		id = "drone_factory", name = "Usine de drones", kind = "passive", tier = 3, level = 2, x = 24, z = 105,
		padX = 24, padZ = 90, footprint = { x = 14, z = 14 }, passive = 550,
		cost = 420000, requires = { "floor_2" },
		description = "Des drones vendus dans toute la galaxie.",
	},
	{
		id = "accel_1", name = "Accélérateur de particules", kind = "upgrader", tier = 3, line = 1, x = 26,
		cost = 380000, mult = 2.5, requires = { "drill_7" },
		description = "Cristaux de la ligne 1 : valeur x2,5.",
	},
	{
		id = "orbital_refinery", name = "Raffinerie orbitale", kind = "passive", tier = 4, level = 2, x = 6, z = 105,
		padX = 6, padZ = 90, footprint = { x = 14, z = 14 }, passive = 750,
		cost = 650000, requires = { "floor_2", "accel_1" },
		description = "Raffine les cristaux les plus rares.",
	},
	-- Palier 4 — Métropole -------------------------------------------------------
	{
		id = "drill_8", name = "Extracteur stellaire", kind = "dropper", tier = 4, line = 2, x = -28,
		cost = 560000, value = 1200, interval = 2.5, requires = { "accel_1" },
		description = "Aspire la poussière d'étoile.",
	},
	{
		id = "hyperspace_room", name = "Salle hyperespace", kind = "passive", tier = 4, level = 2, x = -30, z = 105,
		padX = -30, padZ = 90, footprint = { x = 14, z = 14 }, passive = 1300,
		cost = 1600000, requires = { "floor_2", "drill_8" },
		description = "Commerce à travers les étoiles.",
	},
	{
		id = "reactor", name = "Réacteur à fusion", kind = "multiplier", tier = 4, x = -14, z = 64,
		padX = -14, padZ = 49, footprint = { x = 14, z = 14 },
		cost = 850000, globalMult = 1.5, requires = { "dome" },
		description = "+50 % sur TOUS les revenus de la base.",
	},
	{
		id = "space_bank", name = "Banque spatiale", kind = "multiplier", tier = 4, level = 2, x = -12, z = 105,
		padX = -12, padZ = 90, footprint = { x = 14, z = 14 }, globalMult = 1.1,
		cost = 1000000, requires = { "floor_2", "reactor" },
		description = "+10 % sur TOUS les revenus de la base.",
	},
	{
		id = "roof", name = "Toit terrasse", kind = "floor", tier = 3, level = 3, x = 10, z = 98,
		padX = 40, padZ = 108, footprint = { x = 100, z = 35.5 }, padLevel = 2,
		cost = 900000, requires = { "floor_2", "reactor" },
		description = "Un toit terrasse pour construire la fusée.",
	},
	{
		id = "launchpad", name = "Rampe de lancement", kind = "passive", tier = 4, level = 3, x = 10, z = 98,
		padX = 30, padZ = 90, footprint = { x = 22, z = 22 }, passive = 1500,
		cost = 1300000, requires = { "roof" },
		description = "Le port spatial, sur le toit de la tour.",
	},
	{
		id = "labslot_8", name = "Poste de recherche n°8", kind = "labslot", tier = 4, level = -1, x = 22, z = 106.6,
		padX = 6, padZ = 84, footprint = { x = 3.2, z = 3.6 }, slot = 8,
		cost = 800000, requires = { "labslot_7", "reactor" },
		description = "Un scientifique de plus cherche en même temps (8 postes).",
	},
	{
		id = "tower_4", name = "Tour de contrôle Delta", kind = "tower", tier = 4, x = 64, z = -18,
		padX = 54, padZ = -18, footprint = { x = 8, z = 8 },
		cost = 700000, damage = 18, range = 90, interval = 0.8, health = 800, requires = { "tower_3" }, tech = "targeting",
		description = "La tour la plus puissante, côté coffre.",
	},
	{
		id = "drill_9", name = "Foreuse à matière noire", kind = "dropper", tier = 4, line = 2, x = -16,
		cost = 2000000, value = 3000, interval = 2.5, requires = { "drill_8" },
		description = "La foreuse ultime.",
	},
	{
		id = "radar", name = "Radar orbital", kind = "passive", tier = 4, level = 3, x = -24, z = 98,
		padX = -24, padZ = 86, footprint = { x = 14, z = 14 }, passive = 1800,
		cost = 2400000, requires = { "roof", "drill_9" },
		description = "Surveille toute la galaxie, depuis le toit.",
	},
	{
		id = "prism_2", name = "Prisme stellaire", kind = "upgrader", tier = 4, line = 2, x = 26,
		cost = 3000000, mult = 2, requires = { "drill_9" },
		description = "Cristaux de la ligne 2 : valeur x2 de plus.",
	},
	{
		id = "rocket", name = "Fusée interstellaire", kind = "rocket", tier = 4, level = 3, x = 10, z = 98,
		padX = 36, padZ = 90, footprint = { x = 8, z = 8 },
		cost = 6000000, requires = { "launchpad", "prism_2" },
		description = "Débloque le SAUT HYPERESPACE ! (sur le toit)",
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
	item.level = item.level or 0
	item.padLevel = item.padLevel or item.level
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
				elseif item.id == "rampart_back" then { ramparts.back, ramparts.backRight }
				elseif item.id == "rampart_front" then { ramparts.frontLeft, ramparts.frontRight }
				else { ramparts.left, ramparts.right, ramparts.back, ramparts.backRight, ramparts.frontLeft, ramparts.frontRight }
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

-- Hauteur (y local) du sol d'un niveau : -1 = sous-sol, 0 = sol de la base, 1..3 = tour.
function Items.levelY(level: number): number
	local tower = Items.Layout.Tower
	if level < 0 then
		return tower.basementY
	end
	return level * tower.levelHeight
end

-- Un point (coordonnées locales de la base) est-il dans la base ou dans sa tour ?
function Items.isInsideBase(x: number, z: number): boolean
	local tower = Items.Layout.Tower
	local halfX, halfZ = Config.PlotSize.x / 2, Config.PlotSize.z / 2
	if math.abs(x) <= halfX and math.abs(z) <= halfZ then
		return true
	end
	return x >= tower.x1 and x <= tower.x2 and z >= tower.z1 and z <= tower.z2
end

function Items.get(id: string): Item?
	return Items.ById[id]
end

return Items
