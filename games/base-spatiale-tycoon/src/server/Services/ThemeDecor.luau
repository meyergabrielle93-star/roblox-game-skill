--[[
	ThemeDecor — décor ajouté à une base par certains thèmes (Themes.luau, champ `decor`).

	« workshop » (Atelier du Père Noël, récompense gratuite du passe de saison) :
	  - sucres d'orge rouges et blancs autour des poteaux de la clôture et des piliers du portail ;
	  - guirlandes vertes à ampoules colorées sur le muret ;
	  - couronnes de Noël sur les piliers du portail ;
	  - piles de cadeaux au pied du portail.

	Tout est purement décoratif : sans collision, invisible pour les tirs et les contacts.
	Le décor vit dans un dossier « ThemeDecor » du modèle de la base, recréé à chaque changement de thème.
]]

local ThemeDecor = {}

local FOLDER = "ThemeDecor"

local RED = Color3.fromRGB(200, 40, 45)
local WHITE = Color3.fromRGB(245, 245, 240)
local GREEN = Color3.fromRGB(40, 110, 60)
local BULBS = {
	Color3.fromRGB(255, 70, 70),
	Color3.fromRGB(255, 200, 80),
	Color3.fromRGB(90, 170, 255),
	Color3.fromRGB(110, 230, 120),
}
local GIFT_COLORS = {
	{ Color3.fromRGB(200, 45, 50), Color3.fromRGB(255, 215, 90) },
	{ Color3.fromRGB(45, 130, 75), Color3.fromRGB(240, 240, 235) },
	{ Color3.fromRGB(60, 110, 200), Color3.fromRGB(255, 215, 90) },
	{ Color3.fromRGB(240, 240, 235), Color3.fromRGB(200, 45, 50) },
}

local BULB_SPACING = 6

local function piece(parent: Instance, props: { [string]: any }): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

-- Sucre d'orge : manchon blanc et anneaux rouges autour d'un poteau.
local function candyCane(parent: Instance, post: BasePart)
	local size = post.Size
	local sleeve = Vector3.new(size.X + 0.12, size.Y, size.Z + 0.12)
	piece(parent, { Name = "CandyCane", Size = sleeve, CFrame = post.CFrame, Color = WHITE })
	local bands = math.max(2, math.floor(size.Y / 1.8))
	for i = 1, bands do
		local y = -size.Y / 2 + (i - 0.5) * (size.Y / bands)
		piece(parent, {
			Name = "CandyStripe",
			Size = Vector3.new(size.X + 0.24, 0.55, size.Z + 0.24),
			CFrame = post.CFrame * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(12)),
			Color = RED,
		})
	end
end

-- Guirlande : boudin vert sur le muret et ampoules colorées.
local function garland(parent: Instance, cap: BasePart, bulbIndex: number): number
	local size = cap.Size
	local alongX = size.X >= size.Z
	local length = if alongX then size.X else size.Z
	piece(parent, {
		Name = "Garland",
		Size = if alongX then Vector3.new(length, 0.4, 0.5) else Vector3.new(0.5, 0.4, length),
		CFrame = cap.CFrame * CFrame.new(0, size.Y / 2 + 0.2, 0),
		Color = GREEN,
		Material = Enum.Material.Grass,
	})
	local count = math.max(1, math.floor(length / BULB_SPACING))
	for i = 1, count do
		local t = -length / 2 + (i - 0.5) * (length / count)
		bulbIndex += 1
		local color = BULBS[(bulbIndex - 1) % #BULBS + 1]
		piece(parent, {
			Name = "Bulb",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.45, 0.45, 0.45),
			CFrame = cap.CFrame * CFrame.new(if alongX then t else 0, size.Y / 2 + 0.55, if alongX then 0 else t),
			Color = color,
			Material = Enum.Material.Neon,
		})
	end
	return bulbIndex
end

-- Couronne de Noël accrochée sur la face avant d'un pilier (côté -Z du pilier).
local function wreath(parent: Instance, pillar: BasePart)
	local center = pillar.CFrame * CFrame.new(0, pillar.Size.Y / 2 - 4, -(pillar.Size.Z / 2 + 0.35))
	local leaves = 12
	for i = 1, leaves do
		local angle = (i / leaves) * math.pi * 2
		piece(parent, {
			Name = "Wreath",
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(0.75, 0.75, 0.75),
			CFrame = center * CFrame.new(math.cos(angle) * 1.1, math.sin(angle) * 1.1, 0),
			Color = if i % 4 == 0 then RED else GREEN,
			Material = if i % 4 == 0 then Enum.Material.SmoothPlastic else Enum.Material.Grass,
		})
	end
	piece(parent, {
		Name = "Bow",
		Size = Vector3.new(1, 0.5, 0.25),
		CFrame = center * CFrame.new(0, -1.15, -0.1),
		Color = RED,
		Material = Enum.Material.Fabric,
	})
end

-- Pile de cadeaux posée au sol, à côté d'un pilier.
local function giftPile(parent: Instance, base: CFrame, seed: number)
	local layout = {
		{ Vector3.new(0, 0, 0), Vector3.new(2.2, 1.8, 2.2) },
		{ Vector3.new(2.1, 0, 0.6), Vector3.new(1.6, 1.3, 1.6) },
		{ Vector3.new(0.6, 0, 2), Vector3.new(1.4, 1.1, 1.4) },
		{ Vector3.new(0.2, 1.8, 0.1), Vector3.new(1.3, 1, 1.3) },
	}
	for i, entry in layout do
		local colors = GIFT_COLORS[(seed + i - 1) % #GIFT_COLORS + 1]
		local size = entry[2]
		local cf = base * CFrame.new(entry[1] + Vector3.new(0, size.Y / 2, 0)) * CFrame.Angles(0, math.rad((seed * 37 + i * 23) % 40 - 20), 0)
		piece(parent, { Name = "Gift", Size = size, CFrame = cf, Color = colors[1] })
		piece(parent, { Name = "Ribbon", Size = Vector3.new(size.X + 0.05, size.Y + 0.05, 0.3), CFrame = cf, Color = colors[2] })
		piece(parent, { Name = "Ribbon", Size = Vector3.new(0.3, size.Y + 0.05, size.Z + 0.05), CFrame = cf, Color = colors[2] })
	end
end

local function workshop(model: Instance, folder: Folder)
	local bulbIndex = 0
	local pillars = {}
	local floor = (model :: any).PrimaryPart :: BasePart?
	for _, instance in model:GetDescendants() do
		if instance:IsDescendantOf(folder) or not instance:IsA("BasePart") then
			continue
		end
		if instance.Name == "FencePost" then
			candyCane(folder, instance)
		elseif instance.Name == "FenceCap" then
			bulbIndex = garland(folder, instance, bulbIndex)
		elseif instance.Name == "GatePillar" then
			table.insert(pillars, instance)
		end
	end
	for index, pillar in pillars do
		candyCane(folder, pillar)
		wreath(folder, pillar)
		-- cadeaux au pied du pilier, côté intérieur de la base (+Z), vers l'extérieur du portail
		local center = if floor then floor.CFrame.Position else pillar.CFrame.Position
		local side = if pillar.CFrame:PointToObjectSpace(center).X >= 0 then -1 else 1
		local ground = pillar.CFrame * CFrame.new(side * 2.6, -pillar.Size.Y / 2, 2.4)
		giftPile(folder, ground, index)
	end
end

local BUILDERS = {
	workshop = workshop,
}

-- Retire le décor de thème d'une base.
function ThemeDecor.clear(model: Instance)
	local existing = model:FindFirstChild(FOLDER)
	if existing then
		existing:Destroy()
	end
end

-- Pose le décor du thème (ou rien si le thème n'en a pas). Retourne le dossier créé.
function ThemeDecor.apply(model: Instance, decor: string?): Folder?
	ThemeDecor.clear(model)
	local builder = decor and BUILDERS[decor]
	if not builder then
		return nil
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	builder(model, folder)
	folder.Parent = model
	return folder
end

ThemeDecor.Folder = FOLDER

return ThemeDecor
