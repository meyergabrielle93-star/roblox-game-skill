--[[
	Tests des modules partagés (hors Roblox), avec Lune : https://lune-org.github.io/docs

	Lancer depuis le dossier du jeu :
	    lune run tests/run.luau

	Vérifie : le formatage, l'économie, le coffre et le pillage, les armes, la carte
	(bases en arc autour de l'Arène) et la cohérence du plan des bases
	(boutons et bâtiments qui ne se chevauchent pas, prérequis valides...).
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

-- Chargeur minimal : imite `script.Parent.X` + `require` de Roblox pour src/shared.
local cache = {}
local function loadShared(name: string): any
	if cache[name] then
		return cache[name]
	end
	local source = fs.readFile("src/shared/" .. name .. ".luau")
	local parentProxy = setmetatable({}, {
		__index = function(_, key)
			return { __module = key }
		end,
	})
	local chunk = luau.load(source, {
		debugName = name,
		environment = {
			script = { Parent = parentProxy, Name = name },
			require = function(target)
				return loadShared(target.__module)
			end,
		},
	})
	local result = chunk()
	cache[name] = result
	return result
end

local Format = loadShared("Format")
local Economy = loadShared("Economy")
local Items = loadShared("Items")
local Config = loadShared("Config")
local Monetization = loadShared("Monetization")
local Weapons = loadShared("Weapons")
local Research = loadShared("Research")
local Gear = loadShared("Gear")
local Rewards = loadShared("Rewards")
local Events = loadShared("Events")

local passed, failed = 0, 0
local function check(condition: boolean, message: string)
	if condition then
		passed += 1
	else
		failed += 1
		print("  ÉCHEC : " .. message)
	end
end
local function eq(actual: any, expected: any, message: string)
	check(actual == expected, message .. " (obtenu " .. tostring(actual) .. ", attendu " .. tostring(expected) .. ")")
end

-- Format --------------------------------------------------------------------------------------------
print("Format")
eq(Format.number(0), "0", "0")
eq(Format.number(999), "999", "999")
eq(Format.number(1000), "1K", "1000")
eq(Format.number(1250), "1.25K", "1250")
eq(Format.number(100000), "100K", "100K")
eq(Format.number(1500000), "1.5M", "1.5M")
eq(Format.number(2000000000), "2B", "2B")
eq(Format.number(-1500), "-1.5K", "négatif")
eq(Format.cost(0), "Gratuit", "coût nul")
eq(Format.credits(1250), "1.25K CR", "crédits")
eq(Format.duration(75), "1:15", "durée courte")
eq(Format.duration(3725), "1:02:05", "durée longue")
eq(Format.multiplier(1.5), "x1.5", "multiplicateur 1.5")
eq(Format.multiplier(2), "x2", "multiplicateur 2")
eq(Format.multiplier(1.25), "x1.25", "multiplicateur 1.25")

-- Catalogue ---------------------------------------------------------------------------------------------
print("Catalogue")
local seen = {}
for index, item in Items.List do
	eq(item.order, index, "ordre de " .. item.id)
	for _, requirement in item.requires do
		check(Items.ById[requirement] ~= nil, item.id .. " requiert un objet inconnu : " .. requirement)
		check(seen[requirement] == true, item.id .. " requiert " .. requirement .. " qui est plus loin dans la liste")
	end
	seen[item.id] = true
	check(type(item.cost) == "number" and item.cost >= 0, "coût valide pour " .. item.id)
	if item.kind == "dropper" then
		check((item.value or 0) > 0 and (item.interval or 0) > 0, "foreuse " .. item.id .. " sans valeur/intervalle")
	elseif item.kind == "upgrader" then
		check((item.mult or 0) > 1, "scanner " .. item.id .. " sans multiplicateur")
	elseif item.kind == "passive" then
		check((item.passive or 0) > 0, "bâtiment passif " .. item.id .. " sans revenu")
	elseif item.kind == "multiplier" then
		check((item.globalMult or 0) > 1, "bâtiment " .. item.id .. " sans multiplicateur global")
	elseif item.kind == "tower" then
		check((item.damage or 0) > 0 and (item.range or 0) > 0, "tour " .. item.id .. " sans dégâts/portée")
		check((item.interval or 0) > 0 and (item.health or 0) > 0, "tour " .. item.id .. " sans cadence/vie")
	end
	if item.tech then
		check(Research.TechById[item.tech] ~= nil, item.id .. " demande une avancée inconnue : " .. item.tech)
	end
	if item.kind == "decor" then
		check(item.group ~= nil and Items.Layout.Decor[item.group] ~= nil, "décoration " .. item.id .. " sans chantier")
		check(item.value == nil and item.passive == nil and item.globalMult == nil and item.mult == nil, "décoration " .. item.id .. " qui rapporte")
		-- chaque étape demande l'étape précédente du même chantier (un seul bouton visible à la fois)
		local previous = nil
		for _, other in Items.List do
			if other == item then
				break
			end
			if other.kind == "decor" and other.group == item.group then
				previous = other
			end
		end
		if previous then
			check(table.find(item.requires, previous.id) ~= nil, item.id .. " doit demander " .. previous.id)
		end
		-- au moins un bâtiment (non décoratif) requis : les décorations s'étalent sur toute la partie
		local gated = false
		for _, requirement in item.requires do
			if Items.ById[requirement].kind ~= "decor" then
				gated = true
			end
		end
		check(gated, item.id .. " ne dépend d'aucun bâtiment")
	end
	if item.kind == "barrier" then
		check((item.damage or 0) > 0 and (item.cooldown or 0) > 0, "barrière " .. item.id .. " sans dégâts")
		check(item.zone ~= nil, "barrière " .. item.id .. " sans zone")
	end
end
local rockets = 0
for _, item in Items.List do
	if item.kind == "rocket" then
		rockets += 1
	end
end
eq(rockets, 1, "une seule fusée")

-- Plan de la base : rectangles (x1, z1, x2, z2) ----------------------------------------------------------
print("Plan des bases")
local L = Items.Layout
local halfX, halfZ = Config.PlotSize.x / 2, Config.PlotSize.z / 2

-- `level` : -1 sous-sol, 0 sol (base + rez-de-chaussée de la tour), 1-2 étages, 3 toit
type Rect = { name: string, x1: number, z1: number, x2: number, z2: number, level: number }
local function rect(name: string, cx: number, cz: number, sx: number, sz: number, level: number?): Rect
	return { name = name, x1 = cx - sx / 2, z1 = cz - sz / 2, x2 = cx + sx / 2, z2 = cz + sz / 2, level = level or 0 }
end
local function overlaps(a: Rect, b: Rect): boolean
	return a.level == b.level and a.x1 < b.x2 and b.x1 < a.x2 and a.z1 < b.z2 and b.z1 < a.z2
end
local T = L.Tower
local function insideTower(r: Rect): boolean
	return r.x1 >= T.x1 + T.wall and r.x2 <= T.x2 - T.wall and r.z1 >= T.z1 + T.wall and r.z2 <= T.z2 - T.wall
end
local function insidePlot(r: Rect): boolean
	if r.level == 0 and r.x1 >= -halfX and r.x2 <= halfX and r.z1 >= -halfZ and r.z2 <= halfZ then
		return true
	end
	return insideTower(r) -- dans la tour (tous les niveaux)
end

-- obstacles fixes et bâtiments
local lab = L.Lab
local structures: { Rect } = {
	rect("Vault", L.Vault.x, L.Vault.z, L.Vault.size, L.Vault.size),
	rect("portail:gauche", -14, L.Gate.z, 2.5, 2.5),
	rect("portail:droite", 14, L.Gate.z, 2.5, 2.5),
	rect("Labo:terminal", lab.terminal.x, lab.terminal.z, 3, 7, -1),
	rect("Labo:banc", 26.6, 109, 1.6, 8.4, -1),
	-- l'allée qui mène à la porte de la tour reste libre
	rect("allée de la tour", T.door.x, 63, T.door.width, 34),
}
for index = 1, Research.baseSlots do
	local pos = lab.slots[index]
	table.insert(structures, rect("Labo:poste" .. index, pos.x, pos.z + 0.6, 3.2, 3.6, -1))
end
for _, pos in lab.waiting do
	table.insert(structures, rect("Labo:attente", pos.x, pos.z, 1.6, 1.6, -1))
end
-- la cage d'ascenseur et son palier restent libres à tous les niveaux
for level = -1, T.roofLevel do
	table.insert(structures, rect("ascenseur", T.elevator.x, T.elevator.z, T.elevator.sx, T.elevator.sz, level))
	table.insert(structures, rect("palier", T.landing.x, T.landing.z, T.landing.sx, T.landing.sz, level))
end
local function addLine(index: number)
	local lz = L.Lines[index].z
	local belt = L.Belt
	table.insert(structures, rect("tapis" .. index, (belt.xMin + belt.xMax) / 2, lz, belt.xMax - belt.xMin, belt.width + 1))
	table.insert(structures, rect("raffinerie" .. index, L.Refinery.x, lz, L.Refinery.sizeX, L.Refinery.sizeZ))
end
addLine(1)
addLine(2)
for _, item in Items.List do
	if item.kind == "line" or item.kind == "floor" then
		continue -- (un niveau de la tour, c'est le bâtiment lui-même)
	end
	if item.areas then
		for index, area in item.areas do
			table.insert(structures, rect(item.id .. ":" .. index, area.x, area.z, area.sx, area.sz))
		end
	else
		table.insert(structures, rect(item.id, item.x, item.z, item.footprint.x, item.footprint.z, item.level))
	end
	if item.kind == "dropper" then
		local lz = L.Lines[item.line].z
		table.insert(structures, rect(item.id .. ":bras", item.x, (item.z + lz) / 2, 3, math.abs(lz - item.z) + 2))
	end
end

local allowedOverlap = {
	["rocket|launchpad"] = true,
	["launchpad|rocket"] = true,
	["barrier_vault|Vault"] = true, -- la barrière entoure le coffre
	["Vault|barrier_vault"] = true,
	["barrier_gate|portail"] = true, -- les émetteurs sont contre les piliers du portail
	["portail|barrier_gate"] = true,
	["ascenseur|ascenseur"] = true,
	["palier|palier"] = true,
}
local function isAllowed(a: Rect, b: Rect): boolean
	local an, bn = string.split(a.name, ":")[1], string.split(b.name, ":")[1]
	if an == bn or allowedOverlap[an .. "|" .. bn] then
		return true
	end
	-- les étapes d'un même chantier de décoration s'emboîtent
	local ai, bi = Items.ById[an], Items.ById[bn]
	if ai and bi and ai.kind == "decor" and bi.kind == "decor" and ai.group == bi.group then
		return true
	end
	-- les scanners enjambent leur tapis, les bras des foreuses passent au-dessus
	local function onBelt(name: string, other: string): boolean
		local item = Items.ById[name]
		return item ~= nil
			and (item.kind == "upgrader" or (item.kind == "dropper" and string.find(other, "tapis") ~= nil))
			and string.find(other, "tapis" .. tostring(item.line)) ~= nil
	end
	return onBelt(an, bn) or onBelt(bn, an)
end

for i, a in structures do
	check(insidePlot(a), a.name .. " dépasse de la base")
	for j = i + 1, #structures do
		local b = structures[j]
		if overlaps(a, b) and not isAllowed(a, b) then
			check(false, "chevauchement : " .. a.name .. " / " .. b.name)
		end
	end
end

-- boutons d'achat : dans la base, sans chevauchement, pas sous un bâtiment
-- (deux boutons peuvent partager une place si l'un demande l'autre : jamais visibles en même temps)
local function dependsOn(itemId: string, otherId: string): boolean
	local item = Items.ById[itemId]
	for _, requirement in item.requires do
		if requirement == otherId or dependsOn(requirement, otherId) then
			return true
		end
	end
	return false
end
local padRects: { Rect } = {}
for _, item in Items.List do
	local pad = rect("bouton " .. item.id, item.padX, item.padZ, 5, 5, item.padLevel)
	check(insidePlot(pad), pad.name .. " hors de la base")
	for _, s in structures do
		check(not overlaps(pad, s), pad.name .. " est sous " .. s.name)
	end
	for _, other in padRects do
		local otherId = string.sub(other.name, #"bouton " + 1)
		if overlaps(rect("", item.padX, item.padZ, 5.5, 5.5, item.padLevel), other) and not dependsOn(item.id, otherId) then
			check(false, pad.name .. " touche " .. other.name)
		end
	end
	table.insert(padRects, pad)
end
local claim = rect("cercle d'entrée", L.ClaimPad.x, L.ClaimPad.z, 10, 10)
for _, pad in padRects do
	check(not overlaps(claim, pad), "le cercle d'entrée touche " .. pad.name)
end
-- murs d'énergie (épaisseur 1, ouverture du portail entre x = -14 et 14)
local walls = {
	rect("mur avant gauche", -42, -halfZ, 56, 1),
	rect("mur avant droit", 42, -halfZ, 56, 1),
	rect("mur du fond", (-halfX + T.door.x - T.door.width / 2) / 2, halfZ, T.door.x - T.door.width / 2 + halfX, 1),
	rect("mur du fond (droite)", (T.door.x + T.door.width / 2 + halfX) / 2, halfZ, halfX - T.door.x - T.door.width / 2, 1),
	rect("mur gauche", -halfX, 0, 1, halfZ * 2),
	rect("mur droit", halfX, 0, 1, halfZ * 2),
}
for _, wall in walls do
	for _, s in structures do
		check(not overlaps(wall, s), s.name .. " traverse le " .. wall.name)
	end
	for _, pad in padRects do
		check(not overlaps(wall, pad), pad.name .. " touche le " .. wall.name)
	end
end
-- la barrière de l'entrée bouche bien l'ouverture du portail
local gate = Items.ById.barrier_gate
check(gate.zone ~= nil and gate.zone.sx >= 26 and math.abs(gate.zone.z - L.Gate.z) <= 2, "barrière de l'entrée alignée sur le portail")
-- la barrière du coffre l'entoure
local vaultBarrier = Items.ById.barrier_vault
check(
	vaultBarrier.zone ~= nil and vaultBarrier.zone.sx > L.Vault.size + 4 and vaultBarrier.zone.x == L.Vault.x and vaultBarrier.zone.z == L.Vault.z,
	"barrière du coffre centrée autour du coffre"
)

for _, spot in L.MeteorSpots do
	local r = rect("météorite", spot.x, spot.z, 8, 8)
	check(insidePlot(r), "zone de météorite hors de la base")
	for _, s in structures do
		check(not overlaps(r, s), "zone de météorite (" .. spot.x .. ", " .. spot.z .. ") sur " .. s.name)
	end
end

-- Carte : 5 bases en arc autour de l'Arène ------------------------------------------------------------------
print("Carte")
-- cercle qui englobe une base, tour du QG comprise (elle dépasse à l'arrière)
local plotRadius = math.sqrt(halfX ^ 2 + halfZ ^ 2)
for _, corner in { { T.x1, T.z2 }, { T.x2, T.z2 } } do
	plotRadius = math.max(plotRadius, math.sqrt(corner[1] ^ 2 + corner[2] ^ 2))
end
local hx, hz = Config.hubCenter()
local centers = {}
for index = 1, Config.PlotCount do
	local x, z = Config.plotCenter(index)
	table.insert(centers, { x = x, z = z })
	local distance = math.sqrt(x * x + z * z)
	check(distance - plotRadius > Config.Arena.radius + 10, "base " .. index .. " trop près de l'Arène")
	check(distance + plotRadius < Config.GroundRadius, "base " .. index .. " dépasse du sol")
	local toHub = math.sqrt((x - hx) ^ 2 + (z - hz) ^ 2)
	check(toHub > plotRadius + Config.HubRadius + 10, "base " .. index .. " trop près de la station")
end
-- emprise réelle d'une base (terrain + tour du QG) : rectangles orientés vers l'Arène
local function footprint(center): { { { number } } }
	local length = math.sqrt(center.x ^ 2 + center.z ^ 2)
	local lx, lz = -center.x / length, -center.z / length -- regard : vers l'Arène (z local négatif)
	local rx, rz = -lz, lx -- droite = regard × haut
	local function corner(x: number, z: number): { number }
		return { center.x + x * rx - z * lx, center.z + x * rz - z * lz }
	end
	local function box(x1: number, z1: number, x2: number, z2: number): { { number } }
		return { corner(x1, z1), corner(x2, z1), corner(x2, z2), corner(x1, z2) }
	end
	return { box(-halfX, -halfZ, halfX, halfZ), box(T.x1, T.z1, T.x2, T.z2) }
end
-- distance minimale entre deux rectangles convexes (0 s'ils se touchent) : test des axes séparateurs
local function gap(a: { { number } }, b: { { number } }): number
	local best = 0
	for _, poly in { a, b } do
		for k = 1, 4 do
			local p, q = poly[k], poly[k % 4 + 1]
			local nx, nz = q[2] - p[2], p[1] - q[1]
			local n = math.sqrt(nx * nx + nz * nz)
			nx, nz = nx / n, nz / n
			local function span(poly2)
				local lo, hi = math.huge, -math.huge
				for _, v in poly2 do
					local d = v[1] * nx + v[2] * nz
					lo, hi = math.min(lo, d), math.max(hi, d)
				end
				return lo, hi
			end
			local alo, ahi = span(a)
			local blo, bhi = span(b)
			best = math.max(best, blo - ahi, alo - bhi)
		end
	end
	return best
end
for i = 1, #centers do
	for j = i + 1, #centers do
		local closest = math.huge
		for _, ra in footprint(centers[i]) do
			for _, rb in footprint(centers[j]) do
				closest = math.min(closest, gap(ra, rb))
			end
		end
		check(closest > 10, string.format("bases %d et %d trop proches (%.1f studs)", i, j, closest))
	end
end
local hubDistance = math.sqrt(hx * hx + hz * hz)
check(hubDistance - Config.HubRadius > Config.Arena.radius + 10, "station trop près de l'Arène")
check(hubDistance + Config.HubRadius < Config.GroundRadius, "station hors du sol")
-- la station est dans l'ouverture de l'arc : à égale distance (angulaire) des bases 1 et 5
local function angleDiff(a: number, b: number): number
	local d = (a - b) % 360
	return math.min(d, 360 - d)
end
eq(angleDiff(Config.plotAngle(1), Config.HubAngleDegrees), angleDiff(Config.plotAngle(Config.PlotCount), Config.HubAngleDegrees), "station au milieu de l'ouverture")
-- boutique de scientifiques : dans le cercle des bases, entre la station et l'Arène, sans rien chevaucher
local sx, sz = Config.shopCenter()
local shopDistance = math.sqrt(sx * sx + sz * sz)
check(shopDistance - Config.Shop.radius > Config.Arena.radius + 10, "boutique trop près de l'Arène")
check(math.sqrt((sx - hx) ^ 2 + (sz - hz) ^ 2) > Config.Shop.radius + Config.HubRadius + 10, "boutique trop près de la station")
for index, center in centers do
	local d = math.sqrt((sx - center.x) ^ 2 + (sz - center.z) ^ 2)
	check(d > Config.Shop.radius + plotRadius + 10, "boutique trop près de la base " .. index)
	local mirror = centers[Config.PlotCount + 1 - index]
	local dm = math.sqrt((sx - mirror.x) ^ 2 + (sz - mirror.z) ^ 2)
	check(math.abs(d - dm) < 1e-6, "boutique aussi loin de la base " .. index .. " que de sa symétrique (équité)")
end
check(Config.Arena.captureRadius < Config.Arena.radius / 2, "cercle de capture au centre de l'Arène")

-- Armes ---------------------------------------------------------------------------------------------------
print("Armes")
local weaponIds = {}
local previousCost = -1
for _, weapon in Weapons.List do
	check(not weaponIds[weapon.id], "arme en double : " .. weapon.id)
	weaponIds[weapon.id] = true
	check(weapon.unlockedBy ~= nil or weapon.tech ~= nil, weapon.id .. " ne se débloque jamais")
	if weapon.unlockedBy then
		check(Items.ById[weapon.unlockedBy] ~= nil, weapon.id .. " débloquée par un objet inconnu")
	end
	if weapon.tech then
		local tech = Research.TechById[weapon.tech]
		check(tech ~= nil, weapon.id .. " débloquée par une avancée inconnue")
		if tech then
			check(tech.cost > previousCost, weapon.id .. " : les armes se débloquent dans l'ordre de progression")
			previousCost = tech.cost
		end
	end
	check(weapon.damage > 0 and weapon.cooldown > 0 and weapon.range > 0, weapon.id .. " : statistiques invalides")
	check(#weapon.color == 3, weapon.id .. " : couleur invalide")
end
eq(#Weapons.unlocked({}), 0, "aucune arme sans construction")
eq(#Weapons.unlocked({ drill_1 = true }), 1, "première arme avec la première foreuse")
eq(#Weapons.unlocked({ drill_1 = true }, { optics = true }), 2, "le pistolet arrive avec l'Optique laser")
check(not Weapons.isUnlocked(Weapons.ById.railgun, { drill_1 = true }, { ions = true }), "fusil à rail verrouillé sans Électromagnétisme")

-- Recherche -------------------------------------------------------------------------------------------------
print("Recherche")
local rarityTotal = 0
for _, rarity in Research.Rarities do
	rarityTotal += rarity.chance
end
eq(rarityTotal, 100, "les chances des raretés font 100 %")
eq(Research.RarityById.common.chance, 40, "le moins rare : 40 %")
eq(Research.RarityById.mythic.chance, 1, "le plus rare : 1 %")
eq(#Research.Packs, 5, "5 paquets")
eq(#Research.Scientists, 25, "25 scientifiques")
local seenScientist, seenName = {}, {}
for _, scientist in Research.Scientists do
	check(not seenScientist[scientist.id], "scientifique en double : " .. scientist.id)
	check(not seenName[scientist.name], "nom en double : " .. scientist.name)
	seenScientist[scientist.id], seenName[scientist.name] = true, true
	check(Research.PackById[scientist.pack] ~= nil, scientist.id .. " : paquet inconnu")
	check(Research.RarityById[scientist.rarity] ~= nil, scientist.id .. " : rareté inconnue")
	check(scientist.speed > 0, scientist.id .. " : vitesse positive")
end
local previousCost, previousExpected = 0, 0
for _, pack in Research.Packs do
	eq(#pack.scientists, 5, pack.id .. " : 5 scientifiques")
	local total, rarities = 0, {}
	for index, scientist in pack.scientists do
		total += Research.chance(scientist)
		check(not rarities[scientist.rarity], pack.id .. " : une seule carte par rareté")
		rarities[scientist.rarity] = true
		eq(scientist.rarity, Research.Rarities[index].id, pack.id .. " : cartes rangées du Commun au Mythique")
		if index > 1 then
			check(scientist.speed > pack.scientists[index - 1].speed, scientist.id .. " : plus rare = plus rapide")
		end
	end
	eq(total, 100, pack.id .. " : les chances font 100 %")
	-- tirages : la répartition suit les chances affichées
	local counts, foreign = {}, 0
	local n = 40000
	math.randomseed(42)
	for _ = 1, n do
		local scientist = Research.rollScientist(pack, math.random())
		foreign += if scientist.pack == pack.id then 0 else 1
		counts[scientist.id] = (counts[scientist.id] or 0) + 1
	end
	eq(foreign, 0, pack.id .. " ne donne que ses propres scientifiques")
	for _, scientist in pack.scientists do
		local observed = (counts[scientist.id] or 0) / n * 100
		local chance = Research.chance(scientist)
		check(math.abs(observed - chance) < math.max(0.4, chance * 0.06), string.format("%s : %s observé %.2f %% pour %d %% annoncés", pack.id, scientist.id, observed, chance))
	end
	eq(Research.rollScientist(pack, 0).rarity, "common", pack.id .. " : borne basse du tirage")
	eq(Research.rollScientist(pack, 0.995).rarity, "mythic", pack.id .. " : borne haute du tirage")
	eq(Research.rollScientist(pack, 0.39999).rarity, "common", pack.id .. " : 40 % de Communs")
	eq(Research.rollScientist(pack, 0.4).rarity, "rare", pack.id .. " : puis les Rares")
	-- paquets plus chers = prix et vitesse moyenne plus élevés
	local expected = Research.expectedSpeed(pack)
	check(pack.cost > previousCost and expected > previousExpected, pack.id .. " : plus cher et meilleur que le précédent")
	previousCost, previousExpected = pack.cost, expected
end
eq(Research.packCost(Research.Packs[1], 0), Research.Packs[1].cost, "prix d'un paquet")
eq(Research.packCost(Research.Packs[2], 2), math.floor(Research.Packs[2].cost * Config.RebirthCostScale ^ 2), "prix après 2 sauts")
eq(Research.speedText(1.5), "1,5", "vitesse à virgule")
eq(Research.speedText(16), "16", "vitesse entière")

-- le labo garde les plus rapides
local lab = {}
for i = 1, Research.maxScientists do
	check(Research.addScientist(lab, { id = i, kind = "clara" }), "place libre")
end
eq(#lab, Research.maxScientists, "labo plein")
check(not Research.addScientist(lab, { id = 100, kind = "leo" }), "un scientifique plus lent ne prend pas de place")
eq(#lab, Research.maxScientists, "toujours " .. Research.maxScientists .. " places")
check(Research.addScientist(lab, { id = 101, kind = "ada" }), "un scientifique plus rapide prend une place")
eq(lab[1].kind, "ada", "les plus rapides en premier")
eq(Research.rate(lab), Research.ScientistById.ada.speed + Research.ScientistById.clara.speed * (Research.maxScientists - 1), "vitesse du labo")
eq(Research.collectionCount({ leo = true, ada = true, inconnu = true }), 2, "collection")

-- arbre des avancées
local seenTech = {}
for _, tech in Research.Techs do
	for _, requirement in tech.requires do
		check(seenTech[requirement] == true, tech.id .. " requiert " .. requirement .. " (absent ou plus loin)")
	end
	seenTech[tech.id] = true
	check(tech.cost > 0, tech.id .. " : coût positif")
end
local state = Research.newState()
eq(Research.nextAvailable(state.done) and Research.nextAvailable(state.done).id, "automation", "première avancée proposée")
check(not Research.isAvailable("robotics", state.done), "Robotique verrouillée sans Champs de force")
state.current = "forcefields"
local forcefieldsCost = Research.TechById.forcefields.cost
check(not Research.addProgress(state, "forcefields", 400), "pas encore terminée")
eq(Research.stealAmount(state), math.floor(400 * Research.raidPercent), "part volable de la recherche en cours")
check(Research.addProgress(state, "forcefields", forcefieldsCost - 400), "terminée")
check(state.done.forcefields and state.current == nil, "avancée enregistrée")
check(Research.isAvailable("robotics", state.done), "Robotique disponible ensuite")
eq(Research.stealAmount(state), 0, "rien à voler sans recherche en cours")
check(not Research.addProgress(state, "forcefields", 100), "une avancée terminée ne progresse plus")
check(Economy.isUnlocked("barrier_gate", {}, state.done), "barrière de l'entrée débloquée par Champs de force")
check(not Economy.isUnlocked("barrier_gate", {}, {}), "barrière de l'entrée verrouillée sans recherche")
check(not Economy.isUnlocked("tower_1", {}, state.done), "tours verrouillées sans Robotique")
local bonusAll = {}
for _, tech in Research.Techs do
	bonusAll[tech.id] = true
end
check(math.abs(Research.incomeBonus(bonusAll) - 1.1 * 1.15) < 1e-9, "bonus de revenus des avancées")
local dirty = Research.sanitize({
	current = "inconnue",
	progress = 3,
	discovered = { leo = true, fantome = true },
	scientists = { { kind = "dieu" }, { id = 4, kind = "ada" }, { id = 1, rarity = "rare", name = "A" }, "x" },
})
check(dirty.current == nil and type(dirty.progress) == "table" and type(dirty.done) == "table", "sauvegarde abîmée nettoyée")
eq(#dirty.scientists, 2, "scientifiques inconnus retirés, anciens convertis")
eq(dirty.scientists[2].kind, "clara", "ancien Rare (3 PR/s) converti en scientifique à 3 PR/s")
check(dirty.discovered.ada and dirty.discovered.clara and dirty.discovered.leo and not dirty.discovered.fantome, "collection nettoyée")
check(dirty.nextId > 4, "identifiants suivants après les anciens")
check(type(Research.sanitize(nil).scientists) == "table" and type(Research.sanitize(nil).discovered) == "table", "sauvegarde absente")

-- Économie ---------------------------------------------------------------------------------------------------
print("Équipement")
do
	local previous = nil
	for index, armor in Gear.Armors do
		local tech = Research.TechById[armor.tech]
		check(tech ~= nil, armor.id .. " : avancée " .. armor.tech .. " inconnue")
		check(armor.reduction > 0 and armor.reduction < 0.5, armor.id .. " : réduction raisonnable")
		check(Gear.ArmorById[armor.id] == armor, armor.id .. " : index")
		if previous then
			check(armor.reduction > previous.reduction and armor.health > previous.health, armor.id .. " : meilleure que la précédente")
			check(tech and Research.TechById[previous.tech] and tech.cost > Research.TechById[previous.tech].cost, armor.id .. " : avancée plus chère que la précédente")
		end
		-- la meilleure armure débloquée est choisie, même si les précédentes sont absentes
		eq(Gear.armorFor({ [armor.tech] = true }), armor, armor.id .. " : seule avancée")
		local all = {}
		for i = 1, index do
			all[Gear.Armors[i].tech] = true
		end
		eq(Gear.armorFor(all), armor, armor.id .. " : meilleure armure")
		previous = armor
	end
	eq(Gear.armorFor(nil), nil, "pas d'armure sans base")
	eq(Gear.armorFor({}), nil, "pas d'armure sans recherche")
	eq(Gear.reduce(20, Gear.ArmorById.suit), 18, "réduction -10 %")
	eq(Gear.reduce(33, Gear.ArmorById.quantum), 24.8, "réduction arrondie au dixième")
	-- jet pack
	local jet = Gear.Jetpack
	check(Research.TechById[jet.tech] ~= nil, "jet pack : avancée connue")
	check(Gear.hasJetpack({ [jet.tech] = true }) and not Gear.hasJetpack({}) and not Gear.hasJetpack(nil), "jet pack débloqué par la recherche")
	-- altitude maximale : même au sommet de l'élan (v² / 2g, avec la gravité du jeu) le haut du personnage
	-- reste sous le haut des murs
	local overshoot = jet.climbSpeed ^ 2 / (2 * Config.Gravity)
	check(jet.maxHeight + overshoot + 3 < Config.WallHeight, string.format("le jet pack ne passe pas au-dessus des murs (%.1f < %d)", jet.maxHeight + overshoot + 3, Config.WallHeight))
	-- les armures et le jet pack sont annoncés dans la description de leur avancée
	for _, armor in Gear.Armors do
		check(string.find(Research.TechById[armor.tech].description, armor.name, 1, true) ~= nil, armor.id .. " : citée par son avancée")
	end
	check(string.find(Research.TechById[jet.tech].description, jet.name, 1, true) ~= nil, "jet pack cité par son avancée")
end

print("Récompenses")
do
	local DAY = Rewards.DAY
	local t0 = 20000 * DAY + 3600 -- un jour quelconque, 1 h du matin (UTC)
	-- connexion quotidienne
	local daily = Rewards.sanitizeDaily(nil)
	local can, index, streak = Rewards.dailyStatus(daily, t0)
	check(can and index == 1 and streak == 1, "première connexion : jour 1")
	local reward, claimedStreak = Rewards.claimDaily(daily, t0)
	check(reward == Rewards.Daily[1] and claimedStreak == 1, "jour 1 réclamé")
	eq(Rewards.claimDaily(daily, t0 + 3600), nil, "une seule récompense par jour")
	check(Rewards.dailyWait(daily, t0) > 0 and Rewards.dailyWait(daily, t0) <= DAY, "attente avant demain")
	eq(Rewards.dailyWait(daily, t0 + DAY), 0, "disponible le lendemain")
	for day = 2, 7 do
		local r = Rewards.claimDaily(daily, t0 + (day - 1) * DAY + 5000)
		eq(r, Rewards.Daily[day], "série : jour " .. day)
	end
	local r8, s8 = Rewards.claimDaily(daily, t0 + 7 * DAY)
	check(r8 == Rewards.Daily[1] and s8 == 8, "après le jour 7, le calendrier recommence (série 8)")
	local r10, s10 = Rewards.claimDaily(daily, t0 + 9 * DAY)
	check(r10 == Rewards.Daily[1] and s10 == 1, "un jour sauté remet la série à 1")
	-- temps de jeu
	local playtime = Rewards.sanitizePlaytime({ day = "x", seconds = -5, claimed = 99 })
	check(playtime.seconds == 0 and playtime.claimed == #Rewards.Playtime, "temps de jeu nettoyé")
	playtime = Rewards.sanitizePlaytime(nil)
	eq(Rewards.claimPlaytime(playtime, t0), nil, "pas de cadeau sans temps de jeu")
	Rewards.addPlaytime(playtime, t0, Rewards.Playtime[1].at * 60)
	eq(Rewards.claimPlaytime(playtime, t0), Rewards.Playtime[1].reward, "premier cadeau après " .. Rewards.Playtime[1].at .. " min")
	eq(Rewards.claimPlaytime(playtime, t0), nil, "un cadeau à la fois")
	local nextIndex, wait = Rewards.nextPlaytime(playtime, t0)
	check(nextIndex == 2 and wait == (Rewards.Playtime[2].at - Rewards.Playtime[1].at) * 60, "prochain cadeau et attente")
	Rewards.addPlaytime(playtime, t0, 10 * 3600)
	for i = 2, #Rewards.Playtime do
		eq(Rewards.claimPlaytime(playtime, t0), Rewards.Playtime[i].reward, "cadeau " .. i)
	end
	eq((Rewards.nextPlaytime(playtime, t0)), nil, "tous les cadeaux du jour reçus")
	Rewards.addPlaytime(playtime, t0 + DAY, 1)
	check(playtime.seconds == 1 and playtime.claimed == 0, "le compteur repart à zéro le lendemain")
	local previousAt = 0
	for i, entry in Rewards.Playtime do
		check(entry.at > previousAt, "cadeaux de temps de jeu dans l'ordre (" .. i .. ")")
		previousAt = entry.at
	end
	-- parrainage
	local referral = Rewards.sanitizeReferral({ invited = { ["5"] = true, bad = 3 }, count = "x", welcomed = 1, title = "inconnu" })
	check(referral.count == 1 and referral.invited["5"] and not referral.welcomed and referral.title == nil, "parrainage nettoyé")
	referral = Rewards.sanitizeReferral(nil)
	local got = Rewards.addReferral(referral, 101)
	check(#got == 1 and got[1] == Rewards.Referral.perFriend and referral.count == 1, "un ami : une récompense")
	eq(#Rewards.addReferral(referral, 101), 0, "le même ami ne compte qu'une fois")
	local milestones = 0
	for id = 102, 111 do
		local list = Rewards.addReferral(referral, id)
		milestones += #list - 1
	end
	eq(referral.count, 11, "11 amis comptés")
	eq(milestones, #Rewards.Referral.milestones, "chaque palier atteint une seule fois")
	eq(Rewards.nextMilestone(0).friends, 3, "premier palier à 3 amis")
	eq(Rewards.nextMilestone(10), nil, "plus de palier après 10 amis")
	-- amis présents
	eq(Rewards.friendMultiplier(0), 1, "sans ami : pas de bonus")
	check(math.abs(Rewards.friendMultiplier(2) - 1.2) < 1e-9, "2 amis : +20 %")
	check(math.abs(Rewards.friendMultiplier(9) - (1 + Rewards.FriendBonus.perFriend * Rewards.FriendBonus.max)) < 1e-9, "bonus d'amis plafonné")
	-- montants et contenu
	eq(Rewards.creditAmount({ minutes = 5, minimum = 500 }, 0), 500, "minimum de crédits")
	eq(Rewards.creditAmount({ minutes = 5, minimum = 500 }, 10), 3000, "5 min de revenus")
	local function allRewards()
		local list = {}
		for _, reward in Rewards.Daily do
			table.insert(list, reward)
		end
		for _, entry in Rewards.Playtime do
			table.insert(list, entry.reward)
		end
		table.insert(list, Rewards.Referral.perFriend)
		table.insert(list, Rewards.Referral.welcome)
		for _, milestone in Rewards.Referral.milestones do
			table.insert(list, milestone.reward)
		end
		return list
	end
	for i, reward in allRewards() do
		check(reward.pack == nil or Research.PackById[reward.pack] ~= nil, "récompense " .. i .. " : paquet connu")
		check(reward.title == nil or Rewards.Titles[reward.title] ~= nil, "récompense " .. i .. " : titre connu")
		check(Rewards.describe(reward, function(id) return id end) ~= "", "récompense " .. i .. " : description")
	end
	eq(#Rewards.Daily, 7, "calendrier de 7 jours")
end

print("Événements")
do
	eq(Events.nextStart(0), Events.interval, "premier créneau")
	eq(Events.nextStart(Events.interval - 1), Events.interval, "créneau calé sur l'horloge")
	eq(Events.nextStart(Events.interval), 2 * Events.interval, "jamais le créneau en cours")
	check(Events.warning + Events.duration + Events.resultsTime < Events.interval, "un événement tient dans son créneau")
	local seen, seenSeason = {}, {}
	local last, lastSeason = nil, nil
	for i = 0, 99 do
		local event = Events.pick(last, i / 100)
		check(event.id ~= last, "jamais deux fois le même événement d'affilée")
		seen[event.id] = true
		last = event.id
		local seasonal = Events.pick(lastSeason, i / 100, "noel2026")
		seenSeason[seasonal.id] = true
		lastSeason = seasonal.id
	end
	for _, event in Events.List do
		if event.season then
			check(not seen[event.id], event.id .. " : jamais hors de sa saison")
			check(seenSeason[event.id], event.id .. " : tiré pendant sa saison")
		else
			check(seen[event.id] and seenSeason[event.id], event.id .. " : peut être tiré")
		end
		check(Events.ById[event.id] == event and event.title ~= "" and event.description ~= "", event.id .. " : complet")
	end
	check(Events.Delivery.spawnRadius + Events.Delivery.pickupRadius < Config.Arena.radius - Events.Delivery.chimneyDistance, "les cadeaux tombent avant les cheminées")
	local a, b, c = {}, {}, {}
	local winners = Events.winners({ [a] = 5, [b] = 9, [c] = 9 })
	check(#winners == 2 and table.find(winners, b) and table.find(winners, c), "égalité : deux gagnants")
	eq(#Events.winners({ [a] = 0, [b] = 0 }), 0, "personne n'a marqué : aucun gagnant")
	eq(#Events.winners({}), 0, "aucune équipe : aucun gagnant")
	local ranking = Events.ranking({ [1] = 3, [2] = 7, [3] = 3 }, function(id) return id end)
	check(ranking[1].team == 2 and ranking[2].team == 1 and ranking[3].team == 3, "classement (égalité : ordre des bases)")
	local decoded = Events.decodeScores(Events.encodeScores({ [1] = 12, [4] = 0, [5] = 3 }))
	check(decoded[1] == 12 and decoded[4] == 0 and decoded[5] == 3, "scores encodés puis décodés")
	eq(next(Events.decodeScores(nil)), nil, "scores vides")
	for index = 1, Config.PlotCount do
		for slot = 1, 2 do
			local x, z = Events.spawnPoint(Config.plotAngle(index), slot, Config.Arena.radius)
			local distance = math.sqrt(x * x + z * z)
			check(distance < Config.Arena.radius - 4 and distance > Config.Arena.captureRadius + 10, "apparition dans l'Arène, loin du drapeau (base " .. index .. ")")
		end
	end
	check(Events.Crystals.spawnRadius < Config.Arena.radius - 4 and Events.Zone.spawnRadius + Events.Zone.radius < Config.Arena.radius, "cristaux et zone dans l'Arène")
	check(Events.championBonus > 1 and Events.championBonus <= 1.5, "bonus des champions raisonnable")

	-- équité : le même équipement pour tous
	for _, event in Events.List do
		check(type(event.weapons) == "table", event.id .. " : équipement d'Arène défini")
		for _, id in event.weapons do
			check(Weapons.ById[id] ~= nil and Weapons.ById[id].kind ~= nil, event.id .. " : arme d'Arène connue (" .. id .. ")")
		end
		check(event.soloTarget == nil or event.soloTarget > 0, event.id .. " : objectif solo positif")
	end
	local melee, meteorsEvent, rings = Events.ById.melee, Events.ById.meteors, Events.ById.rings
	check(meteorsEvent ~= nil and rings ~= nil, "Pluie de météores et Course au jet pack")
	eq(#meteorsEvent.weapons + #rings.weapons, 0, "pas de combat dans les deux nouveaux modes")
	check(rings.jetpack == true and meteorsEvent.survival == true, "jet pack pour la course, survie pour les météores")
	eq(Events.pointsMultiplier(melee, 1, false, 100), 1, "pas de duo : points normaux")
	eq(Events.pointsMultiplier(melee, 1, true, 100), Events.soloMultiplier, "seul face à un duo : ×1,5")
	eq(Events.pointsMultiplier(melee, 2, true, 100), 1, "un duo marque normalement")
	eq(Events.pointsMultiplier(melee, 2, true, 10), Events.rushMultiplier, "fin de partie : ×2")
	eq(Events.pointsMultiplier(melee, 1, true, 10), Events.soloMultiplier * Events.rushMultiplier, "seul et fin de partie : ×3")
	eq(Events.pointsMultiplier(meteorsEvent, 1, true, 10), 1, "survie : pas de multiplicateur")
	check(Events.isRush(melee, Events.rushTime) and not Events.isRush(melee, Events.rushTime + 1) and not Events.isRush(melee, 0), "points doublés pendant les 30 dernières secondes")
	check(not Events.isRush(meteorsEvent, 5), "pas de points doublés en survie")
	eq(Events.livesFor(1, true), Events.soloLives, "survie : un joueur seul face à un duo a une vie en plus")
	eq(Events.livesFor(1, false) + Events.livesFor(2, true), 2, "sinon une vie")
	check(Events.meteorInterval(0) > Events.meteorInterval(0.5) and Events.meteorInterval(0.5) > Events.meteorInterval(1), "les météores tombent de plus en plus vite")
	check(math.abs(Events.meteorInterval(2) - Events.Meteors.endEvery) < 1e-9, "cadence plafonnée")
	check(Events.Meteors.warnTime >= 1.2, "le temps de s'écarter d'une zone rouge")
	check(Events.Meteors.spawnRadius + Events.Meteors.radius <= Config.Arena.radius + 2, "météores dans l'Arène")
	check(Events.Rings.ceiling > Gear.Jetpack.maxHeight and Events.Rings.maxHeight + Events.Rings.radius <= Events.Rings.ceiling + 4, "anneaux accessibles avec le plafond relevé")
	check(Events.Rings.minHeight - Events.Rings.radius > 3.6 + Config.JumpHeight, "anneaux hors de portée d'un simple saut")
	check(Events.Rings.ceiling < 44, "plafond sous le haut du dôme")
	check(Events.Rings.spawnRadius + Events.Rings.radius < Config.Arena.radius, "anneaux dans l'Arène")
	local mvpName, mvpScore = Events.mvp({ Zoe = 4, Alice = 7, Bob = 7 })
	check(mvpName == "Alice" and mvpScore == 7, "meilleur joueur (égalité : ordre alphabétique)")
	eq((Events.mvp({ Zoe = 0 })), nil, "pas de meilleur joueur sans point")
	for i = 0, 49 do
		local event = Events.pick(nil, i / 50, nil, true)
		check(event.soloTarget ~= nil and event.season == nil, "défi solo : seulement des mini-jeux jouables seul (" .. event.id .. ")")
	end
	check(Events.pick("crystals", 0.99, "noel2026", true).id ~= "crystals", "défi solo : jamais deux fois le même")
	check(Events.SoloReward.minimum < Events.winnerMinimum and Events.SoloReward.minutes < Events.winnerMinutes, "défi solo : récompense plus petite qu'une victoire")
	check(Events.lateJoinMinimum < Events.duration and Events.idleLimit >= 60, "absences et retours raisonnables")
end

print("Économie")
local owned = {}
local first = Economy.nextSuggestion(owned)
eq(first and first.id, "drill_1", "premier achat conseillé")
eq(first and first.cost, 0, "premier achat gratuit")
check(Economy.canBuy("drill_1", owned, 0, 0), "la première foreuse s'achète sans crédits")
check(not Economy.canBuy("drill_2", owned, 1e9, 0), "drill_2 verrouillée au départ")
check(not Economy.canRebirth(owned), "pas de saut au départ")
eq(Economy.lineMultiplier(owned, 1), 1, "pas de scanner = x1")
eq(Economy.itemCost(Items.ById.drill_2, 0), 50, "prix de base")
eq(Economy.itemCost(Items.ById.drill_2, 2), math.floor(50 * Config.RebirthCostScale ^ 2), "prix après 2 sauts")

-- simulation : on achète toujours le moins cher -> tout doit être achetable, dans un temps raisonnable
local ctx = {
	owned = owned,
	rebirths = 0,
	memberCount = 1,
	hasDoubleCredits = false,
	hasVip = false,
	boostActive = false,
}
local credits, elapsed, steps = 0, 0, 0
local timeline = {} -- revenus au fil de la partie (pour le rythme de la recherche)
while true do
	local nextItem = Economy.nextSuggestion(owned, bonusAll) -- recherche menée en parallèle
	if not nextItem then
		break
	end
	steps += 1
	local income = Economy.incomePerSecond(ctx)
	if credits < nextItem.cost then
		check(income > 0, "revenu nul avant " .. nextItem.id)
		if income <= 0 then
			break
		end
		elapsed += (nextItem.cost - credits) / income
		credits = nextItem.cost
	end
	credits -= nextItem.cost
	owned[nextItem.id] = true
	table.insert(timeline, {
		time = elapsed,
		income = Economy.incomePerSecond(ctx),
		slots = Economy.labSlots(owned),
		researchMult = Economy.researchMultiplier(owned),
	})
	if steps > 100 then
		check(false, "boucle infinie dans la simulation")
		break
	end
end
local allOwned = true
for _, item in Items.List do
	allOwned = allOwned and owned[item.id] == true
end
check(allOwned, "tous les objets sont achetables")
eq(Economy.ownedCount(owned), Economy.buildingTotal(), "les décorations ne comptent pas dans les constructions")
eq(Economy.decorCount(owned) + Economy.buildingTotal(), #Items.List, "nombre de décorations")
check(Economy.canRebirth(owned), "saut possible quand tout est construit")
-- les décorations restent bon marché à côté des bâtiments qui rapportent
local decorTotal, buildingCost = 0, 0
for _, item in Items.List do
	if item.kind == "decor" then
		decorTotal += item.cost
	else
		buildingCost += item.cost
	end
end
print(string.format("  Décorations : %d objets, %.1f %% du prix des bâtiments", Economy.decorCount(owned), decorTotal / buildingCost * 100))
check(decorTotal <= buildingCost * 0.15, "les décorations coûtent au plus 15 % du prix des bâtiments")
local minutes = elapsed / 60
print(string.format("  Durée estimée d'une première base complète (solo, sans bonus) : %.0f min", minutes))
check(minutes > 30 and minutes < 120, "durée de partie entre 30 et 120 minutes")

-- rythme de la recherche : le labo est rempli avec le meilleur paquet qui coûte au plus 3 min de revenus
local totalPoints = 0
for _, tech in Research.Techs do
	totalPoints += tech.cost
end
local points, t, k, researchDone = 0, 0, 1, nil
local packTimes = {}
while t < elapsed * 6 do
	while k < #timeline and timeline[k + 1].time <= t do
		k += 1
	end
	local income = timeline[k].income
	local best = Research.Packs[1]
	for _, pack in Research.Packs do
		if pack.cost <= income * 180 then
			best = pack
			packTimes[pack.id] = packTimes[pack.id] or t
		end
	end
	points += timeline[k].slots * Research.expectedSpeed(best) * timeline[k].researchMult * 10
	t += 10
	if points >= totalPoints then
		researchDone = t
		break
	end
end
check(researchDone ~= nil, "toutes les avancées sont faisables")
local researchMinutes = (researchDone or 0) / 60
print(string.format("  Toutes les avancées (labo rempli au fil de la partie) : %.0f min", researchMinutes))
for _, pack in Research.Packs do
	print(string.format("    %s intéressant à partir de %.0f min", pack.name, (packTimes[pack.id] or -60) / 60))
	check(packTimes[pack.id] ~= nil and packTimes[pack.id] < elapsed, pack.id .. " devient utile avant la fin de la base")
end
-- la recherche est conservée après un saut : elle dure environ deux à trois premières parties
check(researchMinutes > minutes * 1.8 and researchMinutes < minutes * 3.5, "la recherche s'étale sur plusieurs parties")

local solo = Economy.teamMultiplier(ctx)
ctx.memberCount = 2
eq(Economy.teamMultiplier(ctx), solo * Config.DuoBonus, "bonus duo")
ctx.hasDoubleCredits = true
eq(Economy.teamMultiplier(ctx), solo * Config.DuoBonus * 2, "pass crédits x2")
ctx.rebirths = 2
check(Economy.teamMultiplier(ctx) > solo * Config.DuoBonus * 2, "les sauts augmentent les revenus")

ctx.hasFlag = true
local withFlag = Economy.teamMultiplier(ctx)
ctx.hasFlag = false
check(math.abs(withFlag - Economy.teamMultiplier(ctx) * Config.Arena.bonus) < 1e-9, "bonus du drapeau")
ctx.isChampion = true
local withChampion = Economy.teamMultiplier(ctx)
ctx.isChampion = nil
check(math.abs(withChampion - Economy.teamMultiplier(ctx) * Events.championBonus) < 1e-9, "bonus des champions de l'Arène")
ctx.friends = 2
local withFriends = Economy.teamMultiplier(ctx)
ctx.friends = nil
check(math.abs(withFriends - Economy.teamMultiplier(ctx) * Rewards.friendMultiplier(2)) < 1e-9, "bonus entre amis")

-- Coffre et pillage
eq(Economy.vaultCapacity(0), Config.Vault.minCapacity, "capacité minimale du coffre")
eq(Economy.vaultCapacity(100), 100 * Config.Vault.capacitySeconds, "capacité = minutes de revenus")
eq(Economy.raidAmount(10000, {}), 0, "base débutante protégée du pillage")
local fiveOwned = { drill_1 = true, drill_2 = true, solar = true, drill_3 = true, scan_1 = true }
eq(Economy.raidAmount(10000, fiveOwned), math.floor(10000 * Config.Vault.raidPercent), "part pillée")
eq(Economy.raidAmount(Config.Vault.raidMinimum - 1, fiveOwned), 0, "coffre presque vide : rien à piller")

eq(Economy.meteorValue(0), Config.Meteor.minValue, "valeur minimale des météorites")
eq(Economy.meteorValue(100), 100 * Config.Meteor.incomeSeconds, "valeur des météorites")

-- Monétisation -------------------------------------------------------------------------------------------------
print("Monétisation")
local pack = Monetization.productByKey("CreditsSmall") :: any
eq(Monetization.creditPackAmount(pack, 0), pack.minimum, "pack de crédits minimum")
check(Monetization.creditPackAmount(pack, 1000) >= 1000 * 600, "pack de crédits proportionnel aux revenus")
check(Monetization.productById(0) == nil, "l'identifiant 0 n'est jamais un produit")
local seenKeys = {}
for _, list in { Monetization.Passes, Monetization.Products } do
	for _, entry in list :: { any } do
		check(not seenKeys[entry.key], "clé en double : " .. entry.key)
		seenKeys[entry.key] = true
		check(entry.suggestedPrice > 0 and entry.suggestedPrice <= 399, entry.key .. " : prix conseillé raisonnable")
	end
end
-- pack de départ
local starter = Monetization.productByKey("StarterPack") :: any
check(starter and starter.kind == "starter" and starter.onePerPlayer, "pack de départ : une fois par joueur")
local starterPack = Research.PackById[Monetization.Starter.pack]
check(starterPack ~= nil, "paquet du pack de départ")
local starterOdds = Research.oddsAtLeast(starterPack, Monetization.Starter.minRarity)
local starterTotal = 0
for _, entry in starterOdds do
	starterTotal += entry.chance
	check(Research.RarityRank[entry.scientist.rarity] >= Research.RarityRank.rare, "pack de départ : Rare ou mieux")
end
check(math.abs(starterTotal - 100) < 1e-9, "pack de départ : les chances font 100 %")
eq(#starterOdds, 4, "pack de départ : 4 scientifiques possibles")
local starterCounts, n = {}, 20000
math.randomseed(7)
for _ = 1, n do
	local scientist = Research.rollAtLeast(starterPack, Monetization.Starter.minRarity, math.random())
	starterCounts[scientist.id] = (starterCounts[scientist.id] or 0) + 1
end
eq(starterCounts.hugo, nil, "jamais de Commun dans le pack de départ")
for _, entry in starterOdds do
	local observed = (starterCounts[entry.scientist.id] or 0) / n * 100
	check(math.abs(observed - entry.chance) < math.max(0.5, entry.chance * 0.06), string.format("pack de départ : %s observé %.1f %% pour %.1f %%", entry.scientist.id, observed, entry.chance))
end
-- largage
local airdrop = Monetization.productByKey("Airdrop") :: any
check(airdrop and airdrop.kind == "airdrop", "largage")
eq(Monetization.creditPackAmount(airdrop, 0), airdrop.minimum, "largage minimum")
check(Monetization.AirdropGiverMultiplier > 1, "l'acheteur du largage reçoit plus")
-- thèmes
local Themes = loadShared("Themes")
eq(Themes.ById[Themes.Default].passKey, nil, "thème Standard gratuit")
for _, theme in Themes.List do
	if theme.passKey then
		check(Monetization.passByKey(theme.passKey) ~= nil, theme.id .. " : game pass correspondant")
		check(theme.accent ~= nil, theme.id .. " : couleur des néons")
		check(not Themes.canUse(theme.id, function()
			return false
		end), theme.id .. " : réservé aux possesseurs du pass")
		check(Themes.canUse(theme.id, function(key)
			return key == theme.passKey
		end), theme.id .. " : utilisable avec le pass")
	end
end
check(Themes.canUse("default", function()
	return false
end), "thème Standard pour tous")
check(not Themes.canUse("inconnu", function()
	return true
end), "thème inconnu refusé")


-- Passe de saison --------------------------------------------------------------------------------------------
print("Passe de saison")
do
	local Season = loadShared("Season")
	local current = Season.Current
	eq(#Season.Free, current.tiers, "une récompense gratuite par palier")
	eq(#Season.Premium, current.tiers, "une récompense premium par palier")
	local function name(id)
		return id
	end
	for _, track in { "free", "premium" } do
		for tier = 1, current.tiers do
			local reward = Season.rewardAt(track, tier) :: any
			check(reward ~= nil and Season.describe(reward, name, name) ~= "", track .. " " .. tier .. " : récompense décrite")
			if reward.pack then
				check(Research.PackById[reward.pack] ~= nil and table.find(Research.Packs, Research.PackById[reward.pack]) ~= nil, track .. " " .. tier .. " : paquet de la Boutique")
			end
			if reward.cosmetic then
				check(Season.Cosmetics[reward.cosmetic] ~= nil, track .. " " .. tier .. " : objet de saison connu")
			end
			if reward.scientist then
				check(Research.ScientistById[reward.scientist] ~= nil, track .. " " .. tier .. " : scientifique connu")
			end
		end
	end
	-- piste gratuite : de toutes petites surprises, puis le skin « Atelier du Père Noël » au dernier palier
	local lastFree = Season.Free[current.tiers]
	eq(lastFree.cosmetic, "workshopTheme", "dernier palier gratuit : skin Atelier du Père Noël")
	local workshop = Themes.ById.workshop
	check(workshop ~= nil and workshop.cosmetic == "workshopTheme" and workshop.decor == "workshop" and workshop.passKey == nil, "thème atelier : objet de saison avec décor, jamais en vente")
	for tier = 1, current.tiers - 1 do
		local reward = Season.Free[tier] :: any
		check(reward.scientist == nil and (reward.pack == nil or reward.pack == "lab"), "gratuit " .. tier .. " : petite surprise (pas de gros paquet ni de scientifique)")
		check((reward.minutes or 0) <= 10 and (reward.boost or 0) <= 10 * 60, "gratuit " .. tier .. " : petite surprise (crédits et Surcharge modestes)")
		check(reward.cosmetic == nil or Season.Cosmetics[reward.cosmetic].kind == "title", "gratuit " .. tier .. " : le seul gros objet gratuit est au dernier palier")
	end
	-- chaque objet de saison est gagnable, et le thème existe
	local reachable = {}
	for _, list in { Season.Free, Season.Premium } do
		for _, reward in list do
			if reward.cosmetic then
				reachable[reward.cosmetic] = true
			end
		end
	end
	for id, cosmetic in Season.Cosmetics do
		check(reachable[id], id .. " : gagnable dans le passe")
		check(cosmetic.kind == "theme" or table.find(Season.Slots, cosmetic.kind) ~= nil, id .. " : emplacement connu")
		if cosmetic.kind == "theme" then
			local theme = Themes.ById[cosmetic.theme]
			check(theme ~= nil and theme.cosmetic == id, id .. " : thème de base correspondant")
		end
		if cosmetic.kind == "title" then
			check(cosmetic.text ~= nil and cosmetic.color ~= nil, id .. " : texte et couleur du titre")
		end
	end
	-- scientifiques exclusifs : hors Boutique, pas plus rapides qu'un Légendaire du Prix Nobel
	local nobelLegendary = 0
	for _, kind in Research.PackById.nobel.scientists do
		if kind.rarity == "legendary" then
			nobelLegendary = kind.speed
		end
	end
	eq(#Research.Scientists, 25, "toujours 25 scientifiques dans les paquets de la Boutique")
	for _, kind in Research.SeasonScientists do
		check(Research.ScientistById[kind.id] == kind, kind.id .. " : enregistré")
		check(not table.find(Research.Packs, Research.PackById[kind.pack]), kind.id .. " : jamais dans un paquet de la Boutique")
		check(kind.speed <= nobelLegendary, kind.id .. " : pas plus rapide qu'un Légendaire du Prix Nobel")
		for _, pack in Research.Packs do
			check(not table.find(pack.scientists, kind), kind.id .. " : absent du " .. pack.name)
		end
	end
	-- paliers
	eq(select(1, Season.tierOf(0)), 0, "palier 0 au départ")
	eq(select(1, Season.tierOf(current.starsPerTier - 1)), 0, "palier pas encore atteint")
	eq(select(1, Season.tierOf(current.starsPerTier)), 1, "palier 1")
	eq(select(1, Season.tierOf(Season.maxStars() + 999)), current.tiers, "palier maximum")
	local data = Season.newData()
	local reached = Season.addStars(data, current.starsPerTier * 2 + 10)
	eq(#reached, 2, "deux paliers atteints d'un coup")
	eq(data.stars, current.starsPerTier * 2 + 10, "étoiles ajoutées")
	Season.addStars(data, Season.maxStars() * 3)
	eq(data.stars, Season.maxStars(), "étoiles plafonnées au dernier palier")
	data.stars = current.starsPerTier * 3
	eq(#Season.claimable(data), 3, "sans premium : seulement les récompenses gratuites")
	data.premium = true
	eq(#Season.claimable(data), 6, "avec premium : gratuites + premium")
	Season.markClaimed(data, "free", 1)
	Season.markClaimed(data, "premium", 2)
	eq(#Season.claimable(data), 4, "récompenses déjà récupérées exclues")
	check(Season.isClaimed(data, "free", 1) and not Season.isClaimed(data, "premium", 1), "suivi des récompenses récupérées")
	-- défis
	local picked = Season.pickQuests(Season.DailyQuests, 3, 20800, 42)
	eq(#picked, 3, "3 défis tirés")
	check(picked[1] ~= picked[2] and picked[2] ~= picked[3] and picked[1] ~= picked[3], "défis tous différents")
	local again = Season.pickQuests(Season.DailyQuests, 3, 20800, 42)
	check(again[1] == picked[1] and again[3] == picked[3], "même joueur, même jour : mêmes défis")
	local variety = {}
	for day = 20788, 20830 do
		for _, id in Season.pickQuests(Season.DailyQuests, 3, day, 42) do
			variety[id] = true
		end
	end
	for _, quest in Season.DailyQuests do
		check(variety[quest.id], quest.id .. " : tiré au moins une fois pendant la saison")
	end
	local differs = false
	for user = 1, 10 do
		local other = Season.pickQuests(Season.DailyQuests, 3, 20800, user)
		differs = differs or other[1] ~= picked[1] or other[2] ~= picked[2]
	end
	check(differs, "les défis changent d'un joueur à l'autre")
	local questData = Season.newData()
	local monday = 20801 * 86400 -- lundi 14 décembre 2026
	Season.refreshQuests(questData, monday + 100, 42)
	eq(questData.daily.period, 20801, "défis du jour")
	local week = questData.weekly.period
	check(Season.weekIndex(monday - 1) ~= week, "nouvelle semaine le lundi")
	eq(Season.weekIndex(monday + 6 * 86400 + 86399), week, "même semaine jusqu'au dimanche soir")
	local dailyQuest = Season.QuestById[questData.daily.ids[1]]
	local completed = Season.progress(questData, dailyQuest.stat, dailyQuest.target + 50)
	check(#completed >= 1 and table.find(completed, dailyQuest) ~= nil, "défi terminé")
	eq(questData.daily.progress[dailyQuest.id], dailyQuest.target, "progression plafonnée à l'objectif")
	local twice = Season.progress(questData, dailyQuest.stat, 5)
	check(not table.find(twice, dailyQuest), "un défi terminé ne se termine qu'une fois")
	Season.refreshQuests(questData, monday + 86400 + 5, 42)
	eq(questData.daily.period, 20802, "nouveaux défis le lendemain")
	eq(next(questData.daily.done), nil, "défis du jour remis à zéro")
	eq(Season.questText(Season.DailyQuests[1]), string.format("Achète %d constructions", Season.DailyQuests[1].target), "texte du défi")
	-- dates
	check(Season.isActive(current.startsAt) and not Season.isActive(current.startsAt - 1), "début de la saison")
	check(not Season.isActive(current.endsAt) and Season.isActive(current.endsAt - 1), "fin de la saison")
	check(Season.canClaim(current.endsAt + 3600) and not Season.canClaim(current.endsAt + current.claimGrace), "récompenses récupérables une semaine après")
	eq(Season.calendarDay((Season.Calendar.startDay - 1) * 86400 + 5), nil, "23 décembre : pas de calendrier")
	eq(Season.calendarDay(Season.Calendar.startDay * 86400), 1, "24 décembre : jour 1")
	eq(Season.calendarDay((Season.Calendar.startDay + 11) * 86400 + 86399), 12, "4 janvier : jour 12")
	eq(Season.calendarDay((Season.Calendar.startDay + 12) * 86400), nil, "5 janvier : calendrier terminé")
	check(Season.Calendar.startDay * 86400 >= current.startsAt and (Season.Calendar.startDay + #Season.Calendar.rewards) * 86400 <= current.endsAt, "calendrier pendant la saison")
	eq(Season.dayIndex(current.startsAt), 20788, "la saison commence le 1er décembre 2026")
	-- équilibre : finissable en jouant normalement, mais pas en un jour
	local days = (current.endsAt - current.startsAt) / 86400
	local averageDaily = 0
	for _, quest in Season.DailyQuests do
		averageDaily += quest.stars / #Season.DailyQuests
	end
	local averageWeekly = 0
	for _, quest in Season.WeeklyQuests do
		averageWeekly += quest.stars / #Season.WeeklyQuests
	end
	-- joueur régulier : 30 min par jour, 2 défis du jour sur 3, 2 défis de la semaine sur 3
	local regular = 30 * current.starsPerMinute + 2 * averageDaily + 2 * averageWeekly / 7
	local finishDays = Season.maxStars() / regular
	check(finishDays <= days - 5, string.format("passe terminé en %.0f jours par un joueur régulier (saison de %d jours)", finishDays, days))
	check(finishDays >= 14, string.format("passe pas trop rapide : %.0f jours", finishDays))
	-- joueur acharné : 3 h par jour et tous les défis, pendant une semaine
	local maxWeek = 7 * (180 * current.starsPerMinute + 3 * 80) + 3 * 450
	check(maxWeek < Season.maxStars(), "impossible de finir le passe en une semaine sans acheter de paliers")
	print(string.format("  Passe de saison : %d paliers, fini en ~%.0f jours (30 min/jour), saison de %d jours", current.tiers, finishDays, days))
	-- sauvegarde
	local fresh = Season.sanitize(nil)
	eq(fresh.id, current.id, "nouvelle saison")
	local old = Season.sanitize({ id = "ancienne", stars = 5000, premium = true })
	check(old.stars == 0 and not old.premium, "une autre saison repart de zéro")
	local messy = Season.sanitize({
		id = current.id,
		stars = 1e12,
		premium = "oui",
		claimedFree = { ["1"] = true, ["99"] = true, ["abc"] = true, ["2"] = false },
		daily = { period = 3, ids = { "d_build", "inconnu", "d_build", "w_raid" }, progress = { d_build = 999, d_meteor = "x" } },
		calendar = { ["1"] = true, ["13"] = true },
		playSeconds = -5,
	})
	eq(messy.stars, Season.maxStars(), "étoiles plafonnées au chargement")
	eq(messy.premium, false, "premium invalide refusé")
	check(messy.claimedFree["1"] and not messy.claimedFree["99"] and not messy.claimedFree["abc"] and not messy.claimedFree["2"], "paliers récupérés nettoyés")
	eq(#messy.daily.ids, 1, "défis inconnus ou en double retirés")
	eq(messy.daily.progress.d_build, Season.QuestById.d_build.target, "progression plafonnée au chargement")
	check(messy.calendar["1"] and not messy.calendar["13"], "jours du calendrier nettoyés")
	eq(messy.playSeconds, 0, "temps de jeu négatif corrigé")
	local wardrobe = Season.sanitizeWardrobe({
		owned = { snowTrail = true, inconnu = true, titleElf = true },
		equipped = { trail = "snowTrail", title = "titleExplorer", armorSkin = "snowTrail" },
	})
	check(wardrobe.owned.snowTrail and not wardrobe.owned.inconnu, "objets inconnus retirés")
	eq(wardrobe.equipped.trail, "snowTrail", "objet porté conservé")
	eq(wardrobe.equipped.title, nil, "on ne porte pas un objet qu'on n'a pas")
	eq(wardrobe.equipped.armorSkin, nil, "un objet ne va que dans son emplacement")
	check(Season.needsBase({ minutes = 5 }) and not Season.needsBase({ cosmetic = "snowTrail" }) and not Season.needsBase({ stars = 10 }), "récompenses qui demandent une base")
	-- produits Robux
	for _, key in { "SeasonPass", "SeasonGift", "SeasonTiers" } do
		local product = Monetization.productByKey(key)
		check(product ~= nil and product.suggestedPrice > 0, key .. " : produit du passe de saison")
	end
	eq((Monetization.productByKey("SeasonPass") :: any).suggestedPrice, 249, "passe premium à 249 R$")
	-- thème de Noël : seulement avec l'objet de saison
	check(not Themes.canUse("xmas", function()
		return true
	end), "thème de Noël : pas avec un game pass")
	check(Themes.canUse("xmas", function()
		return false
	end, function(id)
		return id == "xmasTheme"
	end), "thème de Noël avec l'objet de saison")
end

-- Tutoriel ----------------------------------------------------------------------------------------
print("Tutoriel")
do
	local Tutorial = loadShared("Tutorial")
	-- les 5 constructions sont les 5 premières du vrai jeu, dans l'ordre, chacune à une étape
	eq(#Tutorial.Items, 5, "5 constructions dans le tutoriel")
	local seen = {}
	for _, step in Tutorial.Steps do
		if step.item then
			table.insert(seen, step.item)
		end
		check(step.nova ~= "" and step.goal ~= "", step.id .. " : NOVA parle et un objectif est affiché")
	end
	eq(table.concat(seen, ","), table.concat(Tutorial.Items, ","), "une étape par construction, dans l'ordre")
	for index, itemId in Tutorial.Items do
		local item = Items.ById[itemId]
		check(item ~= nil, itemId .. " existe")
		if item then
			for _, required in item.requires or {} do
				local position = table.find(Tutorial.Items, required)
				check(position ~= nil and position < index, itemId .. " : " .. required .. " est construit avant")
			end
		end
	end
	eq(Tutorial.cost("drill_1"), 0, "la première foreuse est offerte")
	-- enchaînement des étapes
	local id, count = Tutorial.first(), 1
	while Tutorial.nextStep(id) do
		id = Tutorial.nextStep(id) :: string
		count += 1
	end
	eq(id, "graduate", "la dernière étape est le diplôme")
	eq(count, #Tutorial.Steps, "toutes les étapes sont parcourues")
	eq(Tutorial.nextStep("graduate"), nil, "rien après le diplôme")
	check(Tutorial.StepIndex.collect > Tutorial.StepIndex.watch and Tutorial.StepIndex.raid > Tutorial.StepIndex.solar, "coffre puis pillage dans le bon ordre")
	-- prime de diplôme : de quoi tout reconstruire
	local total = 0
	for _, itemId in Tutorial.Items do
		total += Items.ById[itemId].cost
	end
	eq(Tutorial.graduationCredits(), total, "prime = prix des 5 constructions")
	check(Tutorial.graduationCredits() > 0, "prime non nulle")
	-- qui fait le tutoriel
	check(Tutorial.isNewPlayer({ stats = { purchases = 0 } }), "nouveau joueur")
	check(not Tutorial.isNewPlayer({ stats = { purchases = 3 } }), "ancien joueur dispensé")
	check(not Tutorial.isNewPlayer({ tutorialDone = true, stats = { purchases = 0 } }), "tutoriel déjà fait")
	check(Tutorial.isNewPlayer({}), "données vides : nouveau joueur")
	-- il faut vider le coffre pour payer la 2e foreuse : le seuil « regarde » reste en dessous de son prix
	check(Tutorial.WatchVault < Tutorial.cost("drill_2"), "le seuil du coffre ne paie pas tout seul la foreuse II")
	check(Tutorial.SpeedMultiplier > 1 and Tutorial.Stations.count >= Config.PlotCount * 2, "crédits accélérés, une station par joueur (10 joueurs)")
end

print(string.format("\n%d vérifications réussies, %d échecs", passed, failed))
if failed > 0 then
	process.exit(1)
end
