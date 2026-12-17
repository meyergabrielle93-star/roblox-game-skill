--[[
	PlanetTerrain — sol de la planète en relief lisse (Terrain de Roblox).

	Remplace le sol en facettes dans Roblox : le Terrain donne des formes douces et des matériaux
	réalistes (sable, grès, sol tassé, sel, roche), là où les facettes faisaient « blocs ».
	  - les zones de jeu (bases, Arène, allées, station, boutique, aires des vaisseaux) restent
	    plates, à BaseLevel, juste sous les sols des bâtiments ;
	  - ailleurs : grandes ondulations, crêtes de dunes allongées par le vent, petites rides,
	    quelques cratères d'impact, et un bourrelet de dunes au bord de la carte qui monte vers
	    les montagnes ;
	  - le matériau change selon la pente et des plaques (grès clair, sol sombre, croûte de sel).

	Le relief est calculé une fois sur une grille (une colonne tous les 4 studs, la taille des
	voxels du Terrain), puis écrit par tuiles avec Terrain:WriteVoxels. La même grille donne la
	hauteur du sol (heightAt) pour poser arbres, rochers et cristaux.

	Rochers et aiguilles de roche sont aussi en Terrain (boulder, spire) : boules et colonnes
	qui se fondent, avec des strates de grès. Ils sont notés (features) pour la neige de Noël.

	Hors de Roblox (tests), le Terrain n'existe pas : WorldBuilder garde alors le sol en facettes.
]]

local PlanetTerrain = {}

PlanetTerrain.Resolution = 4 -- taille d'un voxel (studs)
PlanetTerrain.Tile = 32 -- colonnes par côté de tuile écrite d'un coup (128 studs)
PlanetTerrain.Bottom = -12 -- fond du sol
PlanetTerrain.Top = 32 -- au-dessus du plus haut relief (hors montagnes)
PlanetTerrain.BaseLevel = -0.5 -- zones de jeu : juste sous les sols des bâtiments (y = 0)
PlanetTerrain.Extent = 200 -- le sol continue au-delà du bord jouable, sous les montagnes
PlanetTerrain.FlatMargin = 14 -- plat autour des zones de jeu (studs), avant que le relief monte
PlanetTerrain.Blend = 45 -- longueur de la montée du relief
PlanetTerrain.Swell = 4.5 -- grandes ondulations
PlanetTerrain.Dune = 5.5 -- crêtes des dunes
PlanetTerrain.Ripple = 0.5 -- petites rides
PlanetTerrain.RimHeight = 12 -- bourrelet de dunes au bord de la carte

-- Couleurs des matériaux du Terrain (toute la carte, montagnes comprises).
PlanetTerrain.Palette = {
	-- teintes de vraies photos de Mars : régolithe ocre, plaques de poussière claire, roches brunes
	{ material = Enum.Material.Sand, color = Color3.fromRGB(172, 104, 68) },
	{ material = Enum.Material.Sandstone, color = Color3.fromRGB(184, 128, 90) },
	{ material = Enum.Material.Ground, color = Color3.fromRGB(118, 76, 56) },
	{ material = Enum.Material.Salt, color = Color3.fromRGB(198, 160, 128) },
	{ material = Enum.Material.Rock, color = Color3.fromRGB(106, 78, 66) },
	{ material = Enum.Material.Basalt, color = Color3.fromRGB(66, 52, 48) },
	{ material = Enum.Material.Snow, color = Color3.fromRGB(238, 243, 250) },
}

export type Crater = { x: number, z: number, radius: number, depth: number }
export type Feature = { kind: string, center: Vector3, radius: number, top: number, material: Enum.Material }
export type Field = {
	radius: number, -- bord de la zone jouable
	extent: number, -- rayon du sol en Terrain
	seed: number,
	count: number, -- colonnes de -count à count - 1 sur chaque axe
	heights: { number },
	materials: { Enum.Material },
	craters: { Crater },
}

local function smoothstep(a: number, b: number, x: number): number
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Profil d'un cratère : cuvette au centre, bourrelet sur le bord (relatif au sol autour).
function PlanetTerrain.craterOffset(crater: Crater, x: number, z: number): number
	local dx, dz = x - crater.x, z - crater.z
	local d = math.sqrt(dx * dx + dz * dz) / crater.radius
	if d > 1.6 then
		return 0
	end
	local bowl = if d < 1 then -crater.depth * (1 - d * d) else 0
	local rim = crater.depth * 0.45 * math.exp(-((d - 1) / 0.22) ^ 2)
	return bowl + rim
end

-- Hauteur « brute » du relief en (x, z). free : 0 = zone de jeu (plat), 1 = terrain libre.
function PlanetTerrain.rawHeight(x: number, z: number, radius: number, free: number, seed: number, craters: { Crater }): number
	local r = math.sqrt(x * x + z * z)
	local swell = math.clamp(0.5 + math.noise(x / 170, z / 170, seed) * 1.2, 0, 1) * PlanetTerrain.Swell
	-- crêtes de dunes : bandes allongées (le vent souffle le long de x), un peu tordues
	local warp = math.noise(x / 95 + 11.3, z / 95 - 4.2, seed) * 40
	local band = math.noise((x + warp) / 70, z / 220 + 3.7, seed + 3)
	local ridge = math.clamp(1 - math.abs(band) * 2.4, 0, 1) ^ 2 * PlanetTerrain.Dune
	local ripple = math.noise(x / 13, z / 13, seed + 7) * PlanetTerrain.Ripple
	local rim = smoothstep(radius - 90, radius + 30, r) * PlanetTerrain.RimHeight * (0.7 + 0.3 * math.clamp(math.noise(x / 40, z / 40, seed + 1) + 0.5, 0, 1))
	local crater = 0
	for _, c in craters do
		crater += PlanetTerrain.craterOffset(c, x, z)
	end
	return PlanetTerrain.BaseLevel + math.clamp(free, 0, 1) * (swell + ridge + ripple + rim + crater)
end

-- Matériau de la surface en (x, z), selon la pente et des plaques.
function PlanetTerrain.surfaceMaterial(x: number, z: number, slope: number, free: number, seed: number, craters: { Crater }): Enum.Material
	if free < 0.05 then
		-- autour des bases : sable tassé, avec des traces plus sombres
		return if math.noise(x / 26 + 1.7, z / 26 - 2.3, seed + 5) > 0.25 then Enum.Material.Ground else Enum.Material.Sand
	end
	for _, c in craters do
		local d = math.sqrt((x - c.x) ^ 2 + (z - c.z) ^ 2) / c.radius
		if d < 0.8 then
			return Enum.Material.Ground -- fond de cratère sombre
		elseif d < 1.25 then
			return Enum.Material.Sandstone -- roche claire éjectée sur le bord
		end
	end
	if slope > 0.5 then
		return Enum.Material.Sandstone -- pentes raides : le grès affleure
	end
	local patch = math.noise(x / 45 + 3.1, z / 45 - 8.7, seed)
	if patch > 0.3 then
		return Enum.Material.Sandstone
	elseif patch < -0.34 then
		return Enum.Material.Ground
	end
	if slope < 0.12 and math.noise(x / 110 - 5.5, z / 110 + 9.1, seed + 9) > 0.36 then
		return Enum.Material.Salt -- croûte de sel sur les replats
	end
	return Enum.Material.Sand
end

local function index(field: Field, i: number, j: number): number
	return (i + field.count) * (2 * field.count) + (j + field.count) + 1
end

-- Centre de la colonne (i, j).
function PlanetTerrain.columnCenter(i: number, j: number): (number, number)
	local res = PlanetTerrain.Resolution
	return (i + 0.5) * res, (j + 0.5) * res
end

-- Calcule la grille du relief. flatness(x, z) : 0 dans les zones de jeu, 1 sur le terrain libre.
function PlanetTerrain.new(radius: number, flatness: (number, number) -> number, seed: number, craters: { Crater }?): Field
	local res = PlanetTerrain.Resolution
	local extent = radius + PlanetTerrain.Extent
	local count = math.ceil(extent / res)
	local field: Field = {
		radius = radius,
		extent = extent,
		seed = seed,
		count = count,
		heights = {},
		materials = {},
		craters = craters or {},
	}
	local frees = {}
	for i = -count, count - 1 do
		for j = -count, count - 1 do
			local x, z = PlanetTerrain.columnCenter(i, j)
			local k = index(field, i, j)
			if x * x + z * z <= (extent + res * 2) ^ 2 then
				local free = flatness(x, z)
				frees[k] = free
				field.heights[k] = PlanetTerrain.rawHeight(x, z, radius, free, seed, field.craters)
			end
		end
	end
	-- matériaux : pente mesurée sur les colonnes voisines
	for i = -count, count - 1 do
		for j = -count, count - 1 do
			local k = index(field, i, j)
			local h = field.heights[k]
			if h then
				local function at(di: number, dj: number): number
					local ni, nj = math.clamp(i + di, -count, count - 1), math.clamp(j + dj, -count, count - 1)
					return field.heights[index(field, ni, nj)] or h
				end
				local gx = (at(1, 0) - at(-1, 0)) / (2 * res)
				local gz = (at(0, 1) - at(0, -1)) / (2 * res)
				local x, z = PlanetTerrain.columnCenter(i, j)
				field.materials[k] = PlanetTerrain.surfaceMaterial(x, z, math.sqrt(gx * gx + gz * gz), frees[k], seed, field.craters)
			end
		end
	end
	return field
end

-- Hauteur de la colonne (i, j) (nil hors du sol).
function PlanetTerrain.columnHeight(field: Field, i: number, j: number): number?
	if i < -field.count or i >= field.count or j < -field.count or j >= field.count then
		return nil
	end
	return field.heights[index(field, i, j)]
end

function PlanetTerrain.columnMaterial(field: Field, i: number, j: number): Enum.Material?
	if i < -field.count or i >= field.count or j < -field.count or j >= field.count then
		return nil
	end
	return field.materials[index(field, i, j)]
end

-- Hauteur du dessus du sol en (x, z) : interpolée entre les centres des colonnes.
function PlanetTerrain.heightAt(field: Field, x: number, z: number): number
	local res = PlanetTerrain.Resolution
	local fx, fz = x / res - 0.5, z / res - 0.5
	local i0, j0 = math.floor(fx), math.floor(fz)
	local tx, tz = fx - i0, fz - j0
	local h00 = PlanetTerrain.columnHeight(field, i0, j0)
	local h10 = PlanetTerrain.columnHeight(field, i0 + 1, j0) or h00
	local h01 = PlanetTerrain.columnHeight(field, i0, j0 + 1) or h00
	local h11 = PlanetTerrain.columnHeight(field, i0 + 1, j0 + 1) or h10 or h01
	if not (h00 and h10 and h01 and h11) then
		return PlanetTerrain.BaseLevel
	end
	local a = h00 + (h10 - h00) * tx
	local b = h01 + (h11 - h01) * tx
	return a + (b - a) * tz
end

-- Voxels d'une tuile : colonnes [ci, ci + n) x [cj, cj + n). Renvoie les tableaux
-- materials[x][y][z] et occupancy[x][y][z] attendus par Terrain:WriteVoxels, et vrai si la
-- tuile contient du sol.
function PlanetTerrain.tileVoxels(field: Field, ci: number, cj: number, n: number): ({ any }, { any }, boolean)
	local res = PlanetTerrain.Resolution
	local layers = math.ceil((PlanetTerrain.Top - PlanetTerrain.Bottom) / res)
	local materials, occupancy = {}, {}
	local any = false
	for dx = 1, n do
		local mx, ox = {}, {}
		materials[dx], occupancy[dx] = mx, ox
		for dy = 1, layers do
			mx[dy], ox[dy] = {}, {}
		end
		for dz = 1, n do
			local h = PlanetTerrain.columnHeight(field, ci + dx - 1, cj + dz - 1)
			local material = PlanetTerrain.columnMaterial(field, ci + dx - 1, cj + dz - 1) or Enum.Material.Sand
			for dy = 1, layers do
				local y0 = PlanetTerrain.Bottom + (dy - 1) * res
				local fill = if h then math.clamp((h - y0) / res, 0, 1) else 0
				if fill > 0 then
					any = true
					mx[dy][dz] = material
					ox[dy][dz] = fill
				else
					mx[dy][dz] = Enum.Material.Air
					ox[dy][dz] = 0
				end
			end
		end
	end
	return materials, occupancy, any
end

-- Zone (Region3) d'une tuile, alignée sur la grille des voxels.
function PlanetTerrain.tileRegion(ci: number, cj: number, n: number): Region3
	local res = PlanetTerrain.Resolution
	local layers = math.ceil((PlanetTerrain.Top - PlanetTerrain.Bottom) / res)
	local low = Vector3.new(ci * res, PlanetTerrain.Bottom, cj * res)
	return Region3.new(low, low + Vector3.new(n * res, layers * res, n * res))
end

function PlanetTerrain.applyPalette(terrain: any)
	for _, entry in PlanetTerrain.Palette do
		terrain:SetMaterialColor(entry.material, entry.color)
	end
end

-- Écrit tout le sol dans le Terrain. Renvoie le nombre de tuiles écrites.
function PlanetTerrain.write(terrain: any, field: Field): number
	PlanetTerrain.applyPalette(terrain)
	local n = PlanetTerrain.Tile
	local written = 0
	local ci = -field.count
	while ci < field.count do
		local cj = -field.count
		while cj < field.count do
			local materials, occupancy, any = PlanetTerrain.tileVoxels(field, ci, cj, n)
			if any then
				-- tuile carrée (n x n) : les colonnes au-delà de la grille restent vides
				terrain:WriteVoxels(PlanetTerrain.tileRegion(ci, cj, n), PlanetTerrain.Resolution, materials, occupancy)
				written += 1
			end
			cj += n
		end
		ci += n
	end
	return written
end

-- Rochers et aiguilles en Terrain ----------------------------------------------------------------
PlanetTerrain.features = {} :: { Feature }

-- Gros rocher : deux ou trois boules qui se fondent, à moitié enterrées.
function PlanetTerrain.boulder(terrain: any, ground: Vector3, size: number, rng: Random, material: Enum.Material): Feature
	local main = size * 0.5
	local center = ground + Vector3.new(0, main * 0.35, 0)
	terrain:FillBall(center, main, material)
	local top = center.Y + main
	for _ = 1, rng:NextInteger(1, 2) do
		local angle = rng:NextNumber(0, math.pi * 2)
		local r = main * rng:NextNumber(0.55, 0.8)
		local offset = Vector3.new(math.cos(angle), 0, math.sin(angle)) * main * rng:NextNumber(0.6, 0.95)
		local c = ground + offset + Vector3.new(0, r * rng:NextNumber(0.1, 0.4), 0)
		terrain:FillBall(c, r, material)
		top = math.max(top, c.Y + r)
	end
	local feature = { kind = "boulder", center = ground, radius = size * 0.9, top = top, material = material }
	table.insert(PlanetTerrain.features, feature)
	return feature
end

-- Aiguille de roche (« cheminée de fée ») : colonne en strates de grès et de roche, un peu
-- penchée, coiffée d'un bloc plus large.
function PlanetTerrain.spire(terrain: any, ground: Vector3, size: number, height: number, rng: Random): Feature
	local tilt = CFrame.Angles(rng:NextNumber(-0.08, 0.08), rng:NextNumber(0, 6.28), rng:NextNumber(-0.08, 0.08))
	local foot = CFrame.new(ground + Vector3.new(0, -2, 0)) * tilt
	local layers = 4
	local y = 0
	for layer = 1, layers do
		local h = (height / layers) * rng:NextNumber(0.85, 1.15)
		local radius = size * (0.5 - layer * 0.05) * rng:NextNumber(0.9, 1.1)
		local material = if layer % 2 == 0 then Enum.Material.Sandstone else Enum.Material.Rock
		terrain:FillCylinder(foot * CFrame.new(rng:NextNumber(-0.6, 0.6), y + h / 2, rng:NextNumber(-0.6, 0.6)), h + 1, radius, material)
		y += h
	end
	-- pied élargi (éboulis) et coiffe
	terrain:FillBall(ground + Vector3.new(0, -size * 0.25, 0), size * 0.8, Enum.Material.Sand)
	local capCenter = foot:PointToWorldSpace(Vector3.new(0, y + size * 0.1, 0))
	terrain:FillBall(capCenter, size * 0.42, Enum.Material.Rock)
	local feature = { kind = "spire", center = ground, radius = size * 0.8, top = capCenter.Y + size * 0.42, material = Enum.Material.Rock }
	table.insert(PlanetTerrain.features, feature)
	return feature
end

-- Neige de Noël ---------------------------------------------------------------------------------
PlanetTerrain.terrain = nil :: any -- Terrain utilisé pour le sol (nil = sol en facettes)
PlanetTerrain.field = nil :: Field? -- relief écrit dans ce Terrain
PlanetTerrain.snowCells = {} :: { Vector3 } -- centres des plaques de neige au sol
PlanetTerrain.SnowCell = 24 -- côté d'une plaque de neige

local function snowRegion(center: Vector3, half: number, low: number, high: number): Region3
	return Region3.new(Vector3.new(center.X - half, low, center.Z - half), Vector3.new(center.X + half, high, center.Z + half)):ExpandToGrid(PlanetTerrain.Resolution)
end

-- Pose (snowy = true) ou retire la neige : le sable des plaques et le dessus des rochers
-- deviennent de la neige, puis reprennent leur matériau.
function PlanetTerrain.setSnow(snowy: boolean): number
	local terrain = PlanetTerrain.terrain
	if not terrain then
		return 0
	end
	local changed = 0
	local res = PlanetTerrain.Resolution
	local function cells()
		for _, center in PlanetTerrain.snowCells do
			local region = snowRegion(center, PlanetTerrain.SnowCell / 2, PlanetTerrain.Bottom, PlanetTerrain.Top)
			if snowy then
				terrain:ReplaceMaterial(region, res, Enum.Material.Sand, Enum.Material.Snow)
			else
				terrain:ReplaceMaterial(region, res, Enum.Material.Snow, Enum.Material.Sand)
			end
			changed += 1
		end
	end
	local function tops()
		for _, feature in PlanetTerrain.features do
			-- le haut du rocher seulement (le sol autour garde son matériau)
			local low = feature.top - math.min(4, (feature.top - feature.center.Y) * 0.5)
			local region = snowRegion(feature.center, feature.radius, low, feature.top + res)
			if snowy then
				terrain:ReplaceMaterial(region, res, feature.material, Enum.Material.Snow)
			else
				terrain:ReplaceMaterial(region, res, Enum.Material.Snow, feature.material)
			end
			changed += 1
		end
	end
	-- au retrait, les rochers d'abord : sinon leur neige redeviendrait du sable
	if snowy then
		cells()
		tops()
	else
		tops()
		cells()
	end
	return changed
end

return PlanetTerrain
