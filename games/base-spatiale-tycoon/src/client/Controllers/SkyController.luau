--[[
	SkyController — animations du ciel, calculées uniquement sur l'appareil du joueur
	(aucun échange réseau) :

	  - vaisseaux qui tournent autour de la carte à différentes hauteurs ;
	  - vaisseaux qui traversent le ciel en ligne droite, puis reviennent d'ailleurs ;
	  - étoiles filantes régulières, et de temps en temps une pluie d'étoiles filantes ;
	  - pendant la saison de Noël (attribut Season de Workspace) : le traîneau du Père Noël tiré par
	    des rennes-robots fait le tour du ciel, et de la neige tombe autour de la caméra.

	Toutes les pièces sont intangibles et ignorées par les tirs (CanQuery = false).
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Spaceships = require(Shared.Spaceships)

local SkyController = {}

local SHIP_COLORS = {
	Color3.fromRGB(0, 200, 255),
	Color3.fromRGB(255, 80, 200),
	Color3.fromRGB(255, 170, 60),
	Color3.fromRGB(120, 255, 80),
	Color3.fromRGB(170, 120, 255),
}

-- Vaisseaux en orbite : rayon, hauteur, vitesse (radians/s, négatif = sens inverse).
local ORBITS = {
	{ style = "fighter", scale = 1.6, radius = 330, height = 120, speed = 0.11 },
	{ style = "fighter", scale = 1.6, radius = 350, height = 128, speed = 0.11, lag = 0.09 }, -- ailier du premier
	{ style = "saucer", scale = 2, radius = 520, height = 190, speed = -0.05 },
	{ style = "cargo", scale = 2.6, radius = 700, height = 260, speed = 0.025 },
	{ style = "fighter", scale = 1.4, radius = 260, height = 95, speed = -0.16 },
}

local CROSSERS = 2 -- vaisseaux qui traversent le ciel en ligne droite
local CROSS_SPEED = 70 -- studs/s
local CROSS_RANGE = 1100 -- distance au centre à partir de laquelle un vaisseau repart d'ailleurs

local STAR_INTERVAL = { 1.2, 3.5 } -- secondes entre deux étoiles filantes
local SHOWER_INTERVAL = 45 -- une pluie d'étoiles filantes toutes les ~45 s
local STAR_LIFE = 1.1 -- durée d'une étoile filante (s)
local STAR_SPEED = 700 -- studs/s

type Orbit = { model: Model, radius: number, height: number, speed: number, angle: number, bob: number }
type Crosser = { model: Model, position: Vector3, direction: Vector3, height: number }
type Star = { part: BasePart, position: Vector3, velocity: Vector3, age: number }

-- Saison de Noël
local SLEIGH = { radius = 240, height = 110, speed = 0.07 }
local SNOW_HEIGHT = 45

local folder: Folder
local sleigh: Model? = nil
local sleighAngle = 0
local snowPart: BasePart? = nil
local christmas = false
local orbits: { Orbit } = {}
local crossers: { Crosser } = {}
local stars: { Star } = {}
local rng = Random.new()
local nextStar = 0
local nextShower = SHOWER_INTERVAL
local clock = 0

local function launchCrosser(crosser: Crosser)
	-- part d'un bord du ciel et traverse vers le bord opposé, avec un léger décalage
	local angle = rng:NextNumber(0, math.pi * 2)
	local start = Vector3.new(math.cos(angle), 0, math.sin(angle)) * (CROSS_RANGE - 50)
	local target = Vector3.new(rng:NextNumber(-300, 300), 0, rng:NextNumber(-300, 300))
	crosser.position = start
	crosser.direction = (target - start).Unit
	crosser.height = rng:NextNumber(150, 300)
end

-- Ajoute une étoile filante (exposé pour les tests).
function SkyController.spawnShootingStar()
	local angle = rng:NextNumber(0, math.pi * 2)
	local distance = rng:NextNumber(250, 900)
	local start = Vector3.new(math.cos(angle) * distance, rng:NextNumber(380, 650), math.sin(angle) * distance)
	local heading = rng:NextNumber(0, math.pi * 2)
	local velocity = Vector3.new(math.cos(heading), -rng:NextNumber(0.15, 0.45), math.sin(heading)).Unit * STAR_SPEED

	local star = Instance.new("Part")
	star.Name = "ShootingStar"
	star.Anchored = true
	star.CanCollide = false
	star.CanQuery = false
	star.CanTouch = false
	star.CastShadow = false
	star.Material = Enum.Material.Neon
	star.Color = Color3.fromRGB(235, 245, 255)
	star.Size = Vector3.new(1.2, 1.2, 3)
	star.CFrame = CFrame.lookAt(start, start + velocity)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.6, 0)
	a0.Parent = star
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.6, 0)
	a1.Parent = star
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.35
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(120, 200, 255))
	trail.Transparency = NumberSequence.new(0, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.Parent = star
	star.Parent = folder
	table.insert(stars, { part = star, position = start, velocity = velocity, age = 0 })
end

-- Traîneau du Père Noël et ses rennes-robots (pièces sans collision, ignorées par les tirs).
local function buildSleigh(): Model
	local model = Instance.new("Model")
	model.Name = "SantaSleigh"
	local function piece(name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = size
		p.CFrame = offset
		p.Color = color
		p.Material = material
		if shape then
			p.Shape = shape
		end
		p.Parent = model
		return p
	end
	local red = Color3.fromRGB(190, 32, 42)
	local gold = Color3.fromRGB(225, 180, 70)
	local body = piece("Body", Vector3.new(6, 3, 10), CFrame.new(), red, Enum.Material.Metal)
	piece("Back", Vector3.new(6, 3, 1.2), CFrame.new(0, 2.5, 4.4), red, Enum.Material.Metal)
	piece("Sack", Vector3.new(4, 4, 4), CFrame.new(0, 3, 2.2), Color3.fromRGB(120, 80, 50), Enum.Material.Fabric, Enum.PartType.Ball)
	for _, x in { -2.6, 2.6 } do
		piece("Runner", Vector3.new(0.4, 0.4, 12), CFrame.new(x, -2.2, -0.5), gold, Enum.Material.Metal)
		piece("RunnerCurl", Vector3.new(0.4, 2, 0.4), CFrame.new(x, -1.3, -6.5), gold, Enum.Material.Metal)
	end
	-- Père Noël (silhouette) : corps rouge, barbe blanche, bonnet
	piece("Santa", Vector3.new(2.6, 3, 2.2), CFrame.new(0, 2.6, -1), red, Enum.Material.Fabric)
	piece("Beard", Vector3.new(2.2, 1.4, 0.6), CFrame.new(0, 3.6, -2.2), Color3.fromRGB(245, 245, 250), Enum.Material.Fabric)
	piece("Head", Vector3.new(1.8, 1.8, 1.8), CFrame.new(0, 4.6, -1), Color3.fromRGB(240, 200, 170), Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	piece("Hat", Vector3.new(1.9, 1.2, 1.9), CFrame.new(0, 5.6, -1), red, Enum.Material.Fabric)
	piece("Pompom", Vector3.new(0.8, 0.8, 0.8), CFrame.new(0, 6.4, -1), Color3.fromRGB(245, 245, 250), Enum.Material.Fabric, Enum.PartType.Ball)
	-- rennes-robots, deux par deux devant le traîneau
	for row = 1, 2 do
		for _, x in { -1.8, 1.8 } do
			local z = -10 - (row - 1) * 7
			piece("Reindeer", Vector3.new(1.6, 2, 4), CFrame.new(x, 0.5, z), Color3.fromRGB(150, 155, 170), Enum.Material.Metal)
			piece("ReindeerHead", Vector3.new(1.2, 1.2, 1.6), CFrame.new(x, 2, z - 2.2), Color3.fromRGB(150, 155, 170), Enum.Material.Metal)
			piece("Antler", Vector3.new(1.6, 1.4, 0.2), CFrame.new(x, 3.2, z - 2), gold, Enum.Material.Metal)
			piece("Nose", Vector3.new(0.5, 0.5, 0.5), CFrame.new(x, 2, z - 3.1), if row == 2 then Color3.fromRGB(255, 50, 50) else Color3.fromRGB(80, 220, 255), Enum.Material.Neon, Enum.PartType.Ball)
		end
	end
	model.PrimaryPart = body
	return model
end

local function buildSnow(): Part
	local part = Instance.new("Part")
	part.Name = "SnowEmitter"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Transparency = 1
	part.Size = Vector3.new(140, 1, 140)
	local snow = Instance.new("ParticleEmitter")
	snow.Name = "Snow"
	snow.Rate = 90
	snow.Lifetime = NumberRange.new(5, 7)
	snow.Speed = NumberRange.new(6, 9)
	snow.EmissionDirection = Enum.NormalId.Bottom
	snow.SpreadAngle = Vector2.new(15, 15)
	snow.Acceleration = Vector3.new(1.5, 0, 0.8) -- léger vent
	snow.Size = NumberSequence.new(0.22)
	snow.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
	snow.LightEmission = 0.3
	snow.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.85, 0.2), NumberSequenceKeypoint.new(1, 1) })
	snow.Parent = part
	return part
end

-- Active ou retire l'ambiance de Noël (traîneau, neige).
function SkyController.setChristmas(active: boolean)
	christmas = active
	if active then
		sleigh = sleigh or buildSleigh()
		snowPart = snowPart or buildSnow()
		;(sleigh :: Model).Parent = folder
		;(snowPart :: BasePart).Parent = folder
	else
		if sleigh then
			sleigh.Parent = nil
		end
		if snowPart then
			snowPart.Parent = nil
		end
	end
end

-- Position et direction du traîneau du Père Noël (nil hors saison) : suivi par la cinématique de saison.
function SkyController.sleighFrame(): CFrame?
	if not christmas or not sleigh or not sleigh.Parent then
		return nil
	end
	local a = sleighAngle
	local position = Vector3.new(math.cos(a) * SLEIGH.radius, SLEIGH.height, math.sin(a) * SLEIGH.radius)
	local tangent = Vector3.new(-math.sin(a), 0, math.cos(a))
	return CFrame.lookAt(position, position + tangent)
end

-- Le modèle du traîneau (nil hors saison) : la cinématique y accroche une traînée d'étoiles.
function SkyController.sleighModel(): Model?
	if not christmas or not sleigh or not sleigh.Parent then
		return nil
	end
	return sleigh
end

function SkyController.isChristmas(): boolean
	return christmas
end

-- Avance toutes les animations de `dt` secondes (exposé pour les tests).
function SkyController.step(dt: number)
	clock += dt

	if christmas and sleigh then
		sleighAngle += SLEIGH.speed * dt
		local a = sleighAngle
		local position = Vector3.new(math.cos(a) * SLEIGH.radius, SLEIGH.height + math.sin(clock * 1.3) * 4, math.sin(a) * SLEIGH.radius)
		local tangent = Vector3.new(-math.sin(a), 0, math.cos(a))
		-- les rennes sont devant (-Z) : le traîneau regarde dans le sens du déplacement
		sleigh:PivotTo(CFrame.lookAt(position, position + tangent) * CFrame.Angles(0, 0, math.rad(-8)))
		local camera = Workspace.CurrentCamera
		if snowPart and camera then
			local eye = camera.CFrame.Position
			snowPart.CFrame = CFrame.new(eye.X, eye.Y + SNOW_HEIGHT, eye.Z)
		end
	end

	for _, orbit in orbits do
		orbit.angle += orbit.speed * dt
		local a = orbit.angle
		local position = Vector3.new(math.cos(a) * orbit.radius, orbit.height + math.sin(clock * 0.8 + orbit.bob) * 6, math.sin(a) * orbit.radius)
		-- tangente au cercle, dans le sens du déplacement ; inclinaison dans le virage
		local sign = if orbit.speed >= 0 then 1 else -1
		local tangent = Vector3.new(-math.sin(a), 0, math.cos(a)) * sign
		orbit.model:PivotTo(CFrame.lookAt(position, position + tangent) * CFrame.Angles(0, 0, math.rad(12) * sign))
	end

	for _, crosser in crossers do
		crosser.position += crosser.direction * CROSS_SPEED * dt
		if crosser.position.Magnitude > CROSS_RANGE then
			launchCrosser(crosser)
		end
		local position = crosser.position + Vector3.new(0, crosser.height, 0)
		crosser.model:PivotTo(CFrame.lookAt(position, position + crosser.direction))
	end

	-- les étoiles filantes ne passent que la nuit (attribut posé par DayNightController)
	local nightAttr = Lighting:GetAttribute("Night")
	local night = if type(nightAttr) == "number" then nightAttr else 1
	nextStar -= dt
	if nextStar <= 0 then
		nextStar = rng:NextNumber(STAR_INTERVAL[1], STAR_INTERVAL[2])
		if night >= 0.5 then
			SkyController.spawnShootingStar()
		end
	end
	nextShower -= dt
	if nextShower <= 0 and night < 0.5 then
		nextShower = SHOWER_INTERVAL
	elseif nextShower <= 0 then
		nextShower = SHOWER_INTERVAL + rng:NextNumber(-10, 10)
		for _ = 1, 6 do
			SkyController.spawnShootingStar()
		end
	end

	for index = #stars, 1, -1 do
		local star = stars[index]
		star.age += dt
		if star.age >= STAR_LIFE then
			star.part:Destroy()
			table.remove(stars, index)
		else
			star.position += star.velocity * dt
			star.part.CFrame = CFrame.lookAt(star.position, star.position + star.velocity)
			-- s'éteint sur le dernier tiers de sa course
			star.part.Transparency = math.clamp((star.age / STAR_LIFE - 0.66) * 3, 0, 1)
		end
	end
end

function SkyController.counts(): (number, number)
	return #orbits + #crossers, #stars
end

function SkyController.init()
	folder = Instance.new("Folder")
	folder.Name = "SkyAnimations"
	folder.Parent = Workspace

	for index, spec in ORBITS do
		local model = Spaceships.build(spec.style :: Spaceships.Style, CFrame.new(0, spec.height, 0), {
			scale = spec.scale,
			color = SHIP_COLORS[(index - 1) % #SHIP_COLORS + 1],
			trails = true,
		})
		model.Parent = folder
		local lag = (spec :: any).lag or 0
		table.insert(orbits, {
			model = model,
			radius = spec.radius,
			height = spec.height,
			speed = spec.speed,
			angle = index * 1.3 - lag * 10,
			bob = index,
		})
	end
	for index = 1, CROSSERS do
		local model = Spaceships.build(if index == 1 then "cargo" else "fighter", CFrame.new(0, 200, 0), {
			scale = if index == 1 then 2 else 1.5,
			color = SHIP_COLORS[(index + 2) % #SHIP_COLORS + 1],
			trails = true,
		})
		model.Parent = folder
		local crosser: Crosser = { model = model, position = Vector3.zero, direction = Vector3.xAxis, height = 200 }
		launchCrosser(crosser)
		-- répartis sur leur trajet pour ne pas arriver ensemble
		crosser.position += crosser.direction * (index - 1) * 600
		table.insert(crossers, crosser)
	end

	local function updateSeason()
		local season = Workspace:GetAttribute("Season")
		SkyController.setChristmas(typeof(season) == "string" and season ~= "")
	end
	Workspace:GetAttributeChangedSignal("Season"):Connect(updateSeason)
	updateSeason()

	RunService.Heartbeat:Connect(function(dt)
		SkyController.step(dt)
	end)
end

return SkyController
