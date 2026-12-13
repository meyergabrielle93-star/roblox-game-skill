--[[
	Spaceships — modèles de vaisseaux générés par code (partagé serveur / client).

	  - Le serveur pose quelques vaisseaux sur des aires d'atterrissage (décor).
	  - Le client (SkyController) en fait voler dans le ciel.

	Le nez du vaisseau pointe vers -Z (convention de CFrame.lookAt) : pour l'orienter,
	il suffit de faire model:PivotTo(CFrame.lookAt(position, cible)).
]]

local Spaceships = {}

export type Style = "fighter" | "cargo" | "saucer"

export type Options = {
	color: Color3?, -- couleur principale (ailes, bandes)
	scale: number?, -- 1 = taille d'un petit chasseur (~14 studs)
	solid: boolean?, -- true : on peut marcher dessus (vaisseau posé) ; sinon décor intangible
	trails: boolean?, -- traînées lumineuses derrière les réacteurs (vaisseaux en vol)
}

local HULL = Color3.fromRGB(205, 210, 220)
local DARK = Color3.fromRGB(60, 64, 78)
local GLASS = Color3.fromRGB(110, 220, 255)
local FLAME = Color3.fromRGB(255, 150, 60)

Spaceships.Styles = { "fighter", "cargo", "saucer" } :: { Style }

local function makePart(model: Model, solid: boolean, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = solid
	p.CanQuery = solid
	p.CanTouch = false
	p.CastShadow = solid
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.Metal
	p.Color = HULL
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = model
	return p
end

-- Réacteur : tuyère sombre + flamme néon (+ lumière et traînée).
local function engine(model: Model, origin: CFrame, cf: CFrame, s: number, solid: boolean, trails: boolean)
	makePart(model, solid, {
		Name = "Nozzle",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.6 * s, 1.6 * s, 1.6 * s),
		CFrame = origin * cf * CFrame.Angles(0, math.rad(90), 0),
		Color = DARK,
	})
	local flame = makePart(model, false, {
		Name = "Flame",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6 * s, 1.1 * s, 1.1 * s),
		CFrame = origin * cf * CFrame.new(0, 0, 1 * s) * CFrame.Angles(0, math.rad(90), 0),
		Color = FLAME,
		Material = Enum.Material.Neon,
	})
	if trails then
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, 0.4 * s, 0)
		a0.Parent = flame
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, -0.4 * s, 0)
		a1.Parent = flame
		local trail = Instance.new("Trail")
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Lifetime = 0.8
		trail.LightEmission = 1
		trail.FaceCamera = true
		trail.Color = ColorSequence.new(FLAME, Color3.fromRGB(255, 240, 200))
		trail.Transparency = NumberSequence.new(0.2, 1)
		trail.WidthScale = NumberSequence.new(1, 0)
		trail.Parent = flame
	end
end

local function buildFighter(model: Model, origin: CFrame, s: number, color: Color3, solid: boolean, trails: boolean): Part
	local body = makePart(model, solid, {
		Name = "Body",
		Size = Vector3.new(3 * s, 2.2 * s, 12 * s),
		CFrame = origin,
	})
	makePart(model, solid, {
		Name = "Nose",
		Size = Vector3.new(2 * s, 1.6 * s, 4 * s),
		CFrame = origin * CFrame.new(0, -0.2 * s, -8 * s),
		Color = color,
	})
	makePart(model, solid, {
		Name = "Cockpit",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(2.4 * s, 2.4 * s, 2.4 * s),
		CFrame = origin * CFrame.new(0, 1 * s, -3 * s),
		Color = GLASS,
		Material = Enum.Material.Glass,
		Transparency = 0.2,
	})
	for _, side in { -1, 1 } do
		local wing = Instance.new("WedgePart")
		wing.Name = "Wing"
		wing.Anchored = true
		wing.CanCollide = solid
		wing.CanQuery = solid
		wing.CanTouch = false
		wing.CastShadow = solid
		wing.Material = Enum.Material.Metal
		wing.Color = color
		wing.Size = Vector3.new(0.5 * s, 8 * s, 7 * s)
		wing.CFrame = origin * CFrame.new(side * 5.5 * s, -0.3 * s, 2 * s) * CFrame.Angles(0, 0, math.rad(side * 90))
		wing.Parent = model
		makePart(model, false, {
			Name = "WingLight",
			Size = Vector3.new(0.4 * s, 0.4 * s, 2 * s),
			CFrame = origin * CFrame.new(side * 9.4 * s, -0.3 * s, 4.5 * s),
			Color = color,
			Material = Enum.Material.Neon,
		})
		engine(model, origin, CFrame.new(side * 1 * s, 0, 6.6 * s), s, solid, trails)
	end
	return body
end

local function buildCargo(model: Model, origin: CFrame, s: number, color: Color3, solid: boolean, trails: boolean): Part
	local body = makePart(model, solid, {
		Name = "Body",
		Size = Vector3.new(7 * s, 5 * s, 22 * s),
		CFrame = origin,
	})
	makePart(model, solid, {
		Name = "Bridge",
		Size = Vector3.new(5 * s, 2.5 * s, 5 * s),
		CFrame = origin * CFrame.new(0, 3.5 * s, -7 * s),
		Color = HULL,
	})
	makePart(model, false, {
		Name = "Windows",
		Size = Vector3.new(4.4 * s, 0.8 * s, 0.3 * s),
		CFrame = origin * CFrame.new(0, 3.8 * s, -9.6 * s),
		Color = GLASS,
		Material = Enum.Material.Neon,
	})
	for i, z in { -4, 2, 8 } do
		makePart(model, solid, {
			Name = "Container",
			Size = Vector3.new(9 * s, 3.4 * s, 4.6 * s),
			CFrame = origin * CFrame.new(0, -1 * s, z * s),
			Color = if i == 2 then color else DARK,
		})
	end
	for _, side in { -1, 1 } do
		makePart(model, false, {
			Name = "Stripe",
			Size = Vector3.new(0.2 * s, 0.6 * s, 20 * s),
			CFrame = origin * CFrame.new(side * 3.6 * s, 1.4 * s, 0),
			Color = color,
			Material = Enum.Material.Neon,
		})
		engine(model, origin, CFrame.new(side * 2 * s, 0, 11.5 * s), s * 1.6, solid, trails)
	end
	return body
end

local function buildSaucer(model: Model, origin: CFrame, s: number, color: Color3, solid: boolean, _trails: boolean): Part
	local body = makePart(model, solid, {
		Name = "Body",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.6 * s, 14 * s, 14 * s),
		CFrame = origin * CFrame.Angles(0, 0, math.rad(90)),
	})
	makePart(model, false, {
		Name = "Ring",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6 * s, 15 * s, 15 * s),
		CFrame = origin * CFrame.new(0, -0.3 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Material = Enum.Material.Neon,
	})
	makePart(model, solid, {
		Name = "Dome",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(6 * s, 6 * s, 6 * s),
		CFrame = origin * CFrame.new(0, 1 * s, 0),
		Color = GLASS,
		Material = Enum.Material.Glass,
		Transparency = 0.25,
	})
	makePart(model, false, {
		Name = "Beam",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.4 * s, 5 * s, 5 * s),
		CFrame = origin * CFrame.new(0, -1 * s, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(140, 255, 160),
		Material = Enum.Material.Neon,
	})
	return body
end

-- Construit un vaisseau dont le centre est à `cf` (nez vers -Z de cf).
function Spaceships.build(style: Style, cf: CFrame, options: Options?): Model
	local opts: Options = options or {}
	local s = opts.scale or 1
	local color = opts.color or Color3.fromRGB(0, 200, 255)
	local solid = opts.solid == true
	local trails = opts.trails == true
	local model = Instance.new("Model")
	model.Name = "Spaceship_" .. style
	local body
	if style == "cargo" then
		body = buildCargo(model, cf, s, color, solid, trails)
	elseif style == "saucer" then
		body = buildSaucer(model, cf, s, color, solid, trails)
	else
		body = buildFighter(model, cf, s, color, solid, trails)
	end
	model.PrimaryPart = body
	-- le pivot reste au centre du vaisseau, orienté comme `cf` (le corps de la soucoupe est tourné)
	model.WorldPivot = cf
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 14 * s
	light.Brightness = 1.5
	light.Parent = body
	return model
end

return Spaceships
