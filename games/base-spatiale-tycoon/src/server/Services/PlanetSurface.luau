--[[
	PlanetSurface — sol de la planète en facettes (secours quand le Terrain de Roblox n'est pas
	disponible, par exemple dans les tests : dans Roblox, le sol est en relief lisse, voir
	PlanetTerrain), et arbres extraterrestres.

	Une grille de triangles couvre tout le disque de la carte :
	  - les zones de jeu (bases, Arène, allées, station, boutique, aires des vaisseaux) restent
	    plates, au niveau BaseLevel, juste sous les sols des bâtiments ;
	  - ailleurs, le relief monte en douceur (quelques studs), et un bourrelet de dunes borde la carte ;
	  - chaque triangle a sa teinte de sable (deux tons + éclats clairs), d'où l'effet « facettes ».

	Un triangle quelconque est dessiné avec deux WedgePart (méthode classique) ; leur face du dessus
	tombe exactement sur le triangle, l'épaisseur part vers le bas.
]]

local PlanetSurface = {}

PlanetSurface.Cell = 34 -- côté d'une case de la grille (studs)
PlanetSurface.Thickness = 1.2 -- épaisseur des facettes, sous la surface
PlanetSurface.BaseLevel = -0.25 -- hauteur des zones plates (juste sous les sols à y = 0)
PlanetSurface.MaxBump = 3.2 -- relief maximal hors des zones de jeu
PlanetSurface.RimHeight = 10 -- bourrelet de dunes au bord de la carte
PlanetSurface.EdgeLevel = -1.05 -- les derniers sommets s'enfoncent sous le sol de l'horizon
PlanetSurface.Jitter = 0.22 -- décalage des sommets (part d'une case) : facettes irrégulières

-- Teintes de la maquette : deux tons de sable rouille et des éclats plus clairs.
PlanetSurface.Colors = {
	a = Color3.fromRGB(222, 110, 62),
	b = Color3.fromRGB(204, 92, 52),
	light = Color3.fromRGB(238, 152, 94),
}

export type Surface = {
	cell: number,
	count: number, -- sommets de -count à +count sur chaque axe
	radius: number,
	seed: number,
	heights: { [number]: number },
	offsets: { [number]: Vector3 }, -- décalage horizontal de chaque sommet
}

local function key(i: number, j: number): number
	return (i + 1000) * 4000 + (j + 1000)
end

local function smoothstep(a: number, b: number, x: number): number
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Hauteur d'un sommet. free : 0 = zone de jeu (plat), 1 = terrain libre.
function PlanetSurface.vertexHeight(x: number, z: number, radius: number, free: number, seed: number): number
	local r = math.sqrt(x * x + z * z)
	if r > radius + PlanetSurface.Cell * 0.5 then
		return PlanetSurface.EdgeLevel
	end
	local n1 = math.noise(x / 80, z / 80, seed)
	local n2 = math.noise(x / 31 + 7.3, z / 31 - 2.1, seed)
	local bump = math.clamp(0.45 + n1 * 1.1 + n2 * 0.35, 0, 1) * PlanetSurface.MaxBump
	local rim = smoothstep(radius - 75, radius - 8, r) * PlanetSurface.RimHeight * (0.65 + 0.35 * math.clamp(n2 + 0.5, 0, 1))
	return PlanetSurface.BaseLevel + math.clamp(free, 0, 1) * (bump + rim)
end

-- Calcule la grille. flatness(x, z) renvoie 0 dans les zones de jeu, 1 sur le terrain libre.
function PlanetSurface.new(radius: number, flatness: (number, number) -> number, seed: number): Surface
	local cell = PlanetSurface.Cell
	local count = math.ceil((radius + cell * 1.5) / cell)
	local heights, offsets = {}, {}
	local rng = Random.new(seed + 1)
	local jitter = cell * PlanetSurface.Jitter
	for i = -count, count do
		for j = -count, count do
			local edge = math.abs(i) == count or math.abs(j) == count
			local offset = if edge then Vector3.zero else Vector3.new(rng:NextNumber(-jitter, jitter), 0, rng:NextNumber(-jitter, jitter))
			local x, z = i * cell + offset.X, j * cell + offset.Z
			offsets[key(i, j)] = offset
			heights[key(i, j)] = PlanetSurface.vertexHeight(x, z, radius, flatness(x, z), seed)
		end
	end
	return { cell = cell, count = count, radius = radius, seed = seed, heights = heights, offsets = offsets }
end

-- Sommet (i, j), décalé, à sa hauteur.
function PlanetSurface.vertex(s: Surface, i: number, j: number): Vector3
	local k = key(i, j)
	local offset = s.offsets[k]
	return Vector3.new(i * s.cell + offset.X, s.heights[k], j * s.cell + offset.Z)
end
local vertex = PlanetSurface.vertex

-- Les deux triangles de la case (i, j) (la diagonale alterne d'une case à l'autre).
local function cellTriangles(s: Surface, i: number, j: number): ({ Vector3 }, { Vector3 })
	local p00, p10, p01, p11 = vertex(s, i, j), vertex(s, i + 1, j), vertex(s, i, j + 1), vertex(s, i + 1, j + 1)
	if (i + j) % 2 == 0 then
		return { p00, p10, p11 }, { p00, p11, p01 }
	end
	return { p00, p10, p01 }, { p10, p11, p01 }
end

-- Hauteur du point (x, z) sur le triangle tri, ou nil s'il n'est pas dedans (vu du dessus).
local function heightOn(tri: { Vector3 }, x: number, z: number): number?
	local a, b, c = tri[1], tri[2], tri[3]
	local det = (b.Z - c.Z) * (a.X - c.X) + (c.X - b.X) * (a.Z - c.Z)
	if math.abs(det) < 1e-9 then
		return nil
	end
	local wa = ((b.Z - c.Z) * (x - c.X) + (c.X - b.X) * (z - c.Z)) / det
	local wb = ((c.Z - a.Z) * (x - c.X) + (a.X - c.X) * (z - c.Z)) / det
	local wc = 1 - wa - wb
	local eps = -1e-7
	if wa < eps or wb < eps or wc < eps then
		return nil
	end
	return wa * a.Y + wb * b.Y + wc * c.Y
end

-- Hauteur du dessus du sol en (x, z) : même découpage en triangles que les facettes.
function PlanetSurface.heightAt(s: Surface, x: number, z: number): number
	local i0, j0 = math.floor(x / s.cell), math.floor(z / s.cell)
	for di = 0, 2 do
		for dj = 0, 2 do
			-- la case du point d'abord, puis ses voisines (les sommets décalés débordent)
			local i = i0 + (if di == 2 then -1 else di)
			local j = j0 + (if dj == 2 then -1 else dj)
			if i >= -s.count and i < s.count and j >= -s.count and j < s.count then
				local t1, t2 = cellTriangles(s, i, j)
				local h = heightOn(t1, x, z) or heightOn(t2, x, z)
				if h then
					return h
				end
			end
		end
	end
	return PlanetSurface.EdgeLevel
end

-- Les deux triangles de chaque case (la diagonale alterne d'une case à l'autre).
function PlanetSurface.triangles(s: Surface): { { Vector3 } }
	local list = {}
	local limit = s.radius + s.cell * 1.5
	for i = -s.count, s.count - 1 do
		for j = -s.count, s.count - 1 do
			local cx, cz = (i + 0.5) * s.cell, (j + 0.5) * s.cell
			if math.sqrt(cx * cx + cz * cz) <= limit then
				local t1, t2 = cellTriangles(s, i, j)
				table.insert(list, t1)
				table.insert(list, t2)
			end
		end
	end
	return list
end

-- Deux WedgePart qui forment le triangle abc (face du dessus sur le triangle, épaisseur vers le bas).
function PlanetSurface.triangle(parent: Instance, a: Vector3, b: Vector3, c: Vector3, thickness: number, props: { [string]: any }): { WedgePart }
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	-- on renomme les sommets pour que bc soit le plus long côté
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local right = ac:Cross(ab).Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local height = math.abs(ab:Dot(up))
	local normal = if right.Y >= 0 then right else -right -- normale vers le ciel
	local sink = -normal * (thickness / 2)
	local wedges = {}
	for index = 1, 2 do
		local wedge = Instance.new("WedgePart")
		wedge.Anchored = true
		wedge.TopSurface = Enum.SurfaceType.Smooth
		wedge.BottomSurface = Enum.SurfaceType.Smooth
		for k, value in props do
			(wedge :: any)[k] = value
		end
		if index == 1 then
			wedge.Size = Vector3.new(thickness, height, math.abs(ab:Dot(back)))
			wedge.CFrame = CFrame.fromMatrix((a + b) / 2 + sink, right, up, back)
		else
			wedge.Size = Vector3.new(thickness, height, math.abs(ac:Dot(back)))
			wedge.CFrame = CFrame.fromMatrix((a + c) / 2 + sink, -right, up, -back)
		end
		wedge.Parent = parent
		wedges[index] = wedge
	end
	return wedges
end

local function shade(color: Color3, factor: number): Color3
	return Color3.new(math.clamp(color.R * factor, 0, 1), math.clamp(color.G * factor, 0, 1), math.clamp(color.B * factor, 0, 1))
end

-- Pose les facettes. hidden(point) : vrai sous un sol de bâtiment (triangle inutile, non posé).
-- snow(point) : vrai là où la neige se pose pendant la saison de Noël (attribut SnowCover).
function PlanetSurface.build(s: Surface, parent: Instance, hidden: ((Vector3) -> boolean)?, snow: ((Vector3) -> boolean)?): number
	local folder = Instance.new("Folder")
	folder.Name = "PlanetSurface"
	local rng = Random.new(s.seed)
	local placed = 0
	for _, tri in PlanetSurface.triangles(s) do
		local a, b, c = tri[1], tri[2], tri[3]
		local center = (a + b + c) / 3
		if not (hidden and hidden(a) and hidden(b) and hidden(c) and hidden(center)) then
			local n = math.noise(center.X / 45 + 3.1, center.Z / 45 - 8.7, s.seed)
			local light = n > 0.22
			local base = if light then PlanetSurface.Colors.light elseif rng:NextNumber() < 0.5 then PlanetSurface.Colors.a else PlanetSurface.Colors.b
			local wedges = PlanetSurface.triangle(folder, a, b, c, PlanetSurface.Thickness, {
				Name = "Facet",
				Color = shade(base, rng:NextNumber(0.95, 1.04)),
				Material = if light then Enum.Material.Sandstone else Enum.Material.Sand,
				CastShadow = false,
			})
			if snow and snow(center) and snow(a) and snow(b) and snow(c) then
				for _, w in wedges do
					w:SetAttribute("SnowCover", true)
				end
			end
			placed += 2
		end
	end
	folder.Parent = parent
	return placed
end

-- Arbre extraterrestre aux formes douces : tronc légèrement courbé (trois segments avec des
-- nœuds arrondis) et feuillage en boules qui se chevauchent, en dôme ou en parasol.
-- base : pied du tronc, au sol. Le feuillage (modèle « Crown ») se balance au vent côté
-- client (attribut Sway).
function PlanetSurface.alienTree(parent: Instance, base: CFrame, scale: number, foliage: Color3, trunkColor: Color3, rng: Random): Model
	local tree = Instance.new("Model")
	tree.Name = "AlienTree"
	tree:SetAttribute("Sway", true)
	local function piece(container: Instance, name: string, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, collide: boolean): Part
		local piece = Instance.new("Part")
		piece.Name = name
		piece.Shape = shape
		piece.Anchored = true
		piece.CanCollide = collide
		piece.Size = size
		piece.CFrame = cf
		piece.Color = color
		piece.Material = material
		piece.TopSurface = Enum.SurfaceType.Smooth
		piece.BottomSurface = Enum.SurfaceType.Smooth
		piece.Parent = container
		return piece
	end
	-- tronc : un pied droit, puis deux segments penchés dans un sens puis dans l'autre
	local lean = rng:NextNumber(0, math.pi * 2)
	local width = 2.2 * scale
	local lower = 8 * scale
	local trunk = piece(tree, "Trunk", Enum.PartType.Cylinder, Vector3.new(lower, width, width), base * CFrame.new(0, lower / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), trunkColor, Enum.Material.Wood, true)
	local joint = base * CFrame.new(0, lower, 0)
	local bends = { rng:NextNumber(0.18, 0.3), -rng:NextNumber(0.12, 0.24) }
	for k, bend in bends do
		local length = (if k == 1 then 7 else 6) * scale
		local w = width * (if k == 1 then 0.85 else 0.7)
		piece(tree, "Knot", Enum.PartType.Ball, Vector3.one * w * 1.08, joint, shade(trunkColor, 0.92), Enum.Material.Wood, true)
		local dir = CFrame.Angles(0, lean, 0) * CFrame.Angles(bend, 0, 0) * CFrame.Angles(0, -lean, 0)
		local segment = CFrame.new(joint.Position) * (joint - joint.Position) * dir
		piece(tree, "Branch", Enum.PartType.Cylinder, Vector3.new(length, w, w), segment * CFrame.new(0, length / 2, 0) * CFrame.Angles(0, 0, math.rad(90)), trunkColor, Enum.Material.Wood, true)
		joint = segment * CFrame.new(0, length, 0)
	end
	-- feuillage : dôme (grosse boule et satellites) ou parasol (couronne aplatie de boules)
	local crown = Instance.new("Model")
	crown.Name = "Crown"
	local top = joint.Position
	local radius = 5.2 * scale
	local function leaf(offset: Vector3, r: number)
		piece(crown, "Leaf", Enum.PartType.Ball, Vector3.one * r * 2, CFrame.new(top + offset), shade(foliage, rng:NextNumber(0.86, 1.08)), Enum.Material.Grass, false)
	end
	if rng:NextNumber() < 0.5 then
		leaf(Vector3.new(0, radius * 0.45, 0), radius)
		local around = rng:NextInteger(4, 5)
		for k = 1, around do
			local a = (k / around) * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
			leaf(Vector3.new(math.cos(a) * radius * 0.8, rng:NextNumber(-0.1, 0.4) * radius, math.sin(a) * radius * 0.8), radius * rng:NextNumber(0.55, 0.72))
		end
	else
		local ring = 6
		for k = 1, ring do
			local a = (k / ring) * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
			leaf(Vector3.new(math.cos(a) * radius * 0.95, rng:NextNumber(-0.15, 0.15) * radius, math.sin(a) * radius * 0.95), radius * rng:NextNumber(0.5, 0.62))
		end
		leaf(Vector3.new(0, radius * 0.25, 0), radius * 0.75)
	end
	crown.WorldPivot = base
	crown.Parent = tree
	tree.PrimaryPart = trunk
	tree.Parent = parent
	return tree
end

return PlanetSurface
