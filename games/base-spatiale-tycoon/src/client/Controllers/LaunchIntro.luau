--[[
	LaunchIntro — cinématique de lancement, 10 s, à chaque connexion (avant celle de la saison).

	Plan 1 : un joueur construit sa base, les bâtiments sortent du sol.
	Plan 2 : combat dans l'Arène, un joueur rouge est touché et tombe.
	Plan 3 : braquage, l'alarme sonne, le pilleur s'enfuit avec le butin sous les tirs des tours.

	La base filmée est une copie locale de ReplicatedStorage.IntroStage (construite par le serveur),
	placée derrière les montagnes : personne d'autre ne la voit. Les personnages sont des astronautes
	en blocs (UI/Actors). « Passer » saute aussi la cinématique de la saison.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Intro = require(Shared.Intro)
local Items = require(Shared.Items)

local UI = script.Parent.Parent.UI
local Actors = require(UI.Actors)
local CinemaFx = require(UI.CinemaFx)
local Theme = require(UI.Theme)
local Widgets = require(UI.Widgets)
local Hud = require(script.Parent.Hud)
local Audio = require(script.Parent.Audio)

local new = Widgets.new
local player = Players.LocalPlayer

local LaunchIntro = {}

LaunchIntro.Duration = Intro.Duration
LaunchIntro.skipped = false -- le joueur a cliqué sur « Passer » (on saute aussi la saison)
LaunchIntro.home = nil :: CFrame? -- caméra du joueur avant la cinématique

local RED = Color3.fromRGB(232, 86, 86)
local BLUE = Color3.fromRGB(45, 165, 215)
local ARENA_Y = 0.6 -- dessus du sol de l'Arène
local BOLT_TIME = 0.22 -- durée de vol d'un tir
local RISE_TIME = 0.55 -- durée de sortie d'un bâtiment

local playing = false

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function easeOutBack(x: number): number
	x = math.clamp(x, 0, 1)
	local c1 = 1.5
	return 1 + (c1 + 1) * (x - 1) ^ 3 + c1 * (x - 1) ^ 2
end

-- Trajet par points clés { t, x, z } : position (x, z) au temps t, direction et distance parcourue.
type Key = { number }
local function travel(keys: { Key }, t: number): (Vector3, Vector3?, number)
	local distance = 0
	if t <= keys[1][1] then
		return Vector3.new(keys[1][2], 0, keys[1][3]), nil, 0
	end
	for i = 1, #keys - 1 do
		local a, b = keys[i], keys[i + 1]
		local pa, pb = Vector3.new(a[2], 0, a[3]), Vector3.new(b[2], 0, b[3])
		local segment = (pb - pa).Magnitude
		if t <= b[1] then
			local k = (t - a[1]) / math.max(b[1] - a[1], 1e-6)
			local moving = segment > 0.01
			return pa:Lerp(pb, k), if moving then (pb - pa).Unit else nil, distance + segment * k
		end
		distance += segment
	end
	local last = keys[#keys]
	return Vector3.new(last[2], 0, last[3]), nil, distance
end

-- Petit nombre pseudo-aléatoire stable (pour que chaque tir rate toujours de la même façon).
local function jitter(seed: number): number
	return math.sin(seed * 12.9898) * 0.5
end

-------------------------------------------------------------------------------------------------
-- Scène

export type Rise = {
	id: string,
	at: number,
	parts: { { part: BasePart, cf: CFrame, transparency: number } },
	height: number,
	center: Vector3, -- repère local de la base
	size: number,
	pad: BasePart?,
	ring: BasePart,
}

export type Shot = {
	from: () -> Vector3,
	to: () -> Vector3,
	at: number,
	color: Color3,
	hit: boolean?,
	sound: string?, -- bruitage du tir (Shoot par défaut)
	origin: Vector3?, -- calculés au départ du tir
	target: Vector3?,
}

export type Scene = {
	folder: Folder,
	stage: Model?,
	origin: CFrame,
	actors: { [string]: Actors.Actor },
	rises: { Rise },
	bolts: { BasePart },
	shots: { Shot },
	sparks: { BasePart },
	alarms: { BasePart },
	alarmSpots: { Vector3 },
	lights: { PointLight },
	boltLights: { PointLight },
	holders: { [string]: BasePart },
	emitters: { [string]: ParticleEmitter },
	blastLight: PointLight,
	fired: { [string]: boolean },
	t: number,
}

-- Moment de l'explosion du coffre (plan 3).
local BLAST = 0.45

local function piece(parent: Instance, props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in props do
		(p :: any)[key] = value
	end
	p.Parent = parent
	return p
end

-- Position locale (repère de la base) -> monde.
local function at(scene: Scene, x: number, y: number, z: number): Vector3
	return scene.origin:PointToWorldSpace(Vector3.new(x, y, z))
end

local function vault(): Vector3
	local v = Items.Layout.Vault
	return Vector3.new(v.x, 0, v.z)
end

-- Construit la scène (copie de la base filmée, personnages, tirs). Pur : se teste hors de Roblox.
function LaunchIntro.buildScene(parent: Instance, template: Model?): Scene
	local folder = Instance.new("Folder")
	folder.Name = "LaunchIntroScene"
	local origin = Intro.stageOrigin()
	local stage: Model? = nil
	local team = BLUE
	if template then
		stage = template:Clone()
		local stored = template:GetAttribute("Origin")
		if typeof(stored) == "CFrame" then
			origin = stored
		end
		local color = template:GetAttribute("TeamColor")
		if typeof(color) == "Color3" then
			team = color
		end
		;(stage :: Model).Parent = folder
	end
	local scene: Scene = {
		folder = folder,
		stage = stage,
		origin = origin,
		actors = {},
		rises = {},
		bolts = {},
		shots = {},
		sparks = {},
		alarms = {},
		alarmSpots = {},
		lights = {},
		boltLights = {},
		holders = {},
		emitters = {},
		blastLight = Instance.new("PointLight"),
		fired = {},
		t = 0,
	}

	-- bâtiments qui sortent du sol (plan 1)
	local appear = stage and stage:FindFirstChild("Appear")
	local pads = stage and stage:FindFirstChild("Pads")
	local riseTimes = { 0.55, 1.75, 2.45 }
	for index, id in Intro.Builds do
		local item = Items.ById[id]
		local model = appear and appear:FindFirstChild(id)
		if item and model then
			local parts = {}
			local low, high = math.huge, -math.huge
			for _, descendant in model:GetDescendants() do
				if descendant:IsA("BasePart") then
					table.insert(parts, { part = descendant, cf = descendant.CFrame, transparency = descendant.Transparency })
					local y = origin:PointToObjectSpace(descendant.CFrame.Position).Y
					low = math.min(low, y - descendant.Size.Y / 2)
					high = math.max(high, y + descendant.Size.Y / 2)
				end
			end
			local size = math.max(item.footprint.x, item.footprint.z)
			table.insert(scene.rises, {
				id = id,
				at = riseTimes[index] or (0.5 + index),
				parts = parts,
				height = if high > low then high - math.min(low, 0) else 8,
				center = Vector3.new(item.x, 0, item.z),
				size = size,
				pad = pads and pads:FindFirstChild(id) :: BasePart?,
				ring = piece(folder, {
					Name = "BuildRing",
					Shape = Enum.PartType.Cylinder,
					Size = Vector3.new(0.3, 4, 4),
					Color = Color3.fromRGB(255, 226, 150),
					Material = Enum.Material.Neon,
					Transparency = 1,
				}),
			})
		end
	end

	-- personnages
	local actorsFolder = Instance.new("Folder")
	actorsFolder.Name = "Actors"
	actorsFolder.Parent = folder
	for _, info in {
		{ "Builder", team },
		{ "Blue1", team },
		{ "Blue2", team },
		{ "Red1", RED },
		{ "Red2", RED },
		{ "Raider", RED },
		{ "Defender", team },
	} do
		scene.actors[info[1]] = Actors.new(actorsFolder, info[2], info[1])
	end

	-- tirs (une réserve de traits lumineux réutilisés)
	for i = 1, 12 do
		local bolt = piece(folder, {
			Name = "Bolt" .. i,
			Size = Vector3.new(0.3, 0.3, 3.6),
			Material = Enum.Material.Neon,
			Transparency = 1,
		})
		table.insert(scene.bolts, bolt)
		-- chaque tir éclaire ce qu'il frôle
		local glow = Instance.new("PointLight")
		glow.Range = 10
		glow.Brightness = 3
		glow.Shadows = false
		glow.Enabled = false
		glow.Parent = bolt
		table.insert(scene.boltLights, glow)
	end
	for i = 1, 6 do
		table.insert(
			scene.sparks,
			piece(folder, {
				Name = "Spark" .. i,
				Shape = Enum.PartType.Ball,
				Size = Vector3.new(1, 1, 1),
				Material = Enum.Material.Neon,
				Transparency = 1,
			})
		)
	end

	-- alarme du braquage : gyrophares rouges sur le coffre et le portail
	local v = vault()
	local gateZ = Items.Layout.Gate.z
	for _, spot in { Vector3.new(v.X, 12.5, v.Z), Vector3.new(-14, 15, gateZ), Vector3.new(14, 15, gateZ) } do
		local beacon = piece(folder, {
			Name = "Alarm",
			Size = Vector3.new(2.2, 0.8, 0.8),
			Color = Color3.fromRGB(255, 60, 60),
			Material = Enum.Material.Neon,
			Transparency = 1,
			CFrame = CFrame.new(at(scene, spot.X, spot.Y, spot.Z)),
		})
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 70, 60)
		light.Range = 34
		light.Brightness = 0
		light.Parent = beacon
		table.insert(scene.alarms, beacon)
		table.insert(scene.alarmSpots, at(scene, spot.X, spot.Y, spot.Z))
		table.insert(scene.lights, light)
	end

	-- particules : poussière des constructions, étincelles des impacts, explosion du coffre, butin
	local dust = CinemaFx.holder(folder, "FxDust")
	local impact = CinemaFx.holder(folder, "FxImpact")
	local blast = CinemaFx.holder(folder, "FxBlast")
	scene.holders = { dust = dust, impact = impact, blast = blast }
	scene.emitters = {
		dust = CinemaFx.emitter(dust, "dust"),
		dustSparkle = CinemaFx.emitter(dust, "sparkle"),
		impact = CinemaFx.emitter(impact, "sparks"),
		fire = CinemaFx.emitter(blast, "fire"),
		smoke = CinemaFx.emitter(blast, "smoke"),
		blastSparks = CinemaFx.emitter(blast, "sparks"),
		coins = CinemaFx.emitter(blast, "coins"),
		trail = CinemaFx.emitter(scene.actors.Raider.parts.Loot, "trail"),
	}
	blast.CFrame = CFrame.new(at(scene, v.X, 3, v.Z))
	scene.blastLight.Color = Color3.fromRGB(255, 150, 80)
	scene.blastLight.Range = 40
	scene.blastLight.Brightness = 0
	scene.blastLight.Parent = blast

	LaunchIntro.planShots(scene)
	folder.Parent = parent
	LaunchIntro.step(scene, 0)
	return scene
end

-------------------------------------------------------------------------------------------------
-- Chorégraphie (repère local de la base pour les plans 1 et 3, monde pour l'Arène)

local function padOf(id: string): Vector3
	local item = Items.ById[id]
	return if item then Vector3.new(item.padX, 0, item.padZ) else Vector3.zero
end

local function builderKeys(): { Key }
	local h, g = padOf(Intro.Builds[1]), padOf(Intro.Builds[2])
	return {
		{ 0, h.X - 11, h.Z - 6 },
		{ 0.55, h.X, h.Z - 1.5 },
		{ 0.75, h.X, h.Z - 1.5 },
		{ 1.75, g.X, g.Z - 1.5 },
		{ 10, g.X, g.Z - 1.5 },
	}
end

-- Combat (u = temps depuis le début du plan 2) : position au sol dans l'Arène.
-- Les deux équipes se font face de part et d'autre du drapeau, dans l'axe libre entre les abris.
local function fighterPos(name: string, u: number): Vector3
	if name == "Blue1" then
		return Vector3.new(6 + math.sin(u * 2.2) * 2.5, 0, -10)
	elseif name == "Blue2" then
		local k = smooth(u / 1.0)
		return Vector3.new(-14, 0, -26):Lerp(Vector3.new(-5, 0, -8), k)
	elseif name == "Red1" then
		return Vector3.new(8 + math.sin(u * 1.8 + 1) * 2 * (if u < 1.95 then 1 else 0), 0, 11)
	else
		return Vector3.new(-4 + math.sin(u * 2 + 2) * 2, 0, 14)
	end
end

LaunchIntro.HitTime = 1.95 -- (plan 2) Red1 est touché

-- Braquage (u = temps depuis le début du plan 3), repère local.
local CUT = 1.3 -- coupe entre le coffre et la fuite par le portail
local function raiderKeys(): { Key }
	local v = vault()
	return {
		{ 0, v.X - 6, v.Z - 6 },
		{ 0.75, v.X - 6, v.Z - 6 },
		{ CUT, v.X - 14, v.Z - 20 },
		{ CUT + 0.001, 14, -40 },
		{ 2.9, 0, -96 },
		{ 3.3, -2, -101 },
	}
end
local function defenderKeys(): { Key }
	return { { CUT, 30, -24 }, { 2.6, 18, -58 }, { 10, 18, -58 } }
end

function LaunchIntro.planShots(scene: Scene)
	local a = scene.actors
	local fightStart = Intro.Shots[2].from
	local raidStart = Intro.Shots[3].from
	local function chest(actor: Actors.Actor): () -> Vector3
		return function()
			return actor.parts.Chest.CFrame.Position
		end
	end
	local function muzzle(actor: Actors.Actor): () -> Vector3
		return function()
			return Actors.muzzle(actor)
		end
	end
	local list: { Shot } = {}
	local function fire(shooter: Actors.Actor, target: Actors.Actor, time: number, hit: boolean?)
		table.insert(list, { from = muzzle(shooter), to = chest(target), at = fightStart + time, color = shooter.team, hit = hit })
	end
	fire(a.Blue1, a.Red1, 0.25)
	fire(a.Red1, a.Blue1, 0.5)
	fire(a.Blue1, a.Red1, 0.8)
	fire(a.Red2, a.Blue2, 1.1)
	fire(a.Red1, a.Blue1, 1.15)
	fire(a.Blue2, a.Red2, 1.3)
	fire(a.Blue1, a.Red1, 1.45)
	fire(a.Red2, a.Blue2, 1.7)
	fire(a.Blue2, a.Red1, LaunchIntro.HitTime - BOLT_TIME, true)
	fire(a.Blue1, a.Red1, LaunchIntro.HitTime - BOLT_TIME + 0.08, true)
	fire(a.Blue2, a.Red2, 2.25)
	fire(a.Red2, a.Blue2, 2.45)
	fire(a.Blue2, a.Red2, 2.8)
	-- braquage : les tours et le défenseur tirent sur le pilleur (et le ratent de peu)
	local raider = a.Raider
	local function behind(): Vector3
		return raider.parts.Torso.CFrame:PointToWorldSpace(Vector3.new(0, 0.5, 3.5))
	end
	local function tower(id: string): () -> Vector3
		local item = Items.ById[id]
		local top = if item then at(scene, item.x, 17, item.z) else at(scene, 0, 17, -70)
		return function()
			return top
		end
	end
	for _, info in { { "tower_1", 1.55 }, { "tower_2", 1.8 }, { "tower_1", 2.05 }, { "tower_2", 2.35 }, { "tower_1", 2.7 } } do
		table.insert(list, {
			from = tower(info[1]),
			to = behind,
			at = raidStart + info[2],
			color = scene.actors.Defender.team,
			sound = "TowerShot",
		})
	end
	for _, time in { 2.7, 2.95 } do
		table.insert(list, { from = muzzle(a.Defender), to = behind, at = raidStart + time, color = a.Defender.team })
	end
	scene.shots = list
end

-- Bruitages de la cinématique, triés par temps : { at, name, volume }.
export type Cue = { at: number, name: string, volume: number }
function LaunchIntro.cues(scene: Scene): { Cue }
	local list: { Cue } = {}
	local function add(at: number, name: string, volume: number?)
		table.insert(list, { at = at, name = name, volume = volume or 1 })
	end
	add(0, "CineWhoosh")
	for _, cut in { Intro.Shots[2].from, Intro.Shots[3].from } do
		add(cut - 0.15, "CineWhoosh")
	end
	for _, rise in scene.rises do
		add(rise.at, "Build", 0.8)
	end
	for _, s in scene.shots do
		add(s.at, s.sound or "Shoot", 0.6)
		add(s.at + BOLT_TIME, "Impact", if s.hit then 0.9 else 0.4)
	end
	add(Intro.Shots[3].from + BLAST, "VaultBlast", 0.9)
	add(Intro.Shots[3].from + 0.5, "Alarm", 0.8)
	add(Intro.TitleFrom, "CineTitle")
	table.sort(list, function(x, y)
		return x.at < y.at
	end)
	return list
end

-- Déclenche fn une seule fois quand t passe `at` (et se réarme si on revient en arrière).
local function trigger(scene: Scene, key: string, at: number, t: number, fn: () -> ())
	if t < at then
		scene.fired[key] = nil
	elseif not scene.fired[key] and t < at + 0.5 then
		scene.fired[key] = true
		fn()
	end
end

-- Place tout pour le temps t (personnages, bâtiments, tirs, alarme).
function LaunchIntro.step(scene: Scene, t: number)
	scene.t = t
	local a = scene.actors
	local shot = Intro.shotAt(t)
	local origin = scene.origin
	for _, actor in a do
		Actors.hide(actor)
	end

	-- Plan 1 : construction
	for index, rise in scene.rises do
		trigger(scene, "rise" .. index, rise.at, t, function()
			local holder = scene.holders.dust
			holder.Size = Vector3.new(rise.size, 0.2, rise.size)
			holder.CFrame = origin * CFrame.new(rise.center.X, 0.4, rise.center.Z)
			CinemaFx.emit(scene.emitters.dust, 40)
			CinemaFx.emit(scene.emitters.dustSparkle, 18)
		end)
		local k = (t - rise.at) / RISE_TIME
		local e = easeOutBack(k)
		local drop = (1 - e) * (rise.height + 0.5)
		for _, entry in rise.parts do
			entry.part.CFrame = entry.cf - Vector3.new(0, if k <= 0 then rise.height + 4 else drop, 0)
			entry.part.Transparency = if k <= 0 then 1 else entry.transparency
		end
		if rise.pad then
			rise.pad.Transparency = if k > 0 then 1 else 0
		end
		local ring = rise.ring
		local r = (t - rise.at) / 0.6
		if r > 0 and r < 1 then
			local diameter = 4 + (rise.size + 8) * smooth(r)
			ring.Size = Vector3.new(0.3, diameter, diameter)
			ring.CFrame = origin * CFrame.new(rise.center.X, 0.2, rise.center.Z) * CFrame.Angles(0, 0, math.rad(90))
			ring.Transparency = 0.15 + 0.85 * r
		else
			ring.Transparency = 1
		end
	end
	if shot == "build" then
		local position, direction, traveled = travel(builderKeys(), t)
		local look = if direction then position + direction else position + Vector3.new(0, 0, 1)
		local lab = Items.ById[Intro.Builds[3]]
		if not direction and t > 2.25 and lab then
			look = Vector3.new(lab.x, 0, lab.z)
		end
		local phase = traveled * 0.75
		local swing = if direction then 1 else 0
		local bob = math.abs(math.sin(phase)) * 0.25 * swing
		local local0 = Actors.rootAt(position + Vector3.new(0, Actors.Height, 0), look + Vector3.new(0, Actors.Height, 0), bob)
		Actors.pose(a.Builder, { root = origin * local0, phase = phase, swing = swing, gun = false })
	end

	-- Plan 2 : combat dans l'Arène
	if shot == "fight" then
		local u = t - Intro.Shots[2].from
		local function place(name: string, foe: string, phaseSpeed: number, swing: number, extra: { [string]: any }?)
			local p = fighterPos(name, u) + Vector3.new(0, ARENA_Y + Actors.Height, 0)
			local target = fighterPos(foe, u) + Vector3.new(0, ARENA_Y + Actors.Height, 0)
			local pose: Actors.Pose = {
				root = Actors.rootAt(p, target),
				phase = u * phaseSpeed,
				swing = swing,
				aim = true,
			}
			if extra then
				for key, value in extra do
					(pose :: any)[key] = value
				end
			end
			Actors.pose(a[name], pose)
		end
		place("Blue1", "Red1", 9, 0.45)
		place("Blue2", "Red2", 11, if u < 1 then 1 else 0, { aim = u >= 0.9 })
		local hitK = (u - LaunchIntro.HitTime) / 0.25
		place("Red1", "Blue1", 8, if u < LaunchIntro.HitTime then 0.4 else 0, {
			flash = if hitK > 0 and hitK < 1.4 then 1 - hitK / 1.4 else 0,
			fall = (u - LaunchIntro.HitTime - 0.05) / 0.45,
		})
		place("Red2", "Blue2", 9, 0.45)
	end

	-- Plan 3 : braquage
	local u3 = t - Intro.Shots[3].from
	local alarmOn = shot == "raid" and u3 >= 0.5
	if shot == "raid" then
		local position, direction, traveled = travel(raiderKeys(), u3)
		local v = vault()
		local look = if direction then position + direction else v
		local loot = u3 >= 0.5
		local working = u3 < 0.5
		local phase = traveled * 0.55
		local swing = if direction then 1 else 0
		local bob = math.abs(math.sin(phase)) * 0.3 * swing
		local root = Actors.rootAt(position + Vector3.new(0, Actors.Height, 0), look + Vector3.new(0, Actors.Height, 0), bob)
		Actors.pose(a.Raider, { root = origin * root, phase = phase, swing = swing, gun = false, loot = loot, aim = working })
		if u3 >= CUT then
			local dPos, dDir, dTraveled = travel(defenderKeys(), u3)
			local raiderNow = position
			local dLook = if dDir then dPos + dDir else raiderNow
			local dRoot = Actors.rootAt(dPos + Vector3.new(0, Actors.Height, 0), dLook + Vector3.new(0, Actors.Height, 0))
			Actors.pose(a.Defender, { root = origin * dRoot, phase = dTraveled * 0.6, swing = if dDir then 1 else 0, aim = dDir == nil })
		end
	end
	-- explosion du coffre : feu, fumée, étincelles et pièces d'or, éclair orangé
	trigger(scene, "blast", Intro.Shots[3].from + BLAST, t, function()
		CinemaFx.emit(scene.emitters.fire, 36)
		CinemaFx.emit(scene.emitters.smoke, 22)
		CinemaFx.emit(scene.emitters.blastSparks, 50)
		CinemaFx.emit(scene.emitters.coins, 30)
	end)
	scene.blastLight.Brightness = 9 * CinemaFx.kick(t, Intro.Shots[3].from + BLAST, 0.7)
	scene.emitters.trail.Enabled = shot == "raid" and u3 >= 0.5
	for index, beacon in scene.alarms do
		local pulse = (math.sin(t * 14 + index) + 1) / 2
		beacon.Transparency = if alarmOn then 0.1 + 0.5 * (1 - pulse) else 1
		beacon.CFrame = CFrame.new(scene.alarmSpots[index]) * CFrame.Angles(0, t * 6 + index, 0)
		scene.lights[index].Brightness = if alarmOn then 1.5 + 3 * pulse else 0
	end

	-- tirs en vol (le départ et l'arrivée sont figés au moment du tir)
	local boltIndex = 0
	local sparkIndex = 0
	for shotIndex, s in scene.shots do
		local k = (t - s.at) / BOLT_TIME
		trigger(scene, "impact" .. shotIndex, s.at + BOLT_TIME, t, function()
			if s.target then
				scene.holders.impact.CFrame = CFrame.new(s.target :: Vector3)
				scene.emitters.impact.Color = ColorSequence.new(Color3.new(1, 1, 1), s.color)
				CinemaFx.emit(scene.emitters.impact, if s.hit then 26 else 10)
			end
		end)
		if k < 0 then
			s.origin, s.target = nil, nil
		elseif k <= 1 then
			if not s.origin then
				s.origin = s.from()
				local target = s.to()
				if not s.hit then
					local seed = s.at * 7
					target += Vector3.new(jitter(seed) * 2, 0.6 + jitter(seed + 1), jitter(seed + 2) * 2)
				end
				s.target = target
			end
			boltIndex += 1
			local bolt = scene.bolts[boltIndex]
			if bolt then
				local from, to = s.origin :: Vector3, s.target :: Vector3
				local head = from:Lerp(to, k)
				local direction = to - from
				if direction.Magnitude > 0.01 then
					bolt.CFrame = CFrame.lookAt(head, head + direction)
				end
				bolt.Color = s.color
				bolt.Transparency = 0
				local glow = scene.boltLights[boltIndex]
				glow.Color = s.color
				glow.Enabled = true
			end
		elseif k <= 1 + 0.25 / BOLT_TIME and s.target then
			-- impact : petite étincelle
			sparkIndex += 1
			local spark = scene.sparks[sparkIndex]
			if spark then
				local r = (k - 1) * BOLT_TIME / 0.25
				local size = if s.hit then 1.2 + 3 * r else 0.6 + 1.6 * r
				spark.Size = Vector3.new(size, size, size)
				spark.CFrame = CFrame.new(s.target :: Vector3)
				spark.Color = if s.hit then Color3.new(1, 1, 1) else s.color
				spark.Transparency = 0.2 + 0.8 * r
			end
		end
	end
	for i = boltIndex + 1, #scene.bolts do
		scene.bolts[i].Transparency = 1
		scene.boltLights[i].Enabled = false
	end
	for i = sparkIndex + 1, #scene.sparks do
		scene.sparks[i].Transparency = 1
	end
end

-- Caméra au temps t : (œil, cible) en coordonnées du monde.
function LaunchIntro.cameraAt(scene: Scene, t: number): (Vector3, Vector3)
	local origin = scene.origin
	local shot = Intro.shotAt(t)
	if shot == "build" then
		local function follow(time: number): (Vector3, Vector3)
			local position = travel(builderKeys(), time)
			return position + Vector3.new(-7, 5.5, -15), position + Vector3.new(5, 2.5, 12)
		end
		local eye, target = follow(math.min(t, 2.3))
		local k = smooth((t - 2.3) / 1.1)
		if k > 0 then
			eye = eye:Lerp(Vector3.new(26, 34, -36), k)
			target = target:Lerp(Vector3.new(6, 4, 46), k)
		end
		return origin:PointToWorldSpace(eye), origin:PointToWorldSpace(target)
	elseif shot == "fight" then
		local k = smooth((t - Intro.Shots[2].from) / 3.3)
		return Vector3.new(1, 6.5, -27):Lerp(Vector3.new(4, 5.8, -21), k), Vector3.new(2, 3.6, 8)
	end
	local u = t - Intro.Shots[3].from
	local v = vault()
	if u < CUT then
		local k = smooth(u / CUT)
		local eye = Vector3.new(v.X - 21, 8, v.Z - 22):Lerp(Vector3.new(v.X - 17, 7, v.Z - 17), k)
		local raider = travel(raiderKeys(), u)
		local target = Vector3.new(v.X - 3, 3.5, v.Z - 3):Lerp(raider + Vector3.new(0, 3, 0), k * 0.6)
		return origin:PointToWorldSpace(eye), origin:PointToWorldSpace(target)
	end
	local k = smooth((u - CUT) / (3.3 - CUT))
	local raider = travel(raiderKeys(), u)
	local eye = Vector3.new(-12, 5, -110):Lerp(Vector3.new(-9, 5.5, -105), k)
	return origin:PointToWorldSpace(eye), origin:PointToWorldSpace(raider + Vector3.new(0, 3.5, 0))
end

-- Champ de vision (degrés) : plus serré pendant la fuite, pour suivre le pilleur de près.
function LaunchIntro.fovAt(t: number): number
	local shot = Intro.shotAt(t)
	if shot == "build" then
		return 62
	elseif shot == "fight" then
		return 58
	elseif t - Intro.Shots[3].from < CUT then
		return 60
	end
	return 46
end

-- Étalonnage de l'image : chaud pour la construction, froid et contrasté pour le combat,
-- rouge qui pulse avec l'alarme pendant le braquage, arrière-plan flou derrière le titre.
LaunchIntro.Looks = {
	build = CinemaFx.look({ tint = Color3.fromRGB(255, 238, 214), contrast = 0.12, saturation = 0.18, brightness = 0.02, bloom = 0.4, blur = 0.6 }),
	fight = CinemaFx.look({ tint = Color3.fromRGB(226, 236, 255), contrast = 0.2, saturation = 0.08, bloom = 0.6, blur = 0.7 }),
	raid = CinemaFx.look({ tint = Color3.fromRGB(255, 228, 222), contrast = 0.22, saturation = 0.1, bloom = 0.7, blur = 0.5 }),
	alarm = CinemaFx.look({ tint = Color3.fromRGB(255, 188, 182), contrast = 0.26, saturation = 0.05, bloom = 0.9, blur = 0.5 }),
	title = CinemaFx.look({ tint = Color3.fromRGB(240, 236, 255), contrast = 0.1, saturation = -0.2, brightness = -0.08, bloom = 0.5, blur = 1 }),
}

function LaunchIntro.lookAt(t: number): CinemaFx.Look
	local looks = LaunchIntro.Looks
	local shot = Intro.shotAt(t)
	local look = looks[shot]
	if shot == "raid" then
		local u = t - Intro.Shots[3].from
		if u >= 0.5 then
			look = CinemaFx.blend(looks.raid, looks.alarm, (math.sin(t * 14) + 1) / 2)
		end
	end
	return CinemaFx.blend(look, looks.title, (t - Intro.TitleFrom) / 0.5)
end

-- Amplitude du tremblé de caméra (degrés) : léger en continu, chocs à l'atterrissage des bâtiments,
-- au joueur touché et à l'explosion du coffre.
function LaunchIntro.shakeAt(scene: Scene, t: number): number
	local amount = 0.25
	for _, rise in scene.rises do
		amount += 0.7 * CinemaFx.kick(t, rise.at + RISE_TIME * 0.6, 0.35)
	end
	local fight = Intro.Shots[2].from
	amount += 0.9 * CinemaFx.kick(t, fight + LaunchIntro.HitTime, 0.4)
	local raid = Intro.Shots[3].from
	amount += 2.4 * CinemaFx.kick(t, raid + BLAST, 0.9)
	if t >= raid + CUT and t < Intro.TitleFrom then
		amount += 0.35 -- la fuite, caméra à l'épaule
	end
	if t >= Intro.TitleFrom then
		amount = 0.1
	end
	return amount
end

-- Éclair blanc à l'écran (explosion du coffre, joueur touché).
function LaunchIntro.flashAt(t: number): number
	local raid = Intro.Shots[3].from
	return math.max(
		0.75 * CinemaFx.kick(t, raid + BLAST, 0.3),
		0.25 * CinemaFx.kick(t, Intro.Shots[2].from + LaunchIntro.HitTime, 0.18)
	)
end

-------------------------------------------------------------------------------------------------
-- Interface (bandes noires, légendes, titre, alarme, fondus, bouton Passer)

LaunchIntro.Cuts = { Intro.Shots[2].from, Intro.Shots[3].from, Intro.Shots[3].from + CUT }

-- Opacité du voile noir au temps t (petits fondus aux coupes, fondu final).
function LaunchIntro.fadeAt(t: number): number
	local alpha = 1 - smooth(t / 0.35) -- ouverture
	for _, cut in LaunchIntro.Cuts do
		alpha = math.max(alpha, 1 - math.abs(t - cut) / 0.16)
	end
	alpha = math.max(alpha, smooth((t - (Intro.Duration - 0.45)) / 0.45))
	return math.clamp(alpha, 0, 1)
end

local function captionAlpha(t: number, from: number, to: number): number
	if t < from or t > to then
		return 0
	end
	return math.min(1, (t - from) / 0.3, (to - t) / 0.3)
end

function LaunchIntro.buildGui(parent: Instance): ScreenGui
	local gui = new("ScreenGui", {
		Name = "LaunchIntro",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 61,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Parent = parent,
	})
	for _, info in { { name = "BarTop", y = 0, anchor = 0 }, { name = "BarBottom", y = 1, anchor = 1 } } do
		new("Frame", {
			Name = info.name,
			BackgroundColor3 = Color3.new(0, 0, 0),
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0, info.anchor),
			Position = UDim2.fromScale(0, info.y),
			Size = UDim2.fromScale(1, 0.1),
			ZIndex = 4,
			Parent = gui,
		})
	end
	CinemaFx.vignette(gui, 1, 0.5)
	new("Frame", {
		Name = "Flash",
		BackgroundColor3 = Color3.fromRGB(255, 244, 228),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = gui,
	})
	-- alarme : bords de l'écran qui clignotent en rouge
	local alarm = new("Frame", { Name = "Alarm", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 2, Parent = gui })
	for _, info in {
		{ size = UDim2.fromScale(1, 0.22), position = UDim2.fromScale(0, 0), rotation = 90 },
		{ size = UDim2.fromScale(1, 0.22), position = UDim2.fromScale(0, 0.78), rotation = -90 },
		{ size = UDim2.fromScale(0.16, 1), position = UDim2.fromScale(0, 0), rotation = 0 },
		{ size = UDim2.fromScale(0.16, 1), position = UDim2.fromScale(0.84, 0), rotation = 180 },
	} do
		new("Frame", {
			Name = "Edge",
			BackgroundColor3 = Color3.fromRGB(255, 40, 40),
			BorderSizePixel = 0,
			Size = info.size,
			Position = info.position,
			BackgroundTransparency = 1,
			ZIndex = 2,
			Parent = alarm,
		}, {
			new("UIGradient", {
				Rotation = info.rotation,
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) }),
			}),
		})
	end
	local captions = new("Frame", { Name = "Captions", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 5, Parent = gui })
	for _, caption in Intro.Captions do
		local label = Widgets.title({
			Name = "Caption",
			Text = caption.text,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.new(0.8, 0, 0.06, 0),
			Position = UDim2.fromScale(0.5, 0.8),
			TextColor3 = Theme.TextOnColor,
			Font = Theme.FontBold,
			MaxTextSize = 34,
			StrokeThickness = 2.5,
			TextTransparency = 1,
			ZIndex = 5,
			Parent = captions,
		})
		label:SetAttribute("From", caption.from)
		label:SetAttribute("To", caption.to)
	end
	local title = new("Frame", { Name = "Title", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 6, Parent = gui })
	local main = Widgets.title({
		Name = "Main",
		Text = "Base Spatiale",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.new(0.8, 0, 0.15, 0),
		Position = UDim2.fromScale(0.5, 0.42),
		MaxTextSize = 100,
		StrokeThickness = 4,
		Rotation = -2,
		TextTransparency = 1,
		ZIndex = 6,
		Parent = title,
	})
	new("UIScale", { Name = "Pop", Scale = 1, Parent = main })
	CinemaFx.shine(main)
	local sub = Widgets.title({
		Name = "Sub",
		Text = "Tycoon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.new(0.5, 0, 0.07, 0),
		Position = UDim2.fromScale(0.5, 0.54),
		TextColor3 = Theme.TextOnColor,
		Font = Theme.FontBold,
		MaxTextSize = 44,
		StrokeThickness = 3,
		TextTransparency = 1,
		ZIndex = 6,
		Parent = title,
	})
	new("UIScale", { Name = "Pop", Scale = 1, Parent = sub })
	new("Frame", {
		Name = "Fade",
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0,
		ZIndex = 10,
		Parent = gui,
	})
	local skip = Widgets.button("Passer ›", Theme.PanelLight, {
		Name = "Skip",
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(130, 44),
		Position = UDim2.new(1, -24, 1, -24),
		Visible = false,
		ZIndex = 12,
		Parent = gui,
	})
	skip.BackgroundTransparency = 0.1
	return gui
end

local function setTextAlpha(label: TextLabel, alpha: number)
	label.TextTransparency = 1 - alpha
	local outline = label:FindFirstChild("TextOutline")
	if outline and outline:IsA("UIStroke") then
		outline.Transparency = 1 - alpha
	end
end

function LaunchIntro.updateGui(gui: ScreenGui, t: number)
	for _, label in (gui:FindFirstChild("Captions") :: Frame):GetChildren() do
		if label:IsA("TextLabel") then
			local alpha = captionAlpha(t, label:GetAttribute("From") :: number, label:GetAttribute("To") :: number)
			setTextAlpha(label, alpha)
			-- la légende glisse légèrement vers le haut en apparaissant
			label.Position = UDim2.fromScale(0.5, 0.8 + (1 - alpha) * 0.025)
		end
	end
	local titleAlpha = captionAlpha(t, Intro.TitleFrom, Intro.Duration + 1)
	for index, label in { (gui:FindFirstChild("Title") :: Frame):FindFirstChild("Main"), (gui:FindFirstChild("Title") :: Frame):FindFirstChild("Sub") } do
		if label and label:IsA("TextLabel") then
			setTextAlpha(label, titleAlpha)
			local pop = label:FindFirstChild("Pop")
			if pop and pop:IsA("UIScale") then
				pop.Scale = CinemaFx.pop((t - Intro.TitleFrom - (index - 1) * 0.15) / 0.5)
			end
			local shine = label:FindFirstChild("ShineText")
			local gradient = shine and shine:FindFirstChild("Shine")
			if gradient and gradient:IsA("UIGradient") then
				CinemaFx.sweep(gradient, (t - Intro.TitleFrom - 0.35) / 0.55)
			end
		end
	end
	local flash = gui:FindFirstChild("Flash") :: Frame
	flash.BackgroundTransparency = 1 - LaunchIntro.flashAt(t)
	local u = t - Intro.Shots[3].from
	local alarmAlpha = if u >= 0.5 and t < Intro.Duration then (math.sin(t * 14) + 1) / 2 else 0
	for _, edge in (gui:FindFirstChild("Alarm") :: Frame):GetChildren() do
		if edge:IsA("Frame") then
			edge.BackgroundTransparency = 1 - alarmAlpha * 0.55
		end
	end
	local fade = gui:FindFirstChild("Fade") :: Frame
	fade.BackgroundTransparency = 1 - LaunchIntro.fadeAt(t)
	local skip = gui:FindFirstChild("Skip") :: TextButton
	skip.Visible = t >= Intro.SkipAfter and t < Intro.Duration - 0.5
end

-------------------------------------------------------------------------------------------------
-- Textes flottants de la carte : cachés pour ce joueur pendant les cinématiques
-- (PlayerToHideFrom ne se réplique pas), puis remis à la fin.

local hiddenLabels: { BillboardGui } = {}
local labelWatcher: RBXScriptConnection? = nil

local function hideLabel(gui: Instance)
	if gui:IsA("BillboardGui") and gui.PlayerToHideFrom == nil then
		gui.PlayerToHideFrom = player
		table.insert(hiddenLabels, gui)
	end
end

function LaunchIntro.hideMapLabels(root: Instance)
	if labelWatcher then
		return
	end
	for _, descendant in root:GetDescendants() do
		hideLabel(descendant)
	end
	labelWatcher = root.DescendantAdded:Connect(hideLabel)
end

function LaunchIntro.showMapLabels()
	if labelWatcher then
		labelWatcher:Disconnect()
		labelWatcher = nil
	end
	for _, gui in hiddenLabels do
		if gui.PlayerToHideFrom == player then
			gui.PlayerToHideFrom = nil
		end
	end
	table.clear(hiddenLabels)
end

-------------------------------------------------------------------------------------------------
-- Lecture

-- Joue la cinématique et rend la main à la fin. keepCinema : la cinématique de la saison suit
-- (on laisse l'interface cachée et la caméra en mode cinéma).
function LaunchIntro.play(keepCinema: boolean?)
	if playing then
		return
	end
	local camera = Workspace.CurrentCamera
	local playerGui = player:FindFirstChild("PlayerGui")
	local template = ReplicatedStorage:WaitForChild(Intro.FolderName, 8)
	if not camera or not playerGui or not (template and template:IsA("Model")) then
		return
	end
	playing = true
	LaunchIntro.home = camera.CFrame
	local fov = camera.FieldOfView
	local scene = LaunchIntro.buildScene(Workspace, template)
	local gui = LaunchIntro.buildGui(playerGui)
	local fx = CinemaFx.start(Lighting)
	if Hud.gui then
		Hud.gui.Enabled = false
	end
	camera.CameraType = Enum.CameraType.Scriptable
	LaunchIntro.hideMapLabels(Workspace)

	local over = Instance.new("BindableEvent")
	local alarm: Sound? = nil
	local closed = false
	local connection: RBXScriptConnection? = nil
	local function close()
		if closed then
			return
		end
		closed = true
		if connection then
			connection:Disconnect()
		end
		scene.folder:Destroy()
		gui:Destroy()
		CinemaFx.stop(fx)
		if alarm then
			alarm:Stop()
		end
		over:Fire()
	end
	Widgets.onClick(gui:FindFirstChild("Skip") :: TextButton, function()
		if closed then
			return
		end
		LaunchIntro.skipped = true
		local fade = gui:FindFirstChild("Fade") :: Frame
		TweenService:Create(fade, TweenInfo.new(0.2), { BackgroundTransparency = 0 }):Play()
		task.delay(0.25, close)
	end)
	local started = os.clock()
	local cues = LaunchIntro.cues(scene)
	local nextCue = 1
	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= Intro.Duration then
			close()
			return
		end
		while cues[nextCue] and cues[nextCue].at <= t do
			local cue = cues[nextCue]
			nextCue += 1
			local sound = Audio.play(cue.name, { volume = cue.volume })
			if cue.name == "Alarm" then
				alarm = sound
			end
		end
		LaunchIntro.step(scene, t)
		local eye, target = LaunchIntro.cameraAt(scene, t)
		camera.CFrame = CFrame.lookAt(eye, target) * CinemaFx.shake(t, LaunchIntro.shakeAt(scene, t))
		-- petit coup de zoom à l'explosion du coffre
		camera.FieldOfView = LaunchIntro.fovAt(t) + 5 * CinemaFx.kick(t, Intro.Shots[3].from + BLAST, 0.5)
		local look = LaunchIntro.lookAt(t)
		look.focus = (eye - target).Magnitude
		CinemaFx.apply(fx, look)
		LaunchIntro.updateGui(gui, t)
	end)
	over.Event:Wait()
	over:Destroy()
	camera.FieldOfView = fov
	playing = false
	if not keepCinema or LaunchIntro.skipped then
		LaunchIntro.showMapLabels()
		camera.CameraType = Enum.CameraType.Custom
		if Hud.gui then
			Hud.gui.Enabled = true
		end
	end
end

return LaunchIntro
