--[[
	Realism — style réaliste de « base martienne » : des couleurs sobres et usées, comme du vrai
	matériel posé depuis des années dans la poussière.

	Recolore les pièces d'un modèle déjà construit :
	  - les couleurs vives des recettes deviennent des teintes réelles (peinture ternie) :
	    saturation fortement baissée, jamais de blanc pur, et un voile de poussière ocre ;
	  - les néons gardent leur teinte mais moins criarde ; un grand néon (bande, anneau) n'est
	    pas réaliste : il devient du métal peint de la même couleur ;
	  - les lumières prennent des teintes plus neutres.
	Ne touche pas : la couleur de l'équipe ou du thème (les thèmes la recolorent ensuite par
	correspondance exacte), les lasers, les champs de force, les pièces marquées KeepStyle.
	Une pièce n'est recolorée qu'une fois, même si plusieurs passes la rencontrent.
]]

local Realism = {}

Realism.Saturation = 0.42 -- part de la saturation gardée (peinture ternie)
Realism.NeonSaturation = 0.65 -- voyants : teinte gardée, moins criarde
Realism.LightSaturation = 0.55
Realism.MaxValue = 0.84 -- pas de blanc pur
Realism.Dust = Color3.fromRGB(190, 156, 128) -- voile de poussière ocre
Realism.DustShare = 0.1
Realism.NeonMaxFace = 3 -- studs² : au-delà, un néon devient du métal peint

local done: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Teinte réaliste d'une couleur (pièce opaque).
function Realism.color(c: Color3): Color3
	local h, s, v = c:ToHSV()
	local out = Color3.fromHSV(h, s * Realism.Saturation, math.min(v, Realism.MaxValue))
	return out:Lerp(Realism.Dust, Realism.DustShare)
end

-- Teinte d'un voyant (néon) ou d'une lumière : même couleur, moins saturée.
function Realism.glow(c: Color3, share: number?): Color3
	local h, s, v = c:ToHSV()
	return Color3.fromHSV(h, s * (share or Realism.NeonSaturation), v)
end

local function same(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.01
end

local function exempt(color: Color3, keep: { Color3 }?): boolean
	if keep then
		for _, k in keep do
			if same(color, k) then
				return true
			end
		end
	end
	return false
end

-- Vrai si la pièce garde ses couleurs (lasers, champs de force, pièces marquées).
function Realism.keeps(part: BasePart): boolean
	return part.Name == "Laser"
		or part.Material == Enum.Material.ForceField
		or part:GetAttribute("KeepStyle") ~= nil
		or part:GetAttribute("Laser") ~= nil
end

-- Recolore une pièce. Renvoie vrai si elle a changé.
function Realism.part(part: BasePart, keep: { Color3 }?): boolean
	if done[part] or Realism.keeps(part) then
		return false
	end
	done[part] = true
	if exempt(part.Color, keep) then
		return false
	end
	if part.Material == Enum.Material.Neon then
		local size = part.Size
		local face = math.max(size.X * size.Y, size.Y * size.Z, size.X * size.Z)
		if face > Realism.NeonMaxFace and part.Transparency < 0.3 then
			part.Material = Enum.Material.Metal
			part.Color = Realism.color(part.Color)
		else
			part.Color = Realism.glow(part.Color)
		end
	else
		part.Color = Realism.color(part.Color)
	end
	return true
end

-- Recolore tout un modèle. keep : couleurs à laisser telles quelles (équipe, thème).
-- Renvoie le nombre de pièces recolorées.
function Realism.apply(root: Instance, keep: { Color3 }?): number
	local count = 0
	for _, d in root:GetDescendants() do
		if d:IsA("BasePart") and not d:IsA("Terrain") then
			if Realism.part(d, keep) then
				count += 1
			end
		elseif d:IsA("Light") and not done[d] then
			done[d] = true
			if not exempt(d.Color, keep) then
				d.Color = Realism.glow(d.Color, Realism.LightSaturation)
			end
		end
	end
	return count
end

return Realism
