--[[
	DecorModels — modèles 3D des décorations (kind = "decor"), construits par code.

	Chaque étape d'un chantier n'ajoute QUE ses propres pièces : quand tout le chantier est acheté,
	les étapes s'emboîtent (dalle + murs + fenêtres + toit + enseigne...).

	Les décorations ne changent rien au combat : les tirs les traversent (CanQuery = false).
	Les pièces de la couleur de la base (`accent`) suivent le thème de la base (voir ThemeService).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Items = require(Shared.Items)
local SoftLight = require(Shared.SoftLight)
local Spaceships = require(Shared.Spaceships)

local DecorModels = {}

export type Helpers = {
	part: (parent: Instance, props: any) -> Part,
	vcyl: (parent: Instance, cf: CFrame, height: number, diameter: number, props: { [string]: any }?) -> Part,
	ball: (parent: Instance, cf: CFrame, diameter: number, props: { [string]: any }?) -> Part,
}

local M = Enum.Material
local rgb = Color3.fromRGB

local PANEL = rgb(168, 174, 186) -- panneaux de métal clair
local STEEL = rgb(96, 102, 114) -- structure
local DARK = rgb(52, 56, 66)
local CONCRETE = rgb(150, 150, 154)
local GLASS = rgb(150, 205, 240)
local WARM = rgb(255, 205, 150) -- lumière chaude des lampes
local WOOD = rgb(135, 98, 68)

local RAMPART_HEIGHT = 8
local RAMPART_MODULE = 8 -- une fenêtre tous les 8 studs
local RAMPART_WINDOW = { width = 5.5, y1 = 3.2, y2 = 6.2 }

local h: Helpers -- outils de ModelLibrary (part, vcyl, ball)

-- Outils ------------------------------------------------------------------------------------------

local function pointLight(parent: Instance, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = SoftLight.cap(brightness)
	l.Shadows = false
	SoftLight.nightOnly(l, 0.3) -- décor extérieur : discret le jour
	l.Parent = parent
end

local function spotLight(parent: Instance, face: Enum.NormalId, color: Color3, range: number, angle: number, brightness: number)
	local l = Instance.new("SpotLight")
	l.Face = face
	l.Color = color
	l.Range = range
	l.Angle = angle
	l.Brightness = SoftLight.cap(brightness)
	l.Shadows = false
	SoftLight.nightOnly(l, 0.3)
	l.Parent = parent
end

-- Pièce tendue entre deux points (poutres, haubans).
local function beam(parent: Instance, a: Vector3, b: Vector3, thickness: number, props: { [string]: any }?): Part
	local merged: { [string]: any } = {}
	local source: { [string]: any } = props or {}
	for k, v in source do
		merged[k] = v
	end
	merged.Size = Vector3.new(thickness, thickness, (b - a).Magnitude)
	merged.CFrame = CFrame.lookAt((a + b) / 2, b)
	return h.part(parent, merged)
end

-- Texte peint sur la face avant (-Z) d'une pièce.
local function paintText(target: BasePart, text: string, color: Color3)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = target
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.LuckiestGuy
	label.TextScaled = true
	label.TextColor3 = color
	label.Text = text
	label.Parent = gui
end

--[[
	Mur avec ouvertures. `cf` = pied du mur, au milieu ; le mur suit l'axe X local de `cf`.
	openings : { { x1, x2, y1, y2 } } dans le repère du mur (x de -length/2 à length/2).
]]
type Opening = { number }
local function wallWithOpenings(parent: Instance, cf: CFrame, length: number, height: number, thickness: number, openings: { Opening }, color: Color3)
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
		local hole: Opening? = nil
		for _, op in openings do
			if op[1] <= mid and mid <= op[2] then
				hole = op
			end
		end
		local function slab(y1: number, y2: number)
			if y2 - y1 > 0.01 then
				h.part(parent, {
					Name = "Wall",
					Size = Vector3.new(b - a, y2 - y1, thickness),
					CFrame = cf * CFrame.new(mid, (y1 + y2) / 2, 0),
					Color = color,
					Material = M.Metal,
				})
			end
		end
		if hole then
			slab(0, hole[3])
			slab(hole[4], height)
		else
			slab(0, height)
		end
	end
end

-- Vitre + appui de fenêtre dans une ouverture.
local function windowPane(parent: Instance, cf: CFrame, op: Opening, depth: number)
	local w, hgt = op[2] - op[1], op[4] - op[3]
	local mid = (op[1] + op[2]) / 2
	h.part(parent, {
		Name = "Glass",
		Size = Vector3.new(w, hgt, 0.15),
		CFrame = cf * CFrame.new(mid, (op[3] + op[4]) / 2, 0),
		Color = GLASS,
		Material = M.Glass,
		Transparency = 0.45,
		Reflectance = 0.1,
	})
	h.part(parent, {
		Name = "Sill",
		Size = Vector3.new(w + 0.3, 0.2, depth + 0.3),
		CFrame = cf * CFrame.new(mid, op[3] - 0.1, 0),
		Color = DARK,
		Material = M.Metal,
	})
	h.part(parent, {
		Name = "Mullion",
		Size = Vector3.new(0.15, hgt, 0.25),
		CFrame = cf * CFrame.new(mid, (op[3] + op[4]) / 2, 0),
		Color = DARK,
		Material = M.Metal,
	})
end

-- Repère au centre d'un chantier, au niveau du sol de la base.
local function spotFrame(o: CFrame, group: string): CFrame
	local spot = Items.Layout.Decor[group]
	return o * CFrame.new(spot.x, 0, spot.z)
end

local recipes: { [string]: (model: Model, o: CFrame, accent: Color3) -> () } = {}

-- Poste de garde ------------------------------------------------------------------------------------
-- Bâtiment de 12 x 8 sur une dalle de 14 x 10 ; la porte regarde l'entrée de la base (-Z).

local GUARD_FLOOR_Y = 0.6
local GUARD_WALL_H = 7
local GUARD_WALLS = {
	{ offset = CFrame.new(0, 0, -3.7), length = 12, openings = { { -1.5, 1.5, 0, 5 }, { -4.6, -2.4, 2.4, 5 }, { 2.4, 4.6, 2.4, 5 } } },
	{ offset = CFrame.new(0, 0, 3.7), length = 12, openings = { { -4, -1.5, 2.4, 5 }, { 1.5, 4, 2.4, 5 } } },
	{ offset = CFrame.new(-5.7, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), length = 6.8, openings = { { -1.6, 1.6, 2.4, 5 } } },
	{ offset = CFrame.new(5.7, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), length = 6.8, openings = { { -1.6, 1.6, 2.4, 5 } } },
}

function recipes.guard_floor(model, o, accent)
	local c = spotFrame(o, "guard")
	local slab = h.part(model, {
		Name = "Base",
		Size = Vector3.new(14, 0.6, 10),
		CFrame = c * CFrame.new(0, 0.3, 0),
		Color = CONCRETE,
		Material = M.Concrete,
	})
	model.PrimaryPart = slab
	h.part(model, {
		Size = Vector3.new(11.4, 0.1, 7.4),
		CFrame = c * CFrame.new(0, 0.65, 0),
		Color = rgb(88, 92, 102),
		Material = M.DiamondPlate,
	})
	for _, x in { -6.5, 6.5 } do
		for _, z in { -4.5, 4.5 } do
			h.vcyl(model, c * CFrame.new(x, 1.2, z), 1.2, 0.6, { Color = STEEL, Material = M.Metal })
			h.vcyl(model, c * CFrame.new(x, 1.85, z), 0.15, 0.4, { Color = accent, Material = M.Neon, CanCollide = false })
		end
	end
end

function recipes.guard_walls(model, o, _accent)
	local c = spotFrame(o, "guard")
	for _, wall in GUARD_WALLS do
		wallWithOpenings(model, c * wall.offset * CFrame.new(0, GUARD_FLOOR_Y, 0), wall.length, GUARD_WALL_H, 0.6, wall.openings, PANEL)
	end
	-- chambranle de la porte
	for _, x in { -1.65, 1.65 } do
		h.part(model, {
			Size = Vector3.new(0.3, 5, 0.8),
			CFrame = c * CFrame.new(x, GUARD_FLOOR_Y + 2.5, -3.7),
			Color = DARK,
			Material = M.Metal,
		})
	end
	h.part(model, {
		Size = Vector3.new(3.6, 0.3, 0.8),
		CFrame = c * CFrame.new(0, GUARD_FLOOR_Y + 5.15, -3.7),
		Color = DARK,
		Material = M.Metal,
	})
end

function recipes.guard_windows(model, o, _accent)
	local c = spotFrame(o, "guard")
	for _, wall in GUARD_WALLS do
		local cf = c * wall.offset * CFrame.new(0, GUARD_FLOOR_Y, 0)
		for _, op in wall.openings do
			if op[3] > 0 then -- pas de vitre dans la porte
				windowPane(model, cf, op, 0.6)
			end
		end
	end
end

function recipes.guard_roof(model, o, _accent)
	local c = spotFrame(o, "guard")
	local top = GUARD_FLOOR_Y + GUARD_WALL_H
	local roof = h.part(model, {
		Name = "Roof",
		Size = Vector3.new(13.2, 0.5, 9.2),
		CFrame = c * CFrame.new(0, top + 0.25, 0),
		Color = DARK,
		Material = M.Metal,
	})
	model.PrimaryPart = roof
	h.part(model, {
		Size = Vector3.new(13.4, 0.25, 9.4),
		CFrame = c * CFrame.new(0, top + 0.62, 0),
		Color = STEEL,
		Material = M.DiamondPlate,
	})
	-- climatiseur et antenne
	h.part(model, {
		Size = Vector3.new(2.2, 1, 1.6),
		CFrame = c * CFrame.new(-3.5, top + 1.25, 2),
		Color = PANEL,
		Material = M.Metal,
	})
	h.vcyl(model, c * CFrame.new(-3.5, top + 1.78, 2), 0.1, 1.2, { Color = DARK, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(4.5, top + 2.75, 2.5), 4, 0.25, { Color = STEEL, Material = M.Metal, CanCollide = false })
	h.ball(model, c * CFrame.new(4.5, top + 4.85, 2.5), 0.45, { Color = rgb(255, 70, 60), Material = M.Neon, CanCollide = false })
	-- plafonnier
	local lamp = h.part(model, {
		Size = Vector3.new(1.2, 0.1, 1.2),
		CFrame = c * CFrame.new(0, top - 0.05, 0),
		Color = WARM,
		Material = M.Neon,
		CanCollide = false,
	})
	pointLight(lamp, WARM, 14, 1)
end

function recipes.guard_sign(model, o, accent)
	local c = spotFrame(o, "guard")
	local top = GUARD_FLOOR_Y + GUARD_WALL_H
	local sign = h.part(model, {
		Name = "Sign",
		Size = Vector3.new(6, 1.1, 0.3),
		CFrame = c * CFrame.new(0, GUARD_FLOOR_Y + 6.2, -4.15),
		Color = accent,
		Material = M.Metal,
	})
	model.PrimaryPart = sign
	paintText(sign, "Poste de garde", rgb(245, 245, 250))
	for _, x in { -2.3, 2.3 } do
		local lamp = h.part(model, {
			Size = Vector3.new(0.5, 0.5, 0.25),
			CFrame = c * CFrame.new(x, GUARD_FLOOR_Y + 4.4, -4.15),
			Color = WARM,
			Material = M.Neon,
			CanCollide = false,
		})
		pointLight(lamp, WARM, 10, 0.8)
	end
	-- projecteur sur le toit, tourné vers l'entrée de la base
	h.vcyl(model, c * CFrame.new(3.5, top + 1.3, -2.5), 1.4, 0.4, { Color = STEEL, Material = M.Metal })
	local head = h.part(model, {
		Size = Vector3.new(1.1, 0.8, 1.4),
		CFrame = CFrame.lookAt((c * CFrame.new(3.5, top + 2.2, -2.5)).Position, (c * CFrame.new(-6, 0, -16)).Position),
		Color = DARK,
		Material = M.Metal,
	})
	spotLight(head, Enum.NormalId.Front, rgb(235, 240, 255), 40, 35, 1.5)
end

-- Aire de la navette -----------------------------------------------------------------------------------

local HAZARD = rgb(225, 185, 45)

function recipes.shuttle_pad(model, o, _accent)
	local c = spotFrame(o, "shuttle")
	local slab = h.part(model, {
		Name = "Base",
		Size = Vector3.new(13.6, 0.5, 10.6),
		CFrame = c * CFrame.new(0, 0.25, 0),
		Color = rgb(70, 74, 84),
		Material = M.DiamondPlate,
	})
	model.PrimaryPart = slab
	for _, z in { -5, 5 } do
		h.part(model, { Size = Vector3.new(13.6, 0.06, 0.6), CFrame = c * CFrame.new(0, 0.53, z), Color = HAZARD, Material = M.Concrete })
	end
	for _, x in { -6.5, 6.5 } do
		h.part(model, { Size = Vector3.new(0.6, 0.06, 10.6), CFrame = c * CFrame.new(x, 0.53, 0), Color = HAZARD, Material = M.Concrete })
	end
	local white = rgb(230, 232, 236)
	for _, x in { -1.8, 1.8 } do
		h.part(model, { Size = Vector3.new(0.6, 0.06, 5), CFrame = c * CFrame.new(x, 0.53, 0), Color = white, Material = M.Concrete })
	end
	h.part(model, { Size = Vector3.new(3, 0.06, 0.6), CFrame = c * CFrame.new(0, 0.53, 0), Color = white, Material = M.Concrete })
end

function recipes.shuttle_lights(model, o, _accent)
	local c = spotFrame(o, "shuttle")
	local amber = rgb(255, 170, 60)
	for _, pos in { { -6.5, -5 }, { 0, -5 }, { 6.5, -5 }, { -6.5, 5 }, { 0, 5 }, { 6.5, 5 }, { -6.5, 0 }, { 6.5, 0 } } do
		local x, z = pos[1], pos[2]
		h.vcyl(model, c * CFrame.new(x, 0.75, z), 0.5, 0.6, { Color = DARK, Material = M.Metal, CanCollide = false })
		local bulb = h.vcyl(model, c * CFrame.new(x, 1.07, z), 0.15, 0.4, { Color = amber, Material = M.Neon, CanCollide = false })
		if z ~= 0 and x ~= 0 then
			pointLight(bulb, amber, 7, 0.8)
		end
	end
	-- deux mâts d'éclairage dans les coins
	for _, corner in { { -6.4, 4.9 }, { 6.4, -4.9 } } do
		local x, z = corner[1], corner[2]
		local mast = h.vcyl(model, c * CFrame.new(x, 4, z), 7.5, 0.4, { Color = STEEL, Material = M.Metal })
		model.PrimaryPart = model.PrimaryPart or mast
		local head = h.part(model, {
			Size = Vector3.new(1.2, 0.6, 1.2),
			CFrame = CFrame.lookAt((c * CFrame.new(x, 7.9, z)).Position, (c * CFrame.new(0, 0, 0)).Position),
			Color = DARK,
			Material = M.Metal,
		})
		spotLight(head, Enum.NormalId.Front, rgb(235, 240, 255), 18, 60, 1.2)
	end
end

function recipes.shuttle_ship(model, o, accent)
	local c = spotFrame(o, "shuttle")
	local scale = 0.62
	-- le nez pointe vers l'entrée de la base (-Z), prêt à décoller
	local ship = Spaceships.build("fighter", c * CFrame.new(0, 3.1, 0.9), { color = accent, scale = scale, solid = true })
	ship.Parent = model
	model.PrimaryPart = ship.PrimaryPart
	for _, pos in { { 0, -3.4 }, { -1.6, 2.6 }, { 1.6, 2.6 } } do
		h.vcyl(model, c * CFrame.new(pos[1], 1.45, pos[2]), 1.9, 0.3, { Color = DARK, Material = M.Metal, CanCollide = false })
		h.vcyl(model, c * CFrame.new(pos[1], 0.6, pos[2]), 0.2, 0.9, { Color = DARK, Material = M.Metal })
	end
end

-- Remparts ------------------------------------------------------------------------------------------------

type Segment = { x: number, z: number, sx: number, sz: number }

-- Repère d'un segment : pied du mur, au milieu, le mur suivant l'axe X local.
local function segmentFrame(o: CFrame, seg: Segment): (CFrame, number)
	if seg.sx >= seg.sz then
		return o * CFrame.new(seg.x, 0, seg.z), seg.sx
	end
	return o * CFrame.new(seg.x, 0, seg.z) * CFrame.Angles(0, math.pi / 2, 0), seg.sz
end

-- Centres des fenêtres d'un segment de longueur `length`.
local function windowCenters(length: number): { number }
	local n = math.floor(length / RAMPART_MODULE)
	local start = -n * RAMPART_MODULE / 2
	local centers = {}
	for i = 1, n do
		table.insert(centers, start + (i - 0.5) * RAMPART_MODULE)
	end
	return centers
end

local function rampartSegment(model: Model, o: CFrame, seg: Segment, accent: Color3)
	local cf, length = segmentFrame(o, seg)
	local w = RAMPART_WINDOW
	local base = h.part(model, {
		Name = "Rampart",
		Size = Vector3.new(length, w.y1, 1),
		CFrame = cf * CFrame.new(0, w.y1 / 2, 0),
		Color = PANEL,
		Material = M.Metal,
	})
	model.PrimaryPart = model.PrimaryPart or base
	h.part(model, {
		Name = "Rampart",
		Size = Vector3.new(length, RAMPART_HEIGHT - w.y2, 1),
		CFrame = cf * CFrame.new(0, (w.y2 + RAMPART_HEIGHT) / 2, 0),
		Color = PANEL,
		Material = M.Metal,
	})
	-- piliers entre les fenêtres
	local centers = windowCenters(length)
	local edges = { -length / 2 }
	for _, x in centers do
		table.insert(edges, x - w.width / 2)
		table.insert(edges, x + w.width / 2)
	end
	table.insert(edges, length / 2)
	for i = 1, #edges, 2 do
		local a, b = edges[i], edges[i + 1]
		if b - a > 0.01 then
			h.part(model, {
				Name = "Pillar",
				Size = Vector3.new(b - a, w.y2 - w.y1, 1.2),
				CFrame = cf * CFrame.new((a + b) / 2, (w.y1 + w.y2) / 2, 0),
				Color = STEEL,
				Material = M.Metal,
			})
		end
	end
	-- couronnement et bande de la couleur de la base
	h.part(model, {
		Size = Vector3.new(length, 0.3, 1.4),
		CFrame = cf * CFrame.new(0, RAMPART_HEIGHT + 0.15, 0),
		Color = DARK,
		Material = M.DiamondPlate,
	})
	h.part(model, {
		Size = Vector3.new(length, 0.35, 1.1),
		CFrame = cf * CFrame.new(0, 1.2, 0),
		Color = accent,
		Material = M.Metal,
	})
end

local function rampartRecipe(segmentNames: { string })
	return function(model: Model, o: CFrame, accent: Color3)
		for _, name in segmentNames do
			rampartSegment(model, o, (Items.Layout.Ramparts :: any)[name], accent)
		end
	end
end
recipes.rampart_left = rampartRecipe({ "left" })
recipes.rampart_right = rampartRecipe({ "right" })
recipes.rampart_back = rampartRecipe({ "back", "backRight" })
recipes.rampart_front = rampartRecipe({ "frontLeft", "frontRight" })

local ALL_SEGMENTS = { "left", "right", "back", "backRight", "frontLeft", "frontRight" }

function recipes.rampart_windows(model, o, _accent)
	local w = RAMPART_WINDOW
	for _, name in ALL_SEGMENTS do
		local cf, length = segmentFrame(o, (Items.Layout.Ramparts :: any)[name])
		for _, x in windowCenters(length) do
			local pane = h.part(model, {
				Name = "Glass",
				Size = Vector3.new(w.width, w.y2 - w.y1, 0.15),
				CFrame = cf * CFrame.new(x, (w.y1 + w.y2) / 2, 0),
				Color = GLASS,
				Material = M.Glass,
				Transparency = 0.45,
				Reflectance = 0.1,
			})
			model.PrimaryPart = model.PrimaryPart or pane
			h.part(model, {
				Name = "Sill",
				Size = Vector3.new(w.width, 0.2, 1.5),
				CFrame = cf * CFrame.new(x, w.y1 + 0.1, 0),
				Color = DARK,
				Material = M.Metal,
			})
		end
	end
end

function recipes.rampart_lights(model, o, _accent)
	for _, name in ALL_SEGMENTS do
		local seg = (Items.Layout.Ramparts :: any)[name]
		local cf, length = segmentFrame(o, seg)
		local count = math.max(1, math.floor(length / 30))
		for i = 1, count do
			local x = -length / 2 + (i - 0.5) * length / count
			local foot = cf * CFrame.new(x, RAMPART_HEIGHT + 0.3, 0)
			local post = h.vcyl(model, foot * CFrame.new(0, 0.6, 0), 1.2, 0.35, { Color = STEEL, Material = M.Metal })
			model.PrimaryPart = model.PrimaryPart or post
			-- le projecteur éclaire l'intérieur de la base
			local localPos = o:PointToObjectSpace(foot.Position)
			local target = o * CFrame.new(localPos.X * 0.8, 0, localPos.Z * 0.8)
			local head = h.part(model, {
				Size = Vector3.new(1, 0.6, 1.2),
				CFrame = CFrame.lookAt((foot * CFrame.new(0, 1.4, 0)).Position, target.Position),
				Color = DARK,
				Material = M.Metal,
			})
			spotLight(head, Enum.NormalId.Front, rgb(240, 240, 255), 32, 55, 1)
		end
	end
end

-- Jardin ----------------------------------------------------------------------------------------------------

function recipes.garden_paving(model, o, _accent)
	local c = spotFrame(o, "garden")
	local slab = h.part(model, {
		Name = "Base",
		Size = Vector3.new(12, 0.3, 14),
		CFrame = c * CFrame.new(0, 0.15, 0),
		Color = rgb(108, 104, 100),
		Material = M.Slate,
	})
	model.PrimaryPart = slab
	-- damier de dalles claires
	for i = 0, 3 do
		for j = 0, 3 do
			if (i + j) % 2 == 0 then
				h.part(model, {
					Size = Vector3.new(2.6, 0.06, 3.1),
					CFrame = c * CFrame.new(-4.2 + i * 2.8, 0.33, -4.95 + j * 3.3),
					Color = rgb(150, 146, 140),
					Material = M.Slate,
				})
			end
		end
	end
	-- bordure
	for _, z in { -6.8, 6.8 } do
		h.part(model, { Size = Vector3.new(12, 0.5, 0.4), CFrame = c * CFrame.new(0, 0.25, z), Color = CONCRETE, Material = M.Concrete })
	end
	for _, x in { -5.8, 5.8 } do
		h.part(model, { Size = Vector3.new(0.4, 0.5, 13.2), CFrame = c * CFrame.new(x, 0.25, 0), Color = CONCRETE, Material = M.Concrete })
	end
end

function recipes.garden_benches(model, o, _accent)
	local c = spotFrame(o, "garden")
	for _, side in { -1, 1 } do
		local z = side * 5
		local seat = h.part(model, {
			Size = Vector3.new(3.4, 0.25, 1),
			CFrame = c * CFrame.new(0, 1.05, z),
			Color = WOOD,
			Material = M.WoodPlanks,
		})
		model.PrimaryPart = model.PrimaryPart or seat
		h.part(model, {
			Size = Vector3.new(3.4, 0.9, 0.2),
			CFrame = c * CFrame.new(0, 1.7, z + side * 0.45),
			Color = WOOD,
			Material = M.WoodPlanks,
		})
		for _, x in { -1.4, 1.4 } do
			h.part(model, { Size = Vector3.new(0.25, 0.75, 0.9), CFrame = c * CFrame.new(x, 0.55, z), Color = DARK, Material = M.Metal })
		end
	end
	-- lampadaires aux quatre coins
	for _, x in { -5.2, 5.2 } do
		for _, z in { -6.2, 6.2 } do
			h.vcyl(model, c * CFrame.new(x, 2.8, z), 5, 0.3, { Color = DARK, Material = M.Metal })
			h.part(model, { Size = Vector3.new(0.9, 0.4, 0.9), CFrame = c * CFrame.new(x, 5.45, z), Color = DARK, Material = M.Metal })
			local bulb = h.part(model, {
				Size = Vector3.new(0.6, 0.15, 0.6),
				CFrame = c * CFrame.new(x, 5.18, z),
				Color = WARM,
				Material = M.Neon,
				CanCollide = false,
			})
			pointLight(bulb, WARM, 12, 0.9)
		end
	end
end

function recipes.garden_crystals(model, o, accent)
	local c = spotFrame(o, "garden")
	local rng = Random.new(7)
	local crystalColors = { accent, rgb(110, 225, 255), rgb(185, 125, 255) }
	for _, x in { -3.8, 3.8 } do
		for _, z in { -2.4, 2.4 } do
			local planter = h.part(model, {
				Size = Vector3.new(2.4, 0.8, 2.4),
				CFrame = c * CFrame.new(x, 0.7, z),
				Color = CONCRETE,
				Material = M.Concrete,
			})
			model.PrimaryPart = model.PrimaryPart or planter
			h.part(model, { Size = Vector3.new(2, 0.1, 2), CFrame = c * CFrame.new(x, 1.12, z), Color = rgb(70, 52, 40), Material = M.Ground })
			for k = 1, 3 do
				local height = rng:NextNumber(1, 2)
				local crystal = h.part(model, {
					Size = Vector3.new(0.45, height, 0.45),
					CFrame = c
						* CFrame.new(x + rng:NextNumber(-0.6, 0.6), 1.15 + height / 2, z + rng:NextNumber(-0.6, 0.6))
						* CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, math.pi), rng:NextNumber(-0.35, 0.35)),
					Color = crystalColors[k],
					Material = M.Glass,
					Transparency = 0.15,
					Reflectance = 0.15,
					CanCollide = false,
				})
				if k == 1 then
					pointLight(crystal, crystalColors[k], 6, 0.7)
				end
			end
			h.ball(model, c * CFrame.new(x + 0.6, 1.5, z - 0.6), 0.9, { Color = rgb(115, 80, 150), Material = M.Grass, CanCollide = false })
		end
	end
end

function recipes.garden_fountain(model, o, accent)
	local c = spotFrame(o, "garden")
	local basin = h.vcyl(model, c * CFrame.new(0, 0.7, 0), 0.8, 4.6, { Color = CONCRETE, Material = M.Concrete })
	model.PrimaryPart = basin
	h.vcyl(model, c * CFrame.new(0, 1.12, 0), 0.06, 4, {
		Color = rgb(90, 170, 255),
		Material = M.Glass,
		Transparency = 0.3,
		Reflectance = 0.2,
		CanCollide = false,
	})
	h.vcyl(model, c * CFrame.new(0, 2.2, 0), 2.2, 0.5, { Color = STEEL, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(0, 3.35, 0), 0.15, 1.6, { Color = DARK, Material = M.Metal })
	local orb = h.ball(model, c * CFrame.new(0, 3.95, 0), 0.9, { Color = accent, Material = M.Neon, CanCollide = false })
	pointLight(orb, accent, 12, 1)
end

-- Statue -----------------------------------------------------------------------------------------------------

local MARBLE = rgb(222, 222, 216)

function recipes.statue_base(model, o, _accent)
	local c = spotFrame(o, "statue")
	local step = h.part(model, {
		Name = "Base",
		Size = Vector3.new(7, 0.5, 7),
		CFrame = c * CFrame.new(0, 0.25, 0),
		Color = rgb(112, 110, 106),
		Material = M.Slate,
	})
	model.PrimaryPart = step
	h.part(model, { Size = Vector3.new(5.4, 0.8, 5.4), CFrame = c * CFrame.new(0, 0.9, 0), Color = rgb(130, 128, 124), Material = M.Slate })
	h.part(model, { Size = Vector3.new(3.6, 2, 3.6), CFrame = c * CFrame.new(0, 2.3, 0), Color = MARBLE, Material = M.Marble })
	h.part(model, { Size = Vector3.new(4, 0.3, 4), CFrame = c * CFrame.new(0, 3.45, 0), Color = rgb(190, 188, 182), Material = M.Marble })
	local plaque = h.part(model, {
		Size = Vector3.new(2.6, 0.9, 0.1),
		CFrame = c * CFrame.new(0, 2.3, -1.85),
		Color = rgb(170, 140, 70),
		Material = M.Metal,
	})
	paintText(plaque, "Aux premiers colons", rgb(40, 30, 15))
end

function recipes.statue(model, o, accent)
	local c = spotFrame(o, "statue")
	local y0 = 3.6
	local function block(size: Vector3, x: number, y: number, z: number, rot: CFrame?): Part
		return h.part(model, {
			Size = size,
			CFrame = c * CFrame.new(x, y0 + y, z) * (rot or CFrame.identity),
			Color = MARBLE,
			Material = M.Marble,
		})
	end
	for _, side in { -1, 1 } do
		block(Vector3.new(0.9, 0.6, 1.3), side * 0.5, 0.3, -0.1)
		block(Vector3.new(0.8, 2.1, 0.9), side * 0.5, 1.6, 0)
	end
	local torso = block(Vector3.new(2.2, 2.6, 1.4), 0, 3.95, 0)
	model.PrimaryPart = torso
	block(Vector3.new(1.8, 2, 0.9), 0, 4, 1.1) -- sac à dos
	block(Vector3.new(0.7, 2.3, 0.8), -1.5, 3.8, 0, CFrame.Angles(0, 0, math.rad(8)))
	block(Vector3.new(0.7, 2.3, 0.8), 1.55, 6.1, 0, CFrame.Angles(0, 0, math.rad(-12))) -- bras levé
	h.ball(model, c * CFrame.new(0, y0 + 6, 0), 1.9, { Color = MARBLE, Material = M.Marble })
	h.ball(model, c * CFrame.new(0, y0 + 6, -0.38), 1.45, { Color = rgb(215, 165, 60), Material = M.Glass, Reflectance = 0.35 })
	-- drapeau tenu à bout de bras
	h.vcyl(model, c * CFrame.new(1.8, y0 + 8.4, 0), 4.6, 0.15, { Color = STEEL, Material = M.Metal })
	h.part(model, {
		Size = Vector3.new(0.08, 1.2, 1.9),
		CFrame = c * CFrame.new(1.8, y0 + 9.9, -1.0),
		Color = accent,
		Material = M.Fabric,
		CanCollide = false,
	})
end

function recipes.statue_flags(model, o, accent)
	local c = spotFrame(o, "statue")
	for _, x in { -4.2, 4.2 } do
		local pole = h.vcyl(model, c * CFrame.new(x, 4.5, 4.6), 9, 0.25, { Color = STEEL, Material = M.Metal })
		model.PrimaryPart = model.PrimaryPart or pole
		h.ball(model, c * CFrame.new(x, 9.1, 4.6), 0.4, { Color = rgb(200, 170, 90), Material = M.Metal })
		h.part(model, {
			Size = Vector3.new(0.08, 1.8, 3),
			CFrame = c * CFrame.new(x, 7.9, 3.0),
			Color = accent,
			Material = M.Fabric,
			CanCollide = false,
		})
		-- projecteurs au sol qui éclairent la statue
		local lamp = h.part(model, {
			Size = Vector3.new(0.8, 0.4, 0.8),
			CFrame = c * CFrame.new(x * 0.7, 0.7, -4.5),
			Color = DARK,
			Material = M.Metal,
		})
		spotLight(lamp, Enum.NormalId.Top, rgb(255, 235, 200), 16, 45, 1.2)
	end
end

-- Observatoire --------------------------------------------------------------------------------------------

local OBS_TOP = 5

function recipes.obs_base(model, o, _accent)
	local c = spotFrame(o, "observatory")
	local tower = h.vcyl(model, c * CFrame.new(0, OBS_TOP / 2, 0), OBS_TOP, 8, { Name = "Base", Color = rgb(176, 176, 180), Material = M.Concrete })
	model.PrimaryPart = tower
	h.vcyl(model, c * CFrame.new(0, 0.3, 0), 0.6, 8.6, { Color = STEEL, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(0, OBS_TOP, 0), 0.4, 8.4, { Color = DARK, Material = M.Metal })
	h.part(model, { Size = Vector3.new(1.8, 3, 0.4), CFrame = c * CFrame.new(0, 1.8, -3.9), Color = DARK, Material = M.Metal })
	h.part(model, { Size = Vector3.new(2.4, 0.3, 1.2), CFrame = c * CFrame.new(0, 0.15, -4.7), Color = CONCRETE, Material = M.Concrete })
	for _, angle in { -60, 60, 180 } do
		local r = math.rad(angle)
		h.part(model, {
			Size = Vector3.new(0.6, 1.6, 0.2),
			CFrame = c * CFrame.Angles(0, r, 0) * CFrame.new(0, 3, -3.98),
			Color = rgb(40, 60, 80),
			Material = M.Glass,
			Reflectance = 0.2,
		})
	end
end

function recipes.obs_dome(model, o, accent)
	local c = spotFrame(o, "observatory")
	local dome = h.ball(model, c * CFrame.new(0, OBS_TOP, 0), 7.6, {
		Name = "Dome",
		Color = GLASS,
		Material = M.Glass,
		Transparency = 0.35,
		Reflectance = 0.15,
	})
	model.PrimaryPart = dome
	h.vcyl(model, c * CFrame.new(0, OBS_TOP + 0.35, 0), 0.3, 8, { Color = STEEL, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(0, OBS_TOP + 4.1, 0), 0.6, 0.3, { Color = STEEL, Material = M.Metal, CanCollide = false })
	local tip = h.ball(model, c * CFrame.new(0, OBS_TOP + 4.5, 0), 0.4, { Color = accent, Material = M.Neon, CanCollide = false })
	pointLight(tip, accent, 8, 0.6)
end

function recipes.obs_telescope(model, o, _accent)
	local c = spotFrame(o, "observatory")
	local tilt = math.rad(40)
	local axis = Vector3.new(0, math.sin(tilt), -math.cos(tilt)) -- vers le ciel, côté entrée
	local up = Vector3.new(0, math.cos(tilt), math.sin(tilt))
	local center = c * CFrame.new(0, OBS_TOP + 1.8, -0.5)
	local function along(distance: number): CFrame
		local localCf = CFrame.fromMatrix(Vector3.new(0, OBS_TOP + 1.8, -0.5) + axis * distance, axis, up)
		return c * localCf
	end
	local tube = h.part(model, {
		Name = "Tube",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(7, 1.4, 1.4),
		CFrame = along(0),
		Color = rgb(228, 228, 232),
		Material = M.Metal,
	})
	model.PrimaryPart = tube
	for _, d in { -3.3, 3.3 } do
		h.part(model, { Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 1.6, 1.6), CFrame = along(d), Color = DARK, Material = M.Metal })
	end
	h.part(model, {
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, 1.2, 1.2),
		CFrame = along(3.55),
		Color = rgb(120, 200, 255),
		Material = M.Glass,
		Reflectance = 0.4,
	})
	h.vcyl(model, center * CFrame.new(0, -1.2, 0), 1.6, 0.6, { Color = STEEL, Material = M.Metal })
end

-- Hangar ----------------------------------------------------------------------------------------------------

local HANGAR_H = 9.2

function recipes.hangar_frame(model, o, _accent)
	local c = spotFrame(o, "hangar")
	local floor = h.part(model, {
		Name = "Base",
		Size = Vector3.new(12, 0.3, 18),
		CFrame = c * CFrame.new(0, 0.15, 0),
		Color = rgb(64, 68, 76),
		Material = M.DiamondPlate,
	})
	model.PrimaryPart = floor
	for _, x in { -5.6, 5.6 } do
		for _, z in { -8.6, 0, 8.6 } do
			h.part(model, { Size = Vector3.new(0.7, HANGAR_H, 0.7), CFrame = c * CFrame.new(x, HANGAR_H / 2 + 0.3, z), Color = STEEL, Material = M.Metal })
		end
		h.part(model, { Size = Vector3.new(0.7, 0.7, 17.9), CFrame = c * CFrame.new(x, HANGAR_H + 0.3, 0), Color = STEEL, Material = M.Metal })
	end
	for _, z in { -8.6, 0, 8.6 } do
		h.part(model, { Size = Vector3.new(11.9, 0.7, 0.7), CFrame = c * CFrame.new(0, HANGAR_H + 0.3, z), Color = STEEL, Material = M.Metal })
	end
	-- croisillons sur les côtés
	for _, x in { -5.6, 5.6 } do
		for _, zz in { { -8.6, 0 }, { 0, 8.6 } } do
			local a = (c * CFrame.new(x, 0.6, zz[1])).Position
			local b = (c * CFrame.new(x, HANGAR_H, zz[2])).Position
			beam(model, a, b, 0.3, { Color = STEEL, Material = M.Metal })
		end
	end
end

function recipes.hangar_walls(model, o, accent)
	local c = spotFrame(o, "hangar")
	for _, x in { -5.8, 5.8 } do
		local wall = h.part(model, {
			Name = "Wall",
			Size = Vector3.new(0.3, HANGAR_H - 0.4, 17.4),
			CFrame = c * CFrame.new(x, (HANGAR_H - 0.4) / 2 + 0.3, 0),
			Color = PANEL,
			Material = M.Metal,
		})
		model.PrimaryPart = model.PrimaryPart or wall
		-- bande de fenêtres hautes
		h.part(model, {
			Size = Vector3.new(0.35, 1, 14),
			CFrame = c * CFrame.new(x, HANGAR_H - 1.6, 0),
			Color = rgb(40, 60, 80),
			Material = M.Glass,
			Reflectance = 0.2,
		})
	end
	h.part(model, {
		Name = "Wall",
		Size = Vector3.new(11.2, HANGAR_H - 0.4, 0.3),
		CFrame = c * CFrame.new(0, (HANGAR_H - 0.4) / 2 + 0.3, 8.8),
		Color = PANEL,
		Material = M.Metal,
	})
	local roof = h.part(model, {
		Name = "Roof",
		Size = Vector3.new(12.8, 0.5, 18.8),
		CFrame = c * CFrame.new(0, HANGAR_H + 0.9, 0),
		Color = rgb(118, 124, 134),
		Material = M.Metal,
	})
	for i = -3, 3 do
		h.part(model, { Size = Vector3.new(12.8, 0.25, 0.4), CFrame = c * CFrame.new(0, HANGAR_H + 1.27, i * 2.6), Color = STEEL, Material = M.Metal })
	end
	local sign = h.part(model, {
		Name = "Sign",
		Size = Vector3.new(8, 1.2, 0.25),
		CFrame = c * CFrame.new(0, HANGAR_H - 0.5, -9.1),
		Color = accent,
		Material = M.Metal,
	})
	paintText(sign, "HANGAR", rgb(245, 245, 250))
	for _, z in { -4, 4 } do
		local lamp = h.part(model, {
			Size = Vector3.new(1.4, 0.15, 1.4),
			CFrame = c * CFrame.new(0, HANGAR_H + 0.55, z),
			Color = WARM,
			Material = M.Neon,
			CanCollide = false,
		})
		pointLight(lamp, WARM, 14, 0.9)
	end
	model.PrimaryPart = model.PrimaryPart or roof
end

function recipes.hangar_drones(model, o, accent)
	local c = spotFrame(o, "hangar")
	-- caisses empilées
	local crate = rgb(96, 108, 84)
	for _, spec in { { -3.8, 0.9, 6.8, 1.6 }, { -2.1, 0.9, 6.8, 1.6 }, { -3.0, 2.5, 6.8, 1.5 }, { 3.9, 0.75, 6.6, 1.3 } } do
		local box = h.part(model, {
			Size = Vector3.new(spec[4], spec[4], spec[4]),
			CFrame = c * CFrame.new(spec[1], spec[2], spec[3]),
			Color = crate,
			Material = M.Metal,
		})
		model.PrimaryPart = model.PrimaryPart or box
		h.part(model, {
			Size = Vector3.new(spec[4] + 0.05, 0.25, spec[4] + 0.05),
			CFrame = c * CFrame.new(spec[1], spec[2], spec[3]),
			Color = HAZARD,
			Material = M.Metal,
		})
	end
	-- établi contre le mur
	h.part(model, { Size = Vector3.new(1.6, 0.25, 4), CFrame = c * CFrame.new(4.7, 1.3, 1), Color = WOOD, Material = M.WoodPlanks })
	for _, z in { -0.7, 2.7 } do
		h.part(model, { Size = Vector3.new(1.4, 1, 0.2), CFrame = c * CFrame.new(4.7, 0.8, z), Color = DARK, Material = M.Metal })
	end
	h.part(model, { Size = Vector3.new(0.6, 0.4, 0.9), CFrame = c * CFrame.new(4.7, 1.62, 0.2), Color = STEEL, Material = M.Metal })
	-- drones en vol stationnaire
	for _, pos in { { -2, 4.2, -3 }, { 2.2, 5.2, 1.5 }, { -1, 3.6, 3.5 } } do
		local center = c * CFrame.new(pos[1], pos[2], pos[3])
		h.part(model, { Name = "Drone", Size = Vector3.new(1.2, 0.45, 1.2), CFrame = center, Color = DARK, Material = M.Metal, CanCollide = false })
		h.part(model, {
			Size = Vector3.new(0.3, 0.2, 0.1),
			CFrame = center * CFrame.new(0, 0, -0.62),
			Color = accent,
			Material = M.Neon,
			CanCollide = false,
		})
		for _, corner in { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } } do
			local arm = center * CFrame.new(corner[1] * 0.85, 0.15, corner[2] * 0.85)
			h.part(model, {
				Size = Vector3.new(0.15, 0.15, 1.2),
				CFrame = center * CFrame.new(corner[1] * 0.45, 0.1, corner[2] * 0.45) * CFrame.Angles(0, math.rad(corner[1] * corner[2] * 45), 0),
				Color = STEEL,
				Material = M.Metal,
				CanCollide = false,
			})
			h.vcyl(model, arm, 0.06, 0.8, { Color = rgb(170, 180, 195), Material = M.Glass, Transparency = 0.4, CanCollide = false })
		end
	end
end

-- Phare ------------------------------------------------------------------------------------------------------

local BEACON_H = 22

function recipes.beacon_tower(model, o, _accent)
	local c = spotFrame(o, "beacon")
	local slab = h.part(model, {
		Name = "Base",
		Size = Vector3.new(6.4, 0.6, 6.4),
		CFrame = c * CFrame.new(0, 0.3, -1),
		Color = CONCRETE,
		Material = M.Concrete,
	})
	model.PrimaryPart = slab
	local function corner(level: number, sx: number, sz: number): Vector3
		local t = level / BEACON_H
		local half = 2.6 - 1.6 * t
		return (c * CFrame.new(sx * half, 0.6 + level, -1 + sz * half)).Position
	end
	local steel = { Color = STEEL, Material = M.Metal }
	local corners = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }
	for _, k in corners do
		beam(model, corner(0, k[1], k[2]), corner(BEACON_H, k[1], k[2]), 0.45, steel)
	end
	local levels = { 0, 5.5, 11, 16.5, BEACON_H }
	for li = 1, #levels do
		for i = 1, 4 do
			local a, b = corners[i], corners[i % 4 + 1]
			if li > 1 then
				beam(model, corner(levels[li], a[1], a[2]), corner(levels[li], b[1], b[2]), 0.25, steel)
				-- croisillon de la face
				beam(model, corner(levels[li - 1], a[1], a[2]), corner(levels[li], b[1], b[2]), 0.18, steel)
			end
		end
	end
	h.part(model, {
		Size = Vector3.new(3.6, 0.3, 3.6),
		CFrame = c * CFrame.new(0, 0.6 + BEACON_H + 0.15, -1),
		Color = DARK,
		Material = M.DiamondPlate,
	})
	-- petit local technique au pied du pylône
	h.part(model, { Size = Vector3.new(3, 2.6, 2.4), CFrame = c * CFrame.new(0, 1.3, 5), Color = PANEL, Material = M.Metal })
	h.part(model, { Size = Vector3.new(3.3, 0.25, 2.7), CFrame = c * CFrame.new(0, 2.72, 5), Color = DARK, Material = M.Metal })
end

function recipes.beacon_light(model, o, accent)
	local c = spotFrame(o, "beacon")
	local top = 0.6 + BEACON_H + 0.3
	local lantern = h.vcyl(model, c * CFrame.new(0, top + 1.25, -1), 2.5, 2.4, {
		Name = "Lantern",
		Color = GLASS,
		Material = M.Glass,
		Transparency = 0.4,
	})
	model.PrimaryPart = lantern
	local bulb = h.ball(model, c * CFrame.new(0, top + 1.25, -1), 1.2, { Color = rgb(255, 232, 180), Material = M.Neon, CanCollide = false })
	pointLight(bulb, rgb(255, 225, 170), 45, 1.6)
	h.vcyl(model, c * CFrame.new(0, top + 2.7, -1), 0.4, 2.8, { Color = DARK, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(0, top + 3.1, -1), 0.4, 1.2, { Color = accent, Material = M.Metal })
	h.ball(model, c * CFrame.new(0, top + 3.55, -1), 0.45, { Color = rgb(255, 60, 50), Material = M.Neon, CanCollide = false })
	-- garde-corps de la plateforme
	for _, k in { { 0, -1.7, 3.6, 0.15 }, { 0, 1.7, 3.6, 0.15 }, { -1.7, 0, 0.15, 3.6 }, { 1.7, 0, 0.15, 3.6 } } do
		h.part(model, {
			Size = Vector3.new(k[3], 0.15, k[4]),
			CFrame = c * CFrame.new(k[1], top + 0.9, -1 + k[2]),
			Color = STEEL,
			Material = M.Metal,
		})
	end
end

-- Hologramme --------------------------------------------------------------------------------------------------

function recipes.holo_base(model, o, accent)
	local c = spotFrame(o, "holo")
	local base = h.vcyl(model, c * CFrame.new(0, 0.25, 0.5), 0.5, 7.4, { Name = "Base", Color = DARK, Material = M.Metal })
	model.PrimaryPart = base
	h.vcyl(model, c * CFrame.new(0, 0.6, 0.5), 0.3, 6.2, { Color = STEEL, Material = M.Metal })
	h.vcyl(model, c * CFrame.new(0, 0.85, 0.5), 0.25, 2.8, { Color = rgb(80, 86, 98), Material = M.DiamondPlate })
	-- console de commande, côté entrée
	h.part(model, { Size = Vector3.new(1.8, 1.2, 0.8), CFrame = c * CFrame.new(0, 0.6, -4.6), Color = PANEL, Material = M.Metal })
	local screenCf = c * CFrame.new(0, 1.35, -4.5) * CFrame.Angles(math.rad(-35), 0, 0)
	h.part(model, { Size = Vector3.new(1.9, 0.15, 1), CFrame = screenCf, Color = DARK, Material = M.Metal })
	h.part(model, {
		Size = Vector3.new(1.5, 0.05, 0.7),
		CFrame = screenCf * CFrame.new(0, 0.09, 0),
		Color = accent,
		Material = M.Neon,
		CanCollide = false,
	})
end

function recipes.holo_projector(model, o, accent)
	local c = spotFrame(o, "holo")
	local holo = rgb(120, 210, 255)
	local emitter = h.vcyl(model, c * CFrame.new(0, 1.3, 0.5), 0.6, 1.4, { Color = STEEL, Material = M.Metal })
	model.PrimaryPart = emitter
	h.vcyl(model, c * CFrame.new(0, 1.65, 0.5), 0.1, 0.9, { Color = holo, Material = M.Neon, CanCollide = false })
	h.vcyl(model, c * CFrame.new(0, 3.2, 0.5), 3, 0.5, {
		Name = "Laser",
		Color = holo,
		Material = M.Neon,
		Transparency = 0.7,
		CanCollide = false,
		CastShadow = false,
	})
	local planet = h.ball(model, c * CFrame.new(0, 6.6, 0.5), 4.4, {
		Name = "Hologram",
		Color = holo,
		Material = M.ForceField,
		CanCollide = false,
		CastShadow = false,
	})
	pointLight(planet, holo, 16, 1)
	h.part(model, {
		Name = "Hologram",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.1, 6.6, 6.6),
		CFrame = c * CFrame.new(0, 6.6, 0.5) * CFrame.Angles(0, 0, math.rad(90 - 18)),
		Color = accent,
		Material = M.ForceField,
		CanCollide = false,
		CastShadow = false,
	})
	h.ball(model, c * CFrame.new(3.2, 8, 0.5), 0.8, {
		Name = "Hologram",
		Color = holo,
		Material = M.ForceField,
		CanCollide = false,
		CastShadow = false,
	})
end

-- Construction ----------------------------------------------------------------------------------------------

function DecorModels.has(itemId: string): boolean
	return recipes[itemId] ~= nil
end

function DecorModels.build(model: Model, o: CFrame, item: Items.Item, accent: Color3, helpers: Helpers)
	h = helpers
	local recipe = recipes[item.id]
	assert(recipe, "Pas de modèle pour la décoration " .. item.id)
	recipe(model, o, accent)
	if not model.PrimaryPart then
		model.PrimaryPart = model:FindFirstChildWhichIsA("BasePart", true)
	end
	-- décor : les tirs et les rayons des tours le traversent
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanQuery = false
			d.CanTouch = false
		end
	end
end

return DecorModels
