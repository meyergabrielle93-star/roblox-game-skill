--[[
	Soften — arrondit les arêtes des pièces en forme de pavé (clôtures, portail, murs, tour,
	socles…), pour un rendu moins « blocs ».

	Un pavé (longueur L le long de son axe principal, section W x H) devient :
	  - la pièce d'origine, amincie dans un sens (section W x (H - 2r)) : elle garde son nom,
	    ses attributs, ses enfants et sa collision ;
	  - un second pavé (section (W - 2r) x H) et quatre cylindres de rayon r le long des
	    arêtes (pièces « Bevel »), qui copient couleur, matériau, transparence et collisions.
	Axe principal : la plus grande dimension ; pour une pièce presque cubique, la verticale
	(angles verticaux arrondis, comme un meuble aux coins doux).

	Ne touche pas : les petites pièces et plaques fines, le néon, le verre, les champs de force,
	les pièces transparentes, celles qui portent un affichage (SurfaceGui, Decal, Texture), et
	tout ce qui est animé (attributs Float, Spin, Sway, Pulse, Glow, Laser sur la pièce ou un parent).
]]

local Soften = {}

Soften.MinThickness = 1.2 -- plus fin : plaque, laissée telle quelle
Soften.MinVolume = 8
Soften.MaxRadius = 0.9
Soften.RadiusShare = 0.3 -- rayon = part de la plus petite dimension de la section

local SKIP_MATERIALS = {
	[Enum.Material.Neon] = true,
	[Enum.Material.Glass] = true,
	[Enum.Material.ForceField] = true,
}
local ANIMATED = { "Float", "Spin", "Sway", "Pulse", "Glow", "Laser" }
local DISPLAYS = { "SurfaceGui", "Decal", "Texture", "SurfaceAppearance", "ClickDetector" }

-- Vrai si la pièce ou un de ses parents (jusqu'à root) est animé.
function Soften.animated(part: Instance, root: Instance): boolean
	local node: Instance? = part
	while node and node ~= root.Parent do
		for _, name in ANIMATED do
			if node:GetAttribute(name) ~= nil then
				return true
			end
		end
		node = node.Parent
	end
	return false
end

-- Vrai si la pièce porte un affichage (écran, image, clic) ou une forme maillée.
function Soften.hasDisplay(part: Instance): boolean
	for _, child in part:GetChildren() do
		if child:IsA("DataModelMesh") then
			return true
		end
		for _, class in DISPLAYS do
			if child:IsA(class) then
				return true
			end
		end
	end
	return false
end

-- Vrai si la pièce peut être arrondie. skip : noms à laisser tels quels.
function Soften.eligible(part: Instance, root: Instance, skip: { [string]: boolean }?): boolean
	if not part:IsA("Part") or part.Shape ~= Enum.PartType.Block or not part.Anchored then
		return false
	end
	if part.Name == "Bevel" or part:GetAttribute("Softened") or part:GetAttribute("Detail") or (skip and skip[part.Name]) then
		return false
	end
	if SKIP_MATERIALS[part.Material] or part.Transparency > 0.3 then
		return false
	end
	local s = part.Size
	if math.min(s.X, s.Y, s.Z) < Soften.MinThickness or s.X * s.Y * s.Z < Soften.MinVolume then
		return false
	end
	return not Soften.hasDisplay(part) and not Soften.animated(part, root)
end

-- Axe principal (1 = X, 2 = Y, 3 = Z), axes de la section (u, v) et rayon pour une taille s.
function Soften.plan(s: Vector3, forcedAxis: number?): (number, number, number, number)
	local dims = { s.X, s.Y, s.Z }
	local axis = forcedAxis
	if not axis then
		local longest = 1
		for i = 2, 3 do
			if dims[i] > dims[longest] then
				longest = i
			end
		end
		axis = longest
		local a, b = dims[(longest % 3) + 1], dims[((longest + 1) % 3) + 1]
		if dims[longest] < math.min(a, b) * 1.6 then
			axis = 2 -- presque cubique : angles verticaux arrondis
		end
	end
	local chosen = axis :: number
	local u, v = (chosen % 3) + 1, ((chosen + 1) % 3) + 1
	local radius = math.min(Soften.MaxRadius, math.min(dims[u], dims[v]) * Soften.RadiusShare)
	return chosen, u, v, radius
end

local COPIED = { "Color", "Material", "MaterialVariant", "Transparency", "Reflectance", "CanCollide", "CanQuery", "CanTouch", "CastShadow" }

local function companion(part: Part, shape: Enum.PartType, size: Vector3, cf: CFrame): Part
	local p = Instance.new("Part")
	p.Name = "Bevel"
	p.Shape = shape
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for _, property in COPIED do
		(p :: any)[property] = (part :: any)[property]
	end
	p.Size = size
	p.CFrame = cf
	p.Parent = part.Parent
	return p
end

-- Arrondit une pièce. axis/radius : imposés (sinon choisis selon sa forme). Renvoie le nombre
-- de pièces ajoutées.
function Soften.part(part: Part, axis: number?, radius: number?): number
	local s = part.Size
	local chosen, u, v, r = Soften.plan(s, axis)
	local dims = { s.X, s.Y, s.Z }
	r = math.min(radius or r, dims[u] / 2 - 0.01, dims[v] / 2 - 0.01)
	if r < 0.05 then
		return 0
	end
	local function vector(values: { number }): Vector3
		return Vector3.new(values[1], values[2], values[3])
	end
	local cf = part.CFrame
	-- second pavé : plus étroit sur u, toute la hauteur v
	local second = table.clone(dims)
	second[u] -= 2 * r
	companion(part, Enum.PartType.Block, vector(second), cf)
	-- quatre cylindres le long de l'axe principal (axe d'un cylindre Roblox = X local)
	local turn = if chosen == 1 then CFrame.identity elseif chosen == 2 then CFrame.Angles(0, 0, math.rad(90)) else CFrame.Angles(0, math.rad(90), 0)
	for _, su in { -1, 1 } do
		for _, sv in { -1, 1 } do
			local offset = { 0, 0, 0 }
			offset[u] = su * (dims[u] / 2 - r)
			offset[v] = sv * (dims[v] / 2 - r)
			companion(part, Enum.PartType.Cylinder, Vector3.new(dims[chosen], 2 * r, 2 * r), cf * CFrame.new(vector(offset)) * turn)
		end
	end
	-- la pièce d'origine : plus étroite sur v
	local first = table.clone(dims)
	first[v] -= 2 * r
	part.Size = vector(first)
	part.CFrame = cf
	part:SetAttribute("Softened", true)
	return 5
end

-- Arrondit toutes les pièces éligibles sous root. Renvoie le nombre de pièces ajoutées.
function Soften.apply(root: Instance, skip: { [string]: boolean }?): number
	local list = {}
	for _, d in root:GetDescendants() do
		if Soften.eligible(d, root, skip) then
			table.insert(list, d)
		end
	end
	local added = 0
	for _, part in list do
		added += Soften.part(part :: Part)
	end
	return added
end

return Soften
