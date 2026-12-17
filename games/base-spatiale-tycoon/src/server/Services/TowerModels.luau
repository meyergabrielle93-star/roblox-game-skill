--[[
	TowerModels — la tour du QG, construite par code :
	  - la coque toujours présente : sous-sol (centre de recherche) et rez-de-chaussée ;
	  - les niveaux achetés : 1er étage, 2e étage, toit terrasse (objets "floor") ;
	  - les salles achetées sur chaque niveau, les postes de recherche et les machines du sous-sol.

	Toutes les fonctions reçoivent le repère du NIVEAU (`o` déjà monté à la bonne hauteur) :
	y = 0 est le sol du niveau. Coordonnées x / z : celles de la base (voir Items.Layout.Tower).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Items = require(Shared.Items)
local SoftLight = require(Shared.SoftLight)

local TowerModels = {}

export type Helpers = {
	part: (parent: Instance, props: any) -> Part,
	vcyl: (parent: Instance, cf: CFrame, height: number, diameter: number, props: { [string]: any }?) -> Part,
	ball: (parent: Instance, cf: CFrame, diameter: number, props: { [string]: any }?) -> Part,
}

local h: Helpers
function TowerModels.setHelpers(helpers: Helpers)
	h = helpers
end

local M = Enum.Material
local rgb = Color3.fromRGB

local T = Items.Layout.Tower
local HEIGHT = T.levelHeight
local PANEL = rgb(176, 182, 194)
local STEEL = rgb(96, 102, 114)
local DARK = rgb(46, 50, 60)
local FLOOR = rgb(74, 78, 88)
local GLASS = rgb(150, 205, 240)
local WARM = rgb(255, 214, 170)
local SCREEN = rgb(90, 200, 255)

TowerModels.LevelNames = {
	[-1] = "Sous-sol",
	[0] = "Rez-de-chaussée",
	[1] = "1er étage",
	[2] = "2e étage",
	[3] = "Toit terrasse",
}

-- Outils ---------------------------------------------------------------------------------------------

local function pointLight(parent: Instance, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = SoftLight.cap(brightness)
	l.Shadows = false
	l.Parent = parent
end

local function box(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, extra: { [string]: any }?): Part
	local props: { [string]: any } = { Size = size, CFrame = cf, Color = color, Material = material or M.Metal }
	for k, v in extra or {} :: { [string]: any } do
		props[k] = v
	end
	return h.part(parent, props)
end

-- Petit voyant lumineux (néon autorisé : petite surface).
local function led(parent: Instance, cf: CFrame, color: Color3, size: Vector3?)
	return box(parent, size or Vector3.new(0.3, 0.3, 0.1), cf, color, M.Neon, { CanCollide = false })
end

-- Écran plat : cadre sombre + dalle lumineuse (couleur douce, pas de néon géant).
local function screen(parent: Instance, cf: CFrame, w: number, hgt: number, color: Color3?)
	box(parent, Vector3.new(w + 0.3, hgt + 0.3, 0.2), cf, DARK)
	box(parent, Vector3.new(w, hgt, 0.05), cf * CFrame.new(0, 0, -0.13), color or SCREEN, M.Glass, { Transparency = 0.1, CanCollide = false })
end

--[[
	Mur avec ouvertures, le long de l'axe X local de `cf` (pied du mur, au milieu).
	openings : { { x1, x2, y1, y2 } } ; les ouvertures avec y1 > 0 reçoivent une vitre.
]]
local function wall(parent: Instance, cf: CFrame, length: number, height: number, openings: { { number } }, color: Color3)
	local cuts = { -length / 2, length / 2 }
	for _, op in openings do
		table.insert(cuts, op[1])
		table.insert(cuts, op[2])
	end
	table.sort(cuts)
	for i = 1, #cuts - 1 do
		local a, b = cuts[i], cuts[i + 1]
		if b - a < 0.01 then
			continue
		end
		local mid = (a + b) / 2
		local hole = nil
		for _, op in openings do
			if op[1] <= mid and mid <= op[2] then
				hole = op
			end
		end
		local function slab(y1: number, y2: number)
			if y2 - y1 > 0.01 then
				box(parent, Vector3.new(b - a, y2 - y1, T.wall), cf * CFrame.new(mid, (y1 + y2) / 2, 0), color, M.Metal, { Name = "Wall" })
			end
		end
		if hole then
			slab(0, hole[3])
			slab(hole[4], height)
			if hole[3] > 0 then
				box(parent, Vector3.new(b - a, hole[4] - hole[3], 0.2), cf * CFrame.new(mid, (hole[3] + hole[4]) / 2, 0), GLASS, M.Glass, {
					Name = "Window",
					Transparency = 0.5,
					Reflectance = 0.1,
				})
			end
		else
			slab(0, height)
		end
	end
end

-- Fenêtres régulières (une tous les 8 studs) en évitant les zones interdites `avoid` ({ {x1, x2} }).
local function windows(length: number, avoid: { { number } }?): { { number } }
	local list = {}
	local n = math.floor((length - 4) / 8)
	local start = -n * 8 / 2
	for i = 1, n do
		local center = start + (i - 0.5) * 8
		local x1, x2 = center - 2.5, center + 2.5
		local ok = true
		local zones: { { number } } = avoid or {}
		for _, zone in zones do
			if x2 > zone[1] - 1 and x1 < zone[2] + 1 then
				ok = false
			end
		end
		if ok then
			table.insert(list, { x1, x2, 4, 10 })
		end
	end
	return list
end

-- Les 4 murs extérieurs d'un niveau (hauteur `height`). `door` : porte d'entrée dans le mur avant.
local function outerWalls(parent: Instance, o: CFrame, height: number, door: boolean, withWindows: boolean, color: Color3)
	local cx = (T.x1 + T.x2) / 2
	local frontLength = T.x2 - T.x1
	local frontOpenings: { { number } } = {}
	local avoid = {}
	if door then
		local dx = T.door.x - cx
		table.insert(frontOpenings, { dx - T.door.width / 2, dx + T.door.width / 2, 0, T.door.height })
		table.insert(avoid, { dx - T.door.width / 2, dx + T.door.width / 2 })
	end
	if withWindows then
		for _, op in windows(frontLength, avoid) do
			table.insert(frontOpenings, op)
		end
	end
	wall(parent, o * CFrame.new(cx, 0, T.z1 + T.wall / 2), frontLength, height, frontOpenings, color)
	-- mur du fond : la cage d'ascenseur est collée à droite (pas de fenêtre derrière)
	local backAvoid = { { (T.elevator.x - T.elevator.sx / 2) - cx, T.x2 - cx } }
	wall(parent, o * CFrame.new(cx, 0, T.z2 - T.wall / 2), frontLength, height, if withWindows then windows(frontLength, backAvoid) else {}, color)
	local sideLength = (T.z2 - T.z1) - 2 * T.wall
	local cz = (T.z1 + T.z2) / 2
	wall(parent, o * CFrame.new(T.x1 + T.wall / 2, 0, cz) * CFrame.Angles(0, math.pi / 2, 0), sideLength, height, if withWindows then windows(sideLength) else {}, color)
	-- côté droit : la cage d'ascenseur occupe le fond
	local rightAvoid = { { -(T.elevator.z + T.elevator.sz / 2 - cz), -(T.elevator.z - T.elevator.sz / 2 - cz) } }
	wall(parent, o * CFrame.new(T.x2 - T.wall / 2, 0, cz) * CFrame.Angles(0, math.pi / 2, 0), sideLength, height, if withWindows then windows(sideLength, rightAvoid) else {}, color)
end

-- Dalle de plafond (= sol du niveau du dessus), avec plafonniers.
local function ceiling(parent: Instance, o: CFrame, height: number)
	local cx, cz = (T.x1 + T.x2) / 2, (T.z1 + T.z2) / 2
	box(parent, Vector3.new(T.x2 - T.x1, 1, T.z2 - T.z1), o * CFrame.new(cx, height - 0.5, cz), FLOOR, M.DiamondPlate, { Name = "Slab" })
	for _, x in { -22, 2, 26 } do
		for _, z in { 90, 106 } do
			local lamp = box(parent, Vector3.new(1.6, 0.12, 1.6), o * CFrame.new(x, height - 1.06, z), WARM, M.Neon, { CanCollide = false })
			pointLight(lamp, WARM, 22, 0.9)
		end
	end
end

-- Panneau d'ascenseur avec ses boutons « Monter » / « Descendre ».
local function elevatorPanel(parent: Instance, o: CFrame, level: number, canGoUp: boolean, canGoDown: boolean)
	local e = T.elevator
	local panel = box(parent, Vector3.new(1.6, 2.2, 0.3), o * CFrame.new(e.x + e.sx / 2 - 1.4, 4, e.z - e.sz / 2 - 0.25), DARK, M.Metal, { Name = "ElevatorPanel" })
	led(parent, o * CFrame.new(e.x + e.sx / 2 - 1.4, 4.5, e.z - e.sz / 2 - 0.42), rgb(120, 230, 140), Vector3.new(0.5, 0.4, 0.05))
	led(parent, o * CFrame.new(e.x + e.sx / 2 - 1.4, 3.5, e.z - e.sz / 2 - 0.42), rgb(255, 170, 80), Vector3.new(0.5, 0.4, 0.05))
	local function prompt(name: string, action: string, key: Enum.KeyCode)
		local p = Instance.new("ProximityPrompt")
		p.Name = name
		p.ActionText = action
		p.ObjectText = "Ascenseur · " .. TowerModels.LevelNames[level]
		p.KeyboardKeyCode = key
		p.HoldDuration = 0
		p.MaxActivationDistance = 11
		p.RequiresLineOfSight = false
		p:SetAttribute("Level", level)
		p.Parent = panel
	end
	if canGoUp then
		prompt("ElevatorUp", "Monter", Enum.KeyCode.E)
	end
	if canGoDown then
		prompt("ElevatorDown", "Descendre", Enum.KeyCode.F)
	end
	return panel
end

-- Cage d'ascenseur (cabine ouverte vers l'avant) + panneau.
local function elevatorCore(parent: Instance, o: CFrame, level: number, height: number, color: Color3)
	local e = T.elevator
	local x1 = e.x - e.sx / 2
	local z1, z2 = e.z - e.sz / 2, e.z + e.sz / 2
	-- paroi gauche et paroi avant (avec la porte de la cabine)
	box(parent, Vector3.new(T.wall, height, e.sz), o * CFrame.new(x1 + T.wall / 2, height / 2, e.z), STEEL, M.Metal, { Name = "Elevator" })
	wall(parent, o * CFrame.new(e.x, 0, z1 + T.wall / 2), e.sx, height, { { -3, 3, 0, 9 } }, STEEL)
	box(parent, Vector3.new(e.sx - 2, 0.2, e.sz - 2), o * CFrame.new(e.x, 0.1, (z1 + z2) / 2 + 0.5), DARK, M.DiamondPlate)
	-- bandeau de la couleur de la base au-dessus de la porte
	box(parent, Vector3.new(6.4, 0.6, 0.15), o * CFrame.new(e.x, 9.6, z1 - 0.1), color, M.Metal)
	local lamp = box(parent, Vector3.new(1, 0.12, 1), o * CFrame.new(e.x, height - 0.2 - (if level == T.roofLevel then 0 else 1), (z1 + z2) / 2), WARM, M.Neon, { CanCollide = false })
	pointLight(lamp, WARM, 10, 0.8)
	elevatorPanel(parent, o, level, level < T.roofLevel, level > -1)
end

-- Niveaux ----------------------------------------------------------------------------------------------

--[[
	Un niveau de la tour : murs extérieurs (avec fenêtres), dalle du plafond, ascenseur, et une bande
	de la couleur de la base à l'extérieur. `level` 0 = rez-de-chaussée (avec la porte d'entrée).
]]
function TowerModels.buildStory(parent: Instance, o: CFrame, level: number, color: Color3)
	outerWalls(parent, o, HEIGHT, level == 0, true, PANEL)
	ceiling(parent, o, HEIGHT)
	elevatorCore(parent, o, level, HEIGHT - 1, color)
	-- bande extérieure de la couleur de la base, au niveau du plancher
	local cx = (T.x1 + T.x2) / 2
	box(parent, Vector3.new(T.x2 - T.x1 + 0.3, 0.6, 0.15), o * CFrame.new(cx, HEIGHT - 0.6, T.z1 - 0.08), color, M.Metal, { Name = "Trim" })
	-- numéro de l'étage, peint sur la façade
	local sign = box(parent, Vector3.new(5, 2.2, 0.2), o * CFrame.new(T.x1 + 5, HEIGHT - 3, T.z1 - 0.12), DARK, M.Metal, { Name = "LevelSign" })
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0
	gui.Parent = sign
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.TextColor3 = rgb(235, 240, 250)
	label.Text = if level == 0 then "QG" else tostring(level)
	label.Parent = gui
end

-- Coque toujours présente : sol du rez-de-chaussée, rez-de-chaussée, et sous-sol.
function TowerModels.buildShell(parent: Instance, o: CFrame, color: Color3)
	local cx, cz = (T.x1 + T.x2) / 2, (T.z1 + T.z2) / 2
	box(parent, Vector3.new(T.x2 - T.x1, 1, T.z2 - T.z1), o * CFrame.new(cx, -0.5, cz), FLOOR, M.DiamondPlate, { Name = "TowerFloor" })
	-- tapis d'accueil devant la porte
	box(parent, Vector3.new(T.door.width, 0.06, 5), o * CFrame.new(T.door.x, 0.03, T.z1 + 3.5), color, M.Fabric, { CanCollide = false })
	TowerModels.buildStory(parent, o, 0, color)
	TowerModels.buildBasement(parent, o * CFrame.new(0, Items.levelY(-1), 0), color)
end

-- Sous-sol : murs de béton, tuyaux au plafond, néons de service. Le sol de la planète est au-dessus.
function TowerModels.buildBasement(parent: Instance, o: CFrame, color: Color3)
	local cx, cz = (T.x1 + T.x2) / 2, (T.z1 + T.z2) / 2
	local height = -T.basementY - 6 -- jusqu'à 1 stud sous le sol de la planète
	box(parent, Vector3.new(T.x2 - T.x1, 1, T.z2 - T.z1), o * CFrame.new(cx, -0.5, cz), rgb(96, 98, 104), M.Concrete, { Name = "BasementFloor" })
	outerWalls(parent, o, height, false, false, rgb(128, 130, 136))
	box(parent, Vector3.new(T.x2 - T.x1, 1, T.z2 - T.z1), o * CFrame.new(cx, height + 0.5, cz), rgb(80, 82, 88), M.Concrete, { Name = "BasementCeiling" })
	-- tuyaux le long du plafond
	for i, z in { 84, 96, 112 } do
		h.part(parent, {
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(T.x2 - T.x1 - 2, 0.8, 0.8),
			CFrame = o * CFrame.new(cx, height - 0.9, z),
			Color = if i == 2 then color else STEEL,
			Material = M.Metal,
		})
	end
	-- néons de service
	for _, x in { -28, -6, 16, 40 } do
		for _, z in { 88, 104 } do
			local lamp = box(parent, Vector3.new(4, 0.15, 0.5), o * CFrame.new(x, height - 0.1, z), rgb(210, 235, 255), M.Neon, { CanCollide = false })
			pointLight(lamp, rgb(200, 230, 255), 20, 0.9)
		end
	end
	-- marquage au sol du laboratoire
	box(parent, Vector3.new(44, 0.05, 30), o * CFrame.new(14, 0.03, 98.5), rgb(210, 214, 222), M.SmoothPlastic, { CanCollide = false })
	box(parent, Vector3.new(44.6, 0.04, 30.6), o * CFrame.new(14, 0.02, 98.5), color, M.SmoothPlastic, { CanCollide = false })
	elevatorCore(parent, o, -1, height, color)
	TowerModels.buildLabDecor(parent, o, height)
end

--[[
	Décor du laboratoire souterrain (style de la maquette validée) :
	  - trois cuves vertes contre le mur du fond, un spécimen en silhouette qui flotte
	    (attribut Float, animé côté client) et des bulles qui montent ;
	  - une table holographique avec une double hélice d'ADN qui tourne (attribut Spin) ;
	  - des bandes lumineuses cyan le long des murs, des câbles qui pendent du plafond,
	    des caisses médicales. Lumières douces, jamais éblouissantes.
	Tout reste hors des allées, des postes de travail et des boutons d'achat.
]]
TowerModels.LabTanks = { { x = 28, z = 112 }, { x = 34, z = 112 }, { x = 40, z = 112 } }
TowerModels.LabHolo = { x = 38, z = 93 }
local TANK_GREEN = rgb(70, 210, 120)
local NAVY = rgb(30, 44, 78)
local LAB_CYAN = rgb(56, 232, 255)

local function specimenTank(parent: Instance, o: CFrame, x: number, z: number, index: number)
	local tank = Instance.new("Model")
	tank.Name = "SpecimenTank"
	local base = o * CFrame.new(x, 0, z)
	h.vcyl(tank, base * CFrame.new(0, 0.6, 0), 1.2, 5.4, { Name = "TankBase", Color = NAVY, Material = M.Metal })
	h.vcyl(tank, base * CFrame.new(0, 1.3, 0), 0.2, 5.6, { Color = LAB_CYAN, Material = M.Neon, Transparency = 0.4, CanCollide = false })
	h.vcyl(tank, base * CFrame.new(0, 5.6, 0), 8.4, 4.6, { Name = "TankGlass", Color = rgb(170, 235, 200), Material = M.Glass, Transparency = 0.55, CanCollide = true })
	local liquid = h.vcyl(tank, base * CFrame.new(0, 5.2, 0), 7.4, 4.2, {
		Name = "TankLiquid",
		Color = TANK_GREEN,
		Material = M.SmoothPlastic,
		Transparency = 0.55,
		CanCollide = false,
		CastShadow = false,
	})
	h.vcyl(tank, base * CFrame.new(0, 10.3, 0), 1, 5.2, { Name = "TankCap", Color = NAVY, Material = M.Metal })
	-- tuyaux vers le plafond
	for _, dx in { -1.2, 1.2 } do
		h.vcyl(tank, base * CFrame.new(dx, 11.9, 0), 2.2, 0.5, { Color = STEEL, Material = M.Metal })
	end
	-- lueur verte douce
	local light = Instance.new("PointLight")
	light.Color = TANK_GREEN
	light.Range = 12
	light.Brightness = 0.8
	light.Shadows = false
	light.Parent = liquid
	-- bulles qui montent dans la cuve
	local bubbles = Instance.new("ParticleEmitter")
	bubbles.Name = "Bubbles"
	bubbles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	bubbles.Rate = 6
	bubbles.Lifetime = NumberRange.new(1.5, 2.6)
	bubbles.Speed = NumberRange.new(2, 3.5)
	bubbles.EmissionDirection = Enum.NormalId.Top
	bubbles.SpreadAngle = Vector2.new(8, 8)
	bubbles.Size = NumberSequence.new(0.18)
	bubbles.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) })
	bubbles.Color = ColorSequence.new(rgb(210, 255, 225))
	bubbles.LightEmission = 0.4
	bubbles.Parent = liquid
	-- spécimen en silhouette (forme vague : corps, tête, bras)
	local specimen = Instance.new("Model")
	specimen.Name = "Specimen"
	specimen:SetAttribute("Float", true)
	local dark = rgb(22, 52, 38)
	local turn = base * CFrame.new(0, 0, 0) * CFrame.Angles(0, math.rad(index * 50), 0)
	local body = h.part(specimen, { Shape = Enum.PartType.Ball, Size = Vector3.new(1.6, 1.6, 1.6), CFrame = turn * CFrame.new(0, 4.6, 0), Color = dark, Material = M.SmoothPlastic, Transparency = 0.15, CanCollide = false })
	h.part(specimen, { Size = Vector3.new(1.2, 2.4, 0.9), CFrame = turn * CFrame.new(0, 5.6, 0), Color = dark, Material = M.SmoothPlastic, Transparency = 0.15, CanCollide = false })
	h.part(specimen, { Shape = Enum.PartType.Ball, Size = Vector3.new(1.5, 1.5, 1.5), CFrame = turn * CFrame.new(0, 7.4, 0), Color = dark, Material = M.SmoothPlastic, Transparency = 0.15, CanCollide = false })
	for _, side in { -1, 1 } do
		h.part(specimen, { Size = Vector3.new(0.35, 2, 0.35), CFrame = turn * CFrame.new(side * 0.9, 5.8, 0) * CFrame.Angles(0, 0, side * 0.5), Color = dark, Material = M.SmoothPlastic, Transparency = 0.15, CanCollide = false })
		h.part(specimen, { Size = Vector3.new(0.35, 1.8, 0.35), CFrame = turn * CFrame.new(side * 0.4, 3.6, 0) * CFrame.Angles(0, 0, side * 0.15), Color = dark, Material = M.SmoothPlastic, Transparency = 0.15, CanCollide = false })
	end
	specimen.PrimaryPart = body
	specimen.Parent = tank
	tank.Parent = parent
	return tank
end

-- Double hélice d'ADN en hologramme au-dessus d'une table ronde.
local function holoTable(parent: Instance, o: CFrame, x: number, z: number)
	local base = o * CFrame.new(x, 0, z)
	h.vcyl(parent, base * CFrame.new(0, 1.1, 0), 2.2, 1.6, { Color = NAVY, Material = M.Metal })
	h.vcyl(parent, base * CFrame.new(0, 2.35, 0), 0.3, 4.6, { Name = "HoloTable", Color = rgb(236, 239, 243), Material = M.SmoothPlastic })
	h.vcyl(parent, base * CFrame.new(0, 2.52, 0), 0.05, 3.6, { Color = LAB_CYAN, Material = M.Neon, Transparency = 0.5, CanCollide = false })
	local helix = Instance.new("Model")
	helix.Name = "HoloHelix"
	helix:SetAttribute("Spin", 0.6) -- vitesse de rotation (radians par seconde)
	local first: BasePart? = nil
	for i = 0, 11 do
		local y = 3.2 + i * 0.42
		local angle = i * 0.62
		for strand = 0, 1 do
			local a = angle + strand * math.pi
			local ball = h.ball(helix, base * CFrame.new(math.cos(a) * 1, y, math.sin(a) * 1), 0.32, {
				Color = if strand == 0 then LAB_CYAN else rgb(120, 255, 190),
				Material = M.Neon,
				Transparency = 0.3,
				CanCollide = false,
				CastShadow = false,
			})
			first = first or ball
		end
		if i % 2 == 0 then
			h.part(helix, {
				Size = Vector3.new(2, 0.08, 0.08),
				CFrame = base * CFrame.new(0, y, 0) * CFrame.Angles(0, -angle, 0),
				Color = LAB_CYAN,
				Material = M.Neon,
				Transparency = 0.55,
				CanCollide = false,
				CastShadow = false,
			})
		end
	end
	helix.WorldPivot = base * CFrame.new(0, 5.5, 0)
	helix.Parent = parent
	if first then
		local glow = Instance.new("PointLight")
		glow.Color = LAB_CYAN
		glow.Range = 10
		glow.Brightness = 0.6
		glow.Shadows = false
		glow.Parent = first
	end
end

function TowerModels.buildLabDecor(parent: Instance, o: CFrame, height: number)
	for index, spot in TowerModels.LabTanks do
		specimenTank(parent, o, spot.x, spot.z, index)
	end
	holoTable(parent, o, TowerModels.LabHolo.x, TowerModels.LabHolo.z)
	-- bandes lumineuses cyan le long des murs (néon voilé)
	local inset = T.wall + 0.06
	for _, spec in {
		{ size = Vector3.new(T.x2 - T.x1 - 2 * inset, 0.12, 0.06), cf = CFrame.new((T.x1 + T.x2) / 2, 3.2, T.z2 - inset) },
		{ size = Vector3.new(0.06, 0.12, T.z2 - T.z1 - 2 * inset), cf = CFrame.new(T.x1 + inset, 3.2, (T.z1 + T.z2) / 2) },
		{ size = Vector3.new(T.x2 - T.x1 - 2 * inset, 0.12, 0.06), cf = CFrame.new((T.x1 + T.x2) / 2, 3.2, T.z1 + inset) },
	} do
		box(parent, spec.size, o * spec.cf, LAB_CYAN, M.Neon, { Name = "WallStrip", Transparency = 0.45, CanCollide = false, CastShadow = false })
	end
	-- câbles qui pendent du plafond (au-dessus de l'allée de droite)
	for i, x in { 27, 31, 36, 42, 46 } do
		local length = 2 + (i % 3) * 1.1
		h.vcyl(parent, o * CFrame.new(x, height - length / 2, 100 + (i % 2) * 3), length, 0.22, { Name = "HangingCable", Color = DARK, Material = M.SmoothPlastic, CanCollide = false })
	end
	-- caisses médicales près des cuves
	for i, spot in { { 45.5, 112.5 }, { 45.5, 109.3 } } do
		local crate = box(parent, Vector3.new(2.6, 1.8, 2.6), o * CFrame.new(spot[1], 0.9, spot[2]) * CFrame.Angles(0, math.rad(i * 12), 0), rgb(236, 239, 243), M.SmoothPlastic, { Name = "MedCrate" })
		box(parent, Vector3.new(1.2, 0.35, 0.04), crate.CFrame * CFrame.new(0, 0.1, -1.32), rgb(220, 60, 60), M.SmoothPlastic, { CanCollide = false })
		box(parent, Vector3.new(0.35, 1.2, 0.04), crate.CFrame * CFrame.new(0, 0.1, -1.32), rgb(220, 60, 60), M.SmoothPlastic, { CanCollide = false })
	end
end

-- Toit terrasse : platelage, garde-corps, barrière d'énergie (on ne saute pas hors de la base),
-- et l'édicule de l'ascenseur.
function TowerModels.buildRoof(parent: Instance, o: CFrame, color: Color3)
	local cx, cz = (T.x1 + T.x2) / 2, (T.z1 + T.z2) / 2
	local deck = box(parent, Vector3.new(T.x2 - T.x1 - 2, 0.15, T.z2 - T.z1 - 2), o * CFrame.new(cx, 0.075, cz), rgb(120, 110, 100), M.WoodPlanks, { Name = "Deck" })
	-- muret + garde-corps sur les 4 côtés
	local function edge(x: number, z: number, sx: number, sz: number)
		box(parent, Vector3.new(sx, 1.2, sz), o * CFrame.new(x, 0.6, z), PANEL, M.Metal, { Name = "Parapet" })
		box(parent, Vector3.new(math.max(sx, 0.3), 0.2, math.max(sz, 0.3)), o * CFrame.new(x, 3, z), STEEL, M.Metal)
	end
	edge(cx, T.z1 + 0.5, T.x2 - T.x1, 1)
	edge(cx, T.z2 - 0.5, T.x2 - T.x1, 1)
	edge(T.x1 + 0.5, cz, 1, T.z2 - T.z1)
	edge(T.x2 - 0.5, cz, 1, T.z2 - T.z1)
	for x = T.x1 + 2, T.x2 - 2, 8 do
		box(parent, Vector3.new(0.25, 2, 0.25), o * CFrame.new(x, 2, T.z1 + 0.5), STEEL)
	end
	-- barrière d'énergie sur les côtés et le fond (le côté base reste ouvert)
	local function field(x: number, z: number, sx: number, sz: number)
		local f = box(parent, Vector3.new(sx, 20, sz), o * CFrame.new(x, 11, z), color, M.ForceField, {
			Name = "RoofField",
			Transparency = 0.9,
			CastShadow = false,
		})
		f.CanQuery = false
		f.CanTouch = false
	end
	field(cx, T.z2 - 0.5, T.x2 - T.x1, 1)
	field(T.x1 + 0.5, cz, 1, T.z2 - T.z1)
	field(T.x2 - 0.5, cz, 1, T.z2 - T.z1)
	-- lampadaires aux coins
	for _, corner in { { T.x1 + 3, T.z1 + 3 }, { T.x1 + 3, T.z2 - 3 }, { T.x2 - 12, T.z1 + 3 } } do
		h.vcyl(parent, o * CFrame.new(corner[1], 2.6, corner[2]), 5, 0.3, { Color = DARK, Material = M.Metal })
		local bulb = box(parent, Vector3.new(0.7, 0.4, 0.7), o * CFrame.new(corner[1], 5.2, corner[2]), WARM, M.Neon, { CanCollide = false })
		pointLight(bulb, WARM, 16, 1)
	end
	-- édicule de l'ascenseur
	local e = T.elevator
	elevatorCore(parent, o, T.roofLevel, 10, color)
	box(parent, Vector3.new(e.sx + 0.6, 0.6, e.sz + 0.6), o * CFrame.new(e.x, 10.3, e.z), DARK, M.Metal)
	box(parent, Vector3.new(T.wall, 10, e.sz), o * CFrame.new(e.x + e.sx / 2 - T.wall / 2, 5, e.z), STEEL)
	box(parent, Vector3.new(e.sx, 10, T.wall), o * CFrame.new(e.x, 5, e.z + e.sz / 2 - T.wall / 2), STEEL)
	return deck
end

-- Salles des étages -------------------------------------------------------------------------------------
-- Chaque salle occupe 14 x 14 studs centrés sur (item.x, item.z), hauteur libre : 12 studs.

local recipes: { [string]: (model: Model, o: CFrame, item: Items.Item, color: Color3) -> () } = {}

-- Sol de la salle (tapis + liseré) ; renvoie le repère du centre de la salle.
local function roomBase(model: Model, o: CFrame, item: Items.Item, color: Color3, carpet: Color3?): CFrame
	local c = o * CFrame.new(item.x, 0, item.z)
	local base = box(model, Vector3.new(item.footprint.x - 0.4, 0.1, item.footprint.z - 0.4), c * CFrame.new(0, 0.05, 0), carpet or rgb(64, 70, 84), M.Fabric, { Name = "Base" })
	model.PrimaryPart = base
	for _, side in { -1, 1 } do
		box(model, Vector3.new(item.footprint.x, 0.12, 0.3), c * CFrame.new(0, 0.06, side * (item.footprint.z / 2 - 0.15)), color, M.Metal, { CanCollide = false })
		box(model, Vector3.new(0.3, 0.12, item.footprint.z), c * CFrame.new(side * (item.footprint.x / 2 - 0.15), 0.06, 0), color, M.Metal, { CanCollide = false })
	end
	return c
end

local function chair(model: Model, cf: CFrame)
	box(model, Vector3.new(1.1, 0.2, 1.1), cf * CFrame.new(0, 1.1, 0), DARK)
	box(model, Vector3.new(1.1, 1.2, 0.2), cf * CFrame.new(0, 1.8, 0.5), DARK)
	h.vcyl(model, cf * CFrame.new(0, 0.55, 0), 1, 0.25, { Color = STEEL, Material = M.Metal })
end

local function desk(model: Model, cf: CFrame, w: number)
	box(model, Vector3.new(w, 0.25, 1.6), cf * CFrame.new(0, 2.4, 0), rgb(200, 204, 212))
	for _, side in { -1, 1 } do
		box(model, Vector3.new(0.25, 2.3, 1.4), cf * CFrame.new(side * (w / 2 - 0.3), 1.15, 0), STEEL)
	end
end

function recipes.control_room(model, o, item, color)
	local c = roomBase(model, o, item, color)
	screen(model, c * CFrame.new(0, 6.5, 6.4) * CFrame.Angles(0, math.pi, 0), 11, 5)
	for i, x in { -4.5, 0, 4.5 } do
		local cf = c * CFrame.new(x, 0, 1 - math.abs(x) * 0.25) * CFrame.Angles(0, math.rad(-x * 5), 0)
		desk(model, cf, 3.6)
		screen(model, cf * CFrame.new(0, 3.6, 0.5) * CFrame.Angles(math.rad(-10), math.pi, 0), 2.8, 1.5, if i == 2 then color else nil)
		chair(model, cf * CFrame.new(0, 0, -1.8))
	end
end

function recipes.infirmary(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(190, 200, 205))
	for _, x in { -4, 0.5 } do
		local bed = c * CFrame.new(x, 0, 2.5)
		box(model, Vector3.new(2.6, 1.4, 5.4), bed * CFrame.new(0, 0.9, 0), rgb(215, 220, 228))
		box(model, Vector3.new(2.4, 0.4, 5), bed * CFrame.new(0, 1.8, 0), rgb(235, 240, 245), M.Fabric)
		box(model, Vector3.new(1.8, 0.4, 1.1), bed * CFrame.new(0, 2.2, 2), rgb(250, 250, 252), M.Fabric)
		screen(model, bed * CFrame.new(0, 4.4, 3.5) * CFrame.Angles(0, math.pi, 0), 1.6, 1, rgb(120, 255, 170))
	end
	-- arche de scanner médical
	local arch = c * CFrame.new(4.6, 0, -2.5)
	for _, dz in { -1.6, 1.6 } do
		box(model, Vector3.new(0.6, 5, 0.6), arch * CFrame.new(0, 2.5, dz), PANEL)
	end
	box(model, Vector3.new(0.8, 0.6, 3.8), arch * CFrame.new(0, 5.2, 0), PANEL)
	box(model, Vector3.new(0.2, 4.4, 2.8), arch * CFrame.new(0, 2.6, 0), rgb(120, 255, 170), M.Neon, { Name = "Laser", Transparency = 0.7, CanCollide = false })
	-- croix de l'infirmerie
	local cross = c * CFrame.new(-6.7, 6, -3)
	box(model, Vector3.new(0.2, 2.4, 0.8), cross, rgb(220, 50, 60), M.SmoothPlastic)
	box(model, Vector3.new(0.2, 0.8, 2.4), cross, rgb(220, 50, 60), M.SmoothPlastic)
end

local function serverRack(model: Model, cf: CFrame, color: Color3, height: number)
	box(model, Vector3.new(1.8, height, 1.4), cf * CFrame.new(0, height / 2, 0), rgb(34, 38, 46))
	for row = 1, math.floor(height / 0.9) - 1 do
		led(model, cf * CFrame.new(-0.5, row * 0.9, -0.72), if row % 3 == 0 then color else rgb(90, 220, 140), Vector3.new(0.25, 0.12, 0.05))
		led(model, cf * CFrame.new(0.3, row * 0.9, -0.72), rgb(90, 180, 255), Vector3.new(0.6, 0.08, 0.05))
	end
end

function recipes.server_room(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(40, 44, 54))
	for _, z in { -3.5, 1, 5.5 } do
		for _, x in { -5, -3, -1, 1, 3, 5 } do
			serverRack(model, c * CFrame.new(x, 0, z), color, 6.3)
		end
	end
	-- goulotte de câbles au-dessus des baies
	box(model, Vector3.new(12, 0.4, 0.8), c * CFrame.new(0, 7.2, 1), STEEL)
end

function recipes.cafeteria(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(150, 120, 95))
	for _, pos in { { -3.5, -2 }, { 3, -2 }, { -3.5, 3 }, { 3, 3 } } do
		local t = c * CFrame.new(pos[1], 0, pos[2])
		h.vcyl(model, t * CFrame.new(0, 2.3, 0), 0.25, 3, { Color = rgb(225, 225, 230), Material = M.Metal })
		h.vcyl(model, t * CFrame.new(0, 1.1, 0), 2.2, 0.4, { Color = STEEL, Material = M.Metal })
		for _, angle in { 0, 120, 240 } do
			local seat = t * CFrame.Angles(0, math.rad(angle), 0) * CFrame.new(0, 0, 2.1)
			h.vcyl(model, seat * CFrame.new(0, 0.7, 0), 1.4, 1, { Color = color, Material = M.Metal })
		end
	end
	-- comptoir et distributeurs
	box(model, Vector3.new(12, 2.6, 1.4), c * CFrame.new(0, 1.3, 6.2), rgb(200, 204, 212))
	for _, x in { -4, 0, 4 } do
		box(model, Vector3.new(2.4, 3.2, 1), c * CFrame.new(x, 4.2, 6.5), PANEL)
		led(model, c * CFrame.new(x, 4.6, 5.97), WARM, Vector3.new(1.6, 1, 0.05))
	end
end

function recipes.offices(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(70, 80, 100))
	for _, x in { -3.6, 3.6 } do
		for _, z in { -2.5, 3.5 } do
			local cf = c * CFrame.new(x, 0, z)
			desk(model, cf, 3.4)
			screen(model, cf * CFrame.new(0, 3.5, 0.4) * CFrame.Angles(0, math.pi, 0), 1.9, 1.1)
			chair(model, cf * CFrame.new(0, 0, -1.6))
			-- cloison
			box(model, Vector3.new(3.6, 2.2, 0.2), cf * CFrame.new(0, 1.1, 1.3), rgb(150, 160, 178), M.Fabric)
		end
	end
	for _, x in { -6, 6 } do
		h.vcyl(model, c * CFrame.new(x, 0.5, -6), 1, 1.2, { Color = rgb(190, 190, 195), Material = M.Concrete })
		h.ball(model, c * CFrame.new(x, 1.7, -6), 1.8, { Color = rgb(70, 140, 80), Material = M.Grass })
	end
end

function recipes.simulation(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(30, 34, 44))
	for _, x in { -3.5, 3.5 } do
		local pod = c * CFrame.new(x, 0, 1)
		h.vcyl(model, pod * CFrame.new(0, 0.6, 0), 1.2, 4, { Color = STEEL, Material = M.Metal })
		h.ball(model, pod * CFrame.new(0, 3.4, 0), 4.6, { Color = PANEL, Material = M.Metal })
		h.ball(model, pod * CFrame.new(0, 3.6, -1.2), 2.8, { Color = rgb(40, 60, 90), Material = M.Glass, Reflectance = 0.3 })
		box(model, Vector3.new(1.6, 0.3, 0.3), pod * CFrame.new(0, 3.4, -2.3), color, M.Metal)
	end
	screen(model, c * CFrame.new(0, 6, 6.4) * CFrame.Angles(0, math.pi, 0), 9, 4, rgb(255, 160, 90))
end

function recipes.command_center(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(36, 42, 58))
	-- table holographique ronde
	h.vcyl(model, c * CFrame.new(0, 1.3, 0), 2.6, 5, { Color = DARK, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(0, 2.65, 0), 0.15, 4.6, { Color = SCREEN, Material = M.Glass, Transparency = 0.2 })
	local holo = h.ball(model, c * CFrame.new(0, 5, 0), 3, { Name = "Hologram", Color = SCREEN, Material = M.ForceField, CanCollide = false, CastShadow = false })
	pointLight(holo, SCREEN, 12, 0.9)
	for _, angle in { 45, 135, 225, 315 } do
		chair(model, c * CFrame.Angles(0, math.rad(angle), 0) * CFrame.new(0, 0, 3.8) * CFrame.Angles(0, math.pi, 0))
	end
	screen(model, c * CFrame.new(-6.4, 6, 0) * CFrame.Angles(0, math.pi / 2, 0), 9, 4.5, color)
	screen(model, c * CFrame.new(6.4, 6, 0) * CFrame.Angles(0, -math.pi / 2, 0), 9, 4.5)
end

function recipes.dormitory(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(80, 72, 96))
	for _, x in { -4.5, 0, 4.5 } do
		local bunk = c * CFrame.new(x, 0, 2.6)
		for _, y in { 1.1, 4.4 } do
			box(model, Vector3.new(2.6, 0.4, 5.6), bunk * CFrame.new(0, y, 0), STEEL)
			box(model, Vector3.new(2.4, 0.4, 5.2), bunk * CFrame.new(0, y + 0.4, 0), color, M.Fabric)
			box(model, Vector3.new(1.6, 0.35, 1), bunk * CFrame.new(0, y + 0.75, 2), rgb(240, 240, 245), M.Fabric)
		end
		for _, dz in { -2.7, 2.7 } do
			box(model, Vector3.new(0.3, 5.8, 0.3), bunk * CFrame.new(1.2, 2.9, dz), STEEL)
			box(model, Vector3.new(0.3, 5.8, 0.3), bunk * CFrame.new(-1.2, 2.9, dz), STEEL)
		end
	end
	for _, x in { -5, -3, -1, 1, 3, 5 } do
		box(model, Vector3.new(1.8, 5, 1), c * CFrame.new(x, 2.5, -6.2), rgb(120, 130, 150))
		led(model, c * CFrame.new(x + 0.5, 3, -5.68), color, Vector3.new(0.15, 0.6, 0.05))
	end
end

function recipes.drone_factory(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(56, 60, 70))
	-- tapis d'assemblage
	box(model, Vector3.new(12, 1.4, 2.4), c * CFrame.new(0, 0.7, 1), DARK)
	box(model, Vector3.new(12, 0.1, 2), c * CFrame.new(0, 1.45, 1), rgb(40, 42, 48), M.Fabric)
	for _, x in { -4, 0, 4 } do
		local d = c * CFrame.new(x, 1.8, 1)
		box(model, Vector3.new(1.2, 0.5, 1.2), d, PANEL)
		led(model, d * CFrame.new(0, 0, -0.62), color, Vector3.new(0.3, 0.2, 0.05))
	end
	-- bras robotisés
	for _, x in { -3, 3 } do
		local base = c * CFrame.new(x, 0, 4.5)
		h.vcyl(model, base * CFrame.new(0, 0.5, 0), 1, 1.6, { Color = rgb(230, 170, 40), Material = M.Metal })
		box(model, Vector3.new(0.6, 4, 0.6), base * CFrame.new(0, 2.8, -0.6) * CFrame.Angles(math.rad(-20), 0, 0), rgb(230, 170, 40))
		box(model, Vector3.new(0.5, 0.5, 3), base * CFrame.new(0, 4.6, -2.4) * CFrame.Angles(math.rad(25), 0, 0), rgb(230, 170, 40))
		box(model, Vector3.new(0.4, 0.8, 0.4), base * CFrame.new(0, 3.6, -3.6), DARK)
	end
	-- caisses de drones finis
	for _, x in { -5, -3.2 } do
		box(model, Vector3.new(1.7, 1.7, 1.7), c * CFrame.new(x, 0.85, -4.8), rgb(96, 108, 84))
	end
end

function recipes.orbital_refinery(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(50, 46, 44))
	for _, x in { -4, 0, 4 } do
		local tank = c * CFrame.new(x, 0, 3)
		h.vcyl(model, tank * CFrame.new(0, 3.5, 0), 7, 3, { Color = PANEL, Material = M.Metal })
		h.vcyl(model, tank * CFrame.new(0, 7.1, 0), 0.3, 3.3, { Color = STEEL, Material = M.Metal })
		box(model, Vector3.new(0.4, 2.5, 0.1), tank * CFrame.new(0, 3.5, -1.52), rgb(255, 150, 60), M.Neon, { CanCollide = false })
	end
	-- tuyaux entre les cuves
	h.part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(10, 0.6, 0.6), CFrame = c * CFrame.new(0, 6, 3), Color = STEEL, Material = M.Metal })
	-- creuset avec un cristal rare
	h.vcyl(model, c * CFrame.new(0, 0.8, -3.5), 1.6, 3.4, { Color = DARK, Material = M.Metal })
	local crystal = box(model, Vector3.new(0.9, 2.2, 0.9), c * CFrame.new(0, 2.6, -3.5) * CFrame.Angles(0.2, 0.6, 0.1), color, M.Glass, { Transparency = 0.15, CanCollide = false })
	pointLight(crystal, color, 10, 1)
end

function recipes.space_bank(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(60, 50, 40))
	-- porte de coffre ronde
	local door = c * CFrame.new(0, 4, 6.4)
	h.part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.8, 7, 7), CFrame = door * CFrame.Angles(0, math.pi / 2, 0), Color = rgb(170, 175, 185), Material = M.Metal })
	h.part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 2.4, 2.4), CFrame = door * CFrame.new(0, 0, -0.5) * CFrame.Angles(0, math.pi / 2, 0), Color = rgb(200, 170, 80), Material = M.Metal })
	for _, angle in { 0, 60, 120 } do
		box(model, Vector3.new(4.4, 0.3, 0.3), door * CFrame.new(0, 0, -1) * CFrame.Angles(0, 0, math.rad(angle)), rgb(200, 170, 80))
	end
	-- guichets
	for _, x in { -4, 4 } do
		box(model, Vector3.new(3.4, 2.4, 1.2), c * CFrame.new(x, 1.2, -1), rgb(120, 90, 60), M.WoodPlanks)
		box(model, Vector3.new(3.4, 1.8, 0.15), c * CFrame.new(x, 3.3, -1), GLASS, M.Glass, { Transparency = 0.5 })
	end
	-- piles de lingots
	for _, pos in { { -5, 3 }, { 5, 3.5 } } do
		for layer = 0, 2 do
			box(model, Vector3.new(1.8 - layer * 0.4, 0.4, 0.9), c * CFrame.new(pos[1], 0.3 + layer * 0.4, pos[2]), rgb(230, 185, 60), M.Metal)
		end
	end
end

function recipes.hyperspace_room(model, o, item, color)
	local c = roomBase(model, o, item, rgb(20, 22, 32), rgb(20, 22, 32))
	local ring = c * CFrame.new(0, 5.6, 1.5)
	local segments = 20
	for i = 1, segments do
		local angle = (i / segments) * math.pi * 2
		box(model, Vector3.new(1.9, 0.9, 1.2), ring * CFrame.Angles(0, 0, angle) * CFrame.new(0, 4.6, 0), STEEL)
		if i % 4 == 0 then
			led(model, ring * CFrame.Angles(0, 0, angle) * CFrame.new(0, 4.1, -0.62), color, Vector3.new(0.5, 0.3, 0.05))
		end
	end
	local portal = h.part(model, {
		Name = "Hologram",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 8.4, 8.4),
		CFrame = ring * CFrame.Angles(0, math.pi / 2, 0),
		Color = rgb(150, 120, 255),
		Material = M.ForceField,
		CanCollide = false,
		CastShadow = false,
	})
	pointLight(portal, rgb(150, 120, 255), 16, 1.2)
	box(model, Vector3.new(4, 0.6, 2), c * CFrame.new(0, 0.3, 1.5), STEEL)
	box(model, Vector3.new(2, 2.4, 1), c * CFrame.new(-5.5, 1.2, -5), DARK)
	screen(model, c * CFrame.new(-5.5, 2.6, -5.5) * CFrame.Angles(math.rad(-30), 0, 0), 1.6, 0.9, rgb(170, 140, 255))
end

-- Toit : radar orbital
function recipes.radar(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(70, 74, 84))
	h.vcyl(model, c * CFrame.new(0, 1, 0), 2, 6, { Color = STEEL, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(0, 4, 0), 4, 1.6, { Color = PANEL, Material = M.Metal })
	local dishCf = c * CFrame.new(0, 7.8, 0) * CFrame.Angles(math.rad(-35), math.rad(30), 0)
	h.part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 10, 10), CFrame = dishCf * CFrame.Angles(0, math.pi / 2, 0), Color = rgb(225, 228, 234), Material = M.Metal })
	h.part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 0.3, 0.3), CFrame = dishCf * CFrame.new(0, 0, -2) * CFrame.Angles(0, math.pi / 2, 0), Color = STEEL, Material = M.Metal })
	local tip = h.ball(model, dishCf * CFrame.new(0, 0, -4.1), 0.6, { Color = color, Material = M.Neon, CanCollide = false })
	pointLight(tip, color, 10, 1)
end

-- Sous-sol ------------------------------------------------------------------------------------------------

-- Poste de travail d'un scientifique (bureau + écran) ; `pos` = place du scientifique.
function TowerModels.workstation(parent: Instance, o: CFrame, pos: { x: number, z: number }, color: Color3)
	local cf = o * CFrame.new(pos.x, 0, pos.z)
	local deskPart = box(parent, Vector3.new(2.8, 0.25, 1.4), cf * CFrame.new(0, 2.3, 1.4), rgb(215, 220, 228))
	deskPart.Name = "Workstation"
	for _, side in { -1, 1 } do
		box(parent, Vector3.new(0.2, 2.2, 1.2), cf * CFrame.new(side * 1.2, 1.1, 1.4), STEEL)
	end
	screen(parent, cf * CFrame.new(0, 3.4, 1.9) * CFrame.Angles(math.rad(10), math.pi, 0), 2, 1.1)
	box(parent, Vector3.new(1.2, 0.08, 0.5), cf * CFrame.new(0, 2.47, 1.1), DARK)
	-- petite lampe de la couleur de la base
	led(parent, cf * CFrame.new(1.1, 2.6, 1.8), color, Vector3.new(0.2, 0.3, 0.2))
	return deskPart
end

function recipes.labslot(model, o, item, color)
	local pos = Items.Layout.Lab.slots[item.slot :: number]
	model.PrimaryPart = TowerModels.workstation(model, o, pos, color)
	-- tapis du poste
	box(model, Vector3.new(3, 0.05, 3.4), o * CFrame.new(pos.x, 0.06, pos.z + 0.6), color, M.Fabric, { CanCollide = false })
end

function recipes.supercomputer(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(30, 34, 42))
	for _, x in { -4.5, 0, 4.5 } do
		for _, z in { -7.5, -5.5, -3.5, -1.5, 0.5, 2.5, 4.5, 6.5 } do
			serverRack(model, c * CFrame.new(x, 0, z) * CFrame.Angles(0, if x < 0 then -math.pi / 2 else math.pi / 2, 0), color, 7.2)
		end
	end
	for _, x in { -2.25, 2.25 } do
		h.part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(18, 0.5, 0.5), CFrame = c * CFrame.new(x, 8, 0) * CFrame.Angles(0, math.pi / 2, 0), Color = color, Material = M.Metal })
	end
end

function recipes.quantum(model, o, item, color)
	local c = roomBase(model, o, item, color, rgb(24, 26, 36))
	-- cryostat : « lustre » doré dans une cuve de verre
	local core = c * CFrame.new(0, 0, 1.5)
	h.vcyl(model, core * CFrame.new(0, 0.5, 0), 1, 6, { Color = STEEL, Material = M.Metal })
	h.vcyl(model, core * CFrame.new(0, 5, 0), 8, 5.4, { Name = "Glass", Color = GLASS, Material = M.Glass, Transparency = 0.6, CanCollide = true })
	for i, d in { 4, 3.2, 2.4, 1.6 } do
		h.vcyl(model, core * CFrame.new(0, 8 - i * 1.5, 0), 0.25, d, { Color = rgb(215, 170, 70), Material = M.Metal, CanCollide = false })
	end
	for _, angle in { 0, 90, 180, 270 } do
		box(model, Vector3.new(0.15, 6, 0.15), core * CFrame.Angles(0, math.rad(angle), 0) * CFrame.new(1.2, 5, 0), rgb(215, 170, 70), M.Metal, { CanCollide = false })
	end
	local glow = h.ball(model, core * CFrame.new(0, 2.6, 0), 0.8, { Color = color, Material = M.Neon, CanCollide = false })
	pointLight(glow, color, 12, 1)
	h.vcyl(model, core * CFrame.new(0, 9.2, 0), 0.6, 6, { Color = DARK, Material = M.Metal })
	-- console
	box(model, Vector3.new(3, 2.4, 1.2), c * CFrame.new(0, 1.2, -5.5), DARK)
	screen(model, c * CFrame.new(0, 3, -5.8) * CFrame.Angles(math.rad(-25), 0, 0), 2.6, 1.2, rgb(170, 140, 255))
end

-- Niveaux achetés
function recipes.floor_1(model, o, _item, color)
	TowerModels.buildStory(model, o, 1, color)
	model.PrimaryPart = model:FindFirstChild("Slab", true) :: BasePart?
end
function recipes.floor_2(model, o, _item, color)
	TowerModels.buildStory(model, o, 2, color)
	model.PrimaryPart = model:FindFirstChild("Slab", true) :: BasePart?
end
function recipes.roof(model, o, _item, color)
	model.PrimaryPart = TowerModels.buildRoof(model, o, color)
end

function TowerModels.has(itemId: string): boolean
	return recipes[itemId] ~= nil
end

-- Construit l'objet `item` dans `model` (o = repère du niveau de l'objet).
function TowerModels.build(model: Model, o: CFrame, item: Items.Item, color: Color3)
	local recipe = recipes[item.id] or recipes[item.kind]
	assert(recipe, "Pas de modèle pour " .. item.id)
	recipe(model, o, item, color)
	if not model.PrimaryPart then
		model.PrimaryPart = model:FindFirstChildWhichIsA("BasePart", true)
	end
end

return TowerModels
