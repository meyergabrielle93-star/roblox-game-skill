--[[
	Detailing — finitions réalistes des bâtiments, posées avant l'arrondi des arêtes (Soften) :

	  - matières selon le rôle de la pièce : la coque claire devient une peinture grainée
	    (Plastic), les pièces grises du métal brossé (Metal) ; les couleurs vives restent de la
	    peinture lisse, le verre, le néon, le béton et les dalles ne changent pas ;
	  - joints de panneaux : de fines rainures sombres découpent les grandes faces de coque en
	    panneaux d'environ 4 studs, comme sur un vrai module spatial (l'échelle se lit tout de
	    suite, le bâtiment ne ressemble plus à un bloc). Quand la texture de coque est importée
	    (shared/Textures, emplacement Plastic), elle dessine déjà les panneaux : pas de joints ;
	  - sable accumulé : de petites congères au pied des bâtiments, du côté d'où vient le vent
	    (le même vent que la poussière du client : Controllers/Ambience).

	Les pièces ajoutées sont du décor : ni collision, ni ombre, ni clic. Elles portent l'attribut
	« Detail » et restent dans le même modèle que leur pièce (elles suivent ses déplacements).
	Rien n'est ajouté sur ce qui est animé, transparent ou porte un affichage.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Textures = require(ReplicatedStorage:WaitForChild("Shared").Textures)
local Soften = require(script.Parent.Soften)

local Detailing = {}

Detailing.Wind = Vector3.new(0.92, 0, 0.39).Unit -- vers où souffle le vent
Detailing.HullMaterial = Enum.Material.Plastic
Detailing.MetalMaterial = Enum.Material.Metal
Detailing.SeamSpacing = 4 -- taille d'un panneau (studs)
Detailing.SeamMinFace = 3 -- une face plus petite n'a pas de joints
Detailing.SeamInset = 1 -- les joints s'arrêtent avant les arêtes (arrondies ensuite)
Detailing.MaxSeams = 4 -- par direction et par face
Detailing.SeamWidth = 0.08
Detailing.SeamDepth = 0.06
Detailing.SeamShade = 0.8 -- couleur du joint = couleur de la coque x SeamShade
Detailing.DriftColor = Color3.fromRGB(170, 128, 100) -- poussière pâle et terne, pas le sable vif du sol
Detailing.DriftMinHeight = 3 -- mur assez haut pour retenir du sable
Detailing.DriftMinWidth = 4 -- et assez large (pas les pieds des machines)

local SKIP_MATERIALS = {
	[Enum.Material.Neon] = true,
	[Enum.Material.Glass] = true,
	[Enum.Material.ForceField] = true,
}
local PAINT = {
	[Enum.Material.SmoothPlastic] = true,
	[Enum.Material.Plastic] = true,
}

-- Rôle d'une pièce selon sa couleur : "hull" (coque claire), "metal" (gris), nil (inchangée).
function Detailing.role(part: BasePart): string?
	if not PAINT[part.Material] or part.Transparency > 0.3 then
		return nil
	end
	local c = part.Color
	local high = math.max(c.R, c.G, c.B)
	local low = math.min(c.R, c.G, c.B)
	if high <= 0 or (high - low) / high > 0.18 then
		return nil -- couleur franche : peinture lisse
	end
	local luminance = 0.299 * c.R + 0.587 * c.G + 0.114 * c.B
	if luminance > 0.62 then
		return "hull"
	elseif luminance > 0.12 then
		return "metal"
	end
	return nil -- noirs (écrans, ombres)
end

-- Matière réaliste d'une pièce. Renvoie vrai si elle a changé.
function Detailing.material(part: BasePart): boolean
	local role = Detailing.role(part)
	if role == "hull" then
		part.Material = Detailing.HullMaterial
		return true
	elseif role == "metal" then
		part.Material = Detailing.MetalMaterial
		return true
	end
	return false
end

local function decor(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p:SetAttribute("Detail", true)
	p.Parent = parent
	return p
end

-- Pièce qui peut recevoir des détails (pavé fixe, opaque, sans affichage, non animé).
function Detailing.eligible(part: Instance, root: Instance, skip: { [string]: boolean }?): boolean
	if not part:IsA("Part") or part.Shape ~= Enum.PartType.Block or not part.Anchored then
		return false
	end
	if part:GetAttribute("Detail") or part.Name == "Bevel" or (skip and skip[part.Name]) then
		return false
	end
	if SKIP_MATERIALS[part.Material] or part.Transparency > 0.3 then
		return false
	end
	return not Soften.hasDisplay(part) and not Soften.animated(part, root)
end

-- Vrai tant que la texture de coque n'est pas importée (sinon elle dessine déjà les panneaux).
function Detailing.seamsWanted(): boolean
	local slot = Textures.Slots.Plastic
	return slot == nil or slot.color == ""
end

-- Positions (le long d'un côté de longueur `length`) des joints qui le découpent en panneaux.
function Detailing.seamOffsets(length: number): { number }
	local count = math.clamp(math.floor(length / Detailing.SeamSpacing + 0.5), 1, Detailing.MaxSeams + 1)
	local offsets = {}
	for i = 1, count - 1 do
		table.insert(offsets, -length / 2 + length * i / count)
	end
	return offsets
end

local AXES = { Vector3.xAxis, Vector3.yAxis, Vector3.zAxis }

-- Joints de panneaux sur les faces visibles d'une pièce de coque (côtés et dessus).
-- Renvoie le nombre de pièces ajoutées.
function Detailing.seams(part: Part): number
	local cf = part.CFrame
	local dims = { part.Size.X, part.Size.Y, part.Size.Z }
	local color = Color3.new(part.Color.R * Detailing.SeamShade, part.Color.G * Detailing.SeamShade, part.Color.B * Detailing.SeamShade)
	local added = 0
	for normalAxis = 1, 3 do
		local u, v = (normalAxis % 3) + 1, ((normalAxis + 1) % 3) + 1
		local w, h = dims[u], dims[v]
		if w >= Detailing.SeamMinFace and h >= Detailing.SeamMinFace then
			for _, sign in { 1, -1 } do
				local normal = cf:VectorToWorldSpace(AXES[normalAxis] * sign)
				if normal.Y > -0.3 then -- jamais dessous
					local face = AXES[normalAxis] * sign * (dims[normalAxis] / 2 + Detailing.SeamDepth * 0.25)
					-- joints parallèles à v (répartis le long de u), puis parallèles à u
					for _, pass in { { along = u, across = v, length = w, span = h }, { along = v, across = u, length = h, span = w } } do
						local seamLength = pass.span - 2 * Detailing.SeamInset
						if seamLength > 0.5 then
							for _, offset in Detailing.seamOffsets(pass.length) do
								local size = { 0, 0, 0 }
								size[normalAxis] = Detailing.SeamDepth
								size[pass.along] = Detailing.SeamWidth
								size[pass.across] = seamLength
								local position = face + AXES[pass.along] * offset
								decor(
									part.Parent :: Instance,
									"Seam",
									Vector3.new(size[1], size[2], size[3]),
									cf * CFrame.new(position),
									color,
									Enum.Material.SmoothPlastic
								)
								added += 1
							end
						end
					end
				end
			end
		end
	end
	return added
end

-- Petite valeur pseudo-aléatoire stable (0..1) liée à une position.
local function jitter(position: Vector3, salt: number): number
	return math.noise(position.X * 0.173 + salt, position.Z * 0.191, salt * 0.37) * 0.5 + 0.5
end

-- Congères de sable au pied d'une pièce posée au sol (à groundY), sur les faces au vent.
-- Renvoie le nombre de pièces ajoutées.
function Detailing.drifts(part: Part, groundY: number): number
	local cf = part.CFrame
	if math.abs(cf.UpVector.Y) < 0.98 or part.Size.Y < Detailing.DriftMinHeight then
		return 0
	end
	local bottom = cf.Position.Y - part.Size.Y / 2
	if bottom < groundY - 0.3 or bottom > groundY + 0.8 then
		return 0
	end
	local added = 0
	for _, info in {
		{ axis = Vector3.xAxis, half = part.Size.X / 2, width = part.Size.Z },
		{ axis = Vector3.zAxis, half = part.Size.Z / 2, width = part.Size.X },
	} do
		if info.width >= Detailing.DriftMinWidth then
			for _, sign in { 1, -1 } do
				local normal = cf:VectorToWorldSpace(info.axis * sign)
				normal = Vector3.new(normal.X, 0, normal.Z)
				if normal.Magnitude > 0.5 and normal.Unit:Dot(Detailing.Wind) < -0.3 then
					normal = normal.Unit
					local foot = Vector3.new(cf.Position.X, bottom, cf.Position.Z) + normal * info.half
					local k = jitter(foot, sign)
					local length = math.min(info.width * (0.6 + 0.3 * k), 8)
					local height = 0.25 + 0.2 * jitter(foot, 3 + sign) -- partie visible (l'autre moitié est sous le sol)
					local depth = 1.6 + 1.0 * k
					local along = Vector3.yAxis:Cross(normal)
					local slide = (jitter(foot, 7) - 0.5) * (info.width - length) * 0.8
					local center = foot + normal * (depth * 0.3) + along * slide
					local drift = decor(
						part.Parent :: Instance,
						"SandDrift",
						Vector3.new(length, height * 2, depth),
						CFrame.lookAt(center, center + normal), -- longueur le long du mur, profondeur vers l'extérieur
						Detailing.DriftColor:Lerp(Color3.fromRGB(190, 150, 118), jitter(foot, 11)),
						Enum.Material.Sand
					)
					local mesh = Instance.new("SpecialMesh")
					mesh.MeshType = Enum.MeshType.Sphere
					mesh.Parent = drift
					added += 1
				end
			end
		end
	end
	return added
end

export type Report = { materials: number, seams: number, drifts: number }

--[[
	Pose les finitions sous root. skip : noms de pièces à laisser telles quelles.
	groundY : hauteur du sol (monde) ; sans elle, pas de sable accumulé.
]]
function Detailing.apply(root: Instance, skip: { [string]: boolean }?, groundY: number?): Report
	local report = { materials = 0, seams = 0, drifts = 0 }
	local seams = Detailing.seamsWanted()
	local parts = {}
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and not d:GetAttribute("Detail") and not (skip and skip[d.Name]) and not d:IsA("Terrain") then
			table.insert(parts, d)
		end
	end
	for _, part in parts do
		if Detailing.material(part) then
			report.materials += 1
		end
		if Detailing.eligible(part, root, skip) then
			local p = part :: Part
			if seams and Detailing.role(p) == "hull" then
				report.seams += Detailing.seams(p)
			end
			if groundY then
				report.drifts += Detailing.drifts(p, groundY)
			end
		end
	end
	return report
end

return Detailing
