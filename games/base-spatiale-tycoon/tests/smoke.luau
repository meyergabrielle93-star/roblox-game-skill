--[[
	Tests de fumée avec les vraies classes Roblox fournies par Lune (@lune/roblox) :
	  1. génère le monde (Arène, station, 5 bases en arc, coffres) et construit tous les bâtiments
	     (dont les tours de contrôle et les barrières laser) ;
	  2. construit toute l'interface (HUD, fenêtres, notifications, invitation),
	     sans base puis avec une base, en simulant le joueur local.
	Chaque propriété écrite est validée par la base de données des classes Roblox.
	La physique, le réseau et les événements ne sont pas simulés.
	    lune run tests/smoke.luau
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local serde = require("@lune/serde")

local RealInstance = roblox.Instance
local Vector3 = roblox.Vector3
local dataModel = RealInstance.new("DataModel")
local Workspace = dataModel:GetService("Workspace")
local terrain = RealInstance.new("Folder")
terrain.Name = "Terrain"
terrain.Parent = Workspace
-- ce que le sol en relief écrit dans le Terrain simulé (voir la construction du monde)
local terrainLog = { writes = 0, solid = 0, kinds = {}, colors = {}, balls = {}, cylinders = {}, replaced = {} }

-- Signaux simulés -------------------------------------------------------------------------
local function newSignal()
	local handlers = {}
	local signal = {}
	function signal:Connect(fn)
		table.insert(handlers, fn)
		return { Disconnect = function() end }
	end
	signal.Once = signal.Connect
	function signal:Wait() end
	local function fire(...)
		for _, fn in handlers do
			fn(...)
		end
	end
	return signal, fire
end
local stubSignal = (newSignal())

-- Proxy autour des vraies instances : écritures validées, événements simulés ---------------------
local proxies = setmetatable({}, { __mode = "k" })
local unwrap
-- Pivot d'un modèle : WorldPivot, ou sa PrimaryPart quand le pivot n'a jamais été posé (comme Roblox).
local function modelPivot(model: any): any
	local ok, pivot = pcall(function()
		return model.WorldPivot
	end)
	if ok and pivot then
		return pivot
	end
	return if model.PrimaryPart then model.PrimaryPart.CFrame else roblox.CFrame.new()
end

local wrap

function unwrap(value: any): any
	if type(value) == "table" and rawget(value, "__real") then
		return rawget(value, "__real")
	end
	return value
end

function wrap(real: any): any
	if typeof(real) ~= "Instance" then
		return real
	end
	if proxies[real] then
		return proxies[real]
	end
	local proxy = setmetatable({ __real = real }, {
		__index = function(_, key)
			if key == "WaitForChild" or key == "FindFirstChild" then
				return function(_, name)
					return wrap(real:FindFirstChild(name))
				end
			elseif key == "Play" or key == "Stop" or key == "Emit" then
				return function() end -- méthodes moteur absentes de Lune
			elseif key == "GetPivot" then
				-- méthodes de pivot (absentes de Lune) : émulées comme dans Roblox
				return function()
					return if real:IsA("Model") then modelPivot(real) else real.CFrame
				end
			elseif key == "PivotTo" then
				return function(_, cf)
					if not real:IsA("Model") then
						real.CFrame = cf
						return
					end
					local pivot = modelPivot(real)
					for _, d in real:GetDescendants() do
						if d:IsA("BasePart") then
							d.CFrame = cf * pivot:ToObjectSpace(d.CFrame)
						end
					end
					real.WorldPivot = cf
				end
			elseif key == "GetPropertyChangedSignal" or key == "GetAttributeChangedSignal" then
				return function()
					return stubSignal
				end
			end
			local ok, value = pcall(function()
				return real[key]
			end)
			if not ok then
				return stubSignal -- événement (Activated, Touched...) : non simulé
			end
			if type(value) == "function" then
				return function(_, ...)
					local args = { ... }
					for i, arg in args do
						args[i] = unwrap(arg)
					end
					local results = { value(real, table.unpack(args)) }
					for i, result in results do
						if type(result) == "table" then
							for j, item in result do
								result[j] = wrap(item)
							end
						else
							results[i] = wrap(result)
						end
					end
					return table.unpack(results)
				end
			end
			return wrap(value)
		end,
		__newindex = function(_, key, value)
			real[key] = unwrap(value) -- erreur si la propriété n'existe pas ou a le mauvais type
		end,
		__eq = function(a, b)
			return unwrap(a) == unwrap(b)
		end,
	})
	proxies[real] = proxy
	return proxy
end

local FakeInstance = {
	new = function(className: string)
		if className == "BindableEvent" then
			local event, fire = newSignal()
			return { Event = event, Fire = function(_, ...) fire(...) end }
		end
		return wrap(RealInstance.new(className))
	end,
}

-- Chargeur de modules ---------------------------------------------------------------------------
local function moduleProxy(path: string): any
	return setmetatable({ __path = path }, {
		__index = function(_, key)
			if key == "WaitForChild" or key == "FindFirstChild" then
				return function(_, child)
					return moduleProxy(path .. "/" .. child)
				end
			elseif key == "Parent" then
				return moduleProxy(string.match(path, "^(.*)/[^/]+$") or "")
			end
			return moduleProxy(path .. "/" .. key)
		end,
	})
end

local function makeLoader(services: { [string]: any }, globals: { [string]: any }, overrides: { [string]: any }?)
	local cache = table.clone(overrides or {})
	local fakeGame = {
		GetService = function(_, name)
			return services[name] or error("service non simulé : " .. name)
		end,
		IsLoaded = function()
			return true
		end,
	}
	local function load(path: string): any
		if cache[path] then
			return cache[path]
		end
		local folder = string.match(path, "^(.*)/[^/]+$") or ""
		local env = {
			game = fakeGame,
			script = { Parent = moduleProxy(folder) },
			require = function(target)
				return load(target.__path)
			end,
			CFrame = roblox.CFrame,
			Vector3 = roblox.Vector3,
			Vector2 = roblox.Vector2,
			Color3 = roblox.Color3,
			ColorSequence = roblox.ColorSequence,
			NumberSequence = roblox.NumberSequence,
			NumberSequenceKeypoint = roblox.NumberSequenceKeypoint,
			ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
			NumberRange = roblox.NumberRange,
			UDim = roblox.UDim,
			UDim2 = roblox.UDim2,
			Enum = roblox.Enum,
			Font = roblox.Font,
			PhysicalProperties = roblox.PhysicalProperties,
			Region3 = roblox.Region3,
			TweenInfo = { new = function() return {} end },
			warn = function(...)
				print("warn:", ...)
			end,
		}
		for key, value in globals do
			env[key] = value
		end
		local chunk = luau.load(fs.readFile("src/" .. path .. ".luau"), { debugName = path, environment = env })
		cache[path] = chunk()
		return cache[path]
	end
	return load
end

local failures = 0
local function step(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		print("OK    " .. name)
	else
		failures += 1
		print("ÉCHEC " .. name .. "\n      " .. tostring(err))
	end
end

-- 1. Serveur : monde et bâtiments -----------------------------------------------------------------
-- Random simulé (même interface que Random de Roblox)
local FakeRandom = {
	new = function(seed)
		math.randomseed(seed or 7)
		return {
			NextNumber = function(_, a, b)
				return (a or 0) + math.random() * ((b or 1) - (a or 0))
			end,
			NextInteger = function(_, a, b)
				return math.random(a, b)
			end,
		}
	end,
}

local serverLoad = makeLoader({
	Workspace = Workspace,
	Players = { GetPlayers = function() return {} end },
	Lighting = dataModel:GetService("Lighting"),
	ServerStorage = dataModel:GetService("ServerStorage"),
	ReplicatedStorage = { WaitForChild = function() return moduleProxy("shared") end },
	RunService = { IsServer = function() return true end },
}, {
	Instance = RealInstance,
	Random = FakeRandom,
})

step("monde : Arène + station + 5 bases + tous les bâtiments", function()
	local WorldBuilder = serverLoad("server/Services/WorldBuilder")
	local ModelLibrary = serverLoad("server/Services/ModelLibrary")
	local Items = serverLoad("shared/Items")
	local Research = serverLoad("shared/Research")
	-- Terrain simulé : enregistre ce que le sol en relief écrit (dans Roblox, c'est le vrai Terrain)
	WorldBuilder.Terrain = {
		SetMaterialColor = function(_, material, color)
			terrainLog.colors[material.Name] = color
		end,
		WriteVoxels = function(_, region, resolution, materials, occupancy)
			assert(resolution == 4, "résolution du Terrain")
			local size = region.Size / 4
			assert(#materials == size.X and #occupancy == size.X, "tuile : largeur des tableaux")
			assert(#materials[1] == size.Y and #materials[1][1] == size.Z, "tuile : hauteur et profondeur des tableaux")
			local low = region.CFrame.Position - region.Size / 2
			assert(low.X % 4 == 0 and low.Y % 4 == 0 and low.Z % 4 == 0, "tuile alignée sur la grille des voxels")
			terrainLog.writes += 1
			for x = 1, size.X do
				for y = 1, size.Y do
					for z = 1, size.Z do
						local o = occupancy[x][y][z]
						assert(o >= 0 and o <= 1, "remplissage entre 0 et 1")
						assert((o > 0) == (materials[x][y][z] ~= roblox.Enum.Material.Air), "matériau et remplissage cohérents")
						if o > 0 then
							terrainLog.solid += 1
							terrainLog.kinds[materials[x][y][z].Name] = true
						end
					end
				end
			end
		end,
		FillBall = function(_, center, radius, material)
			table.insert(terrainLog.balls, { center = center, radius = radius, material = material })
		end,
		FillCylinder = function(_, cframe, height, radius, material)
			table.insert(terrainLog.cylinders, { cframe = cframe, height = height, radius = radius, material = material })
		end,
		ReplaceMaterial = function(_, region, resolution, from, to)
			assert(resolution == 4, "résolution du Terrain")
			table.insert(terrainLog.replaced, { from = from.Name, to = to.Name, region = region })
		end,
	}
	local slots = WorldBuilder.build()
	do -- sol en relief lisse (Terrain) : écrit par tuiles, plus de facettes
		assert(WorldBuilder.field ~= nil and WorldBuilder.surface == nil, "sol en Terrain attendu")
		assert(terrainLog.writes >= 40 and terrainLog.solid > 100000, string.format("sol en Terrain trop petit (%d tuiles)", terrainLog.writes))
		for _, kind in { "Sand", "Sandstone", "Ground", "Salt" } do
			assert(terrainLog.kinds[kind], "matériau du sol absent : " .. kind)
			assert(terrainLog.colors[kind], "couleur du matériau non réglée : " .. kind)
		end
		assert(Workspace:FindFirstChild("PlanetSurface", true) == nil, "facettes posées en plus du Terrain")
	end
	do -- halo lumineux discret : les LEDs n'éblouissent pas
		local lighting = dataModel:GetService("Lighting")
		local bloom = lighting:FindFirstChildOfClass("BloomEffect")
		assert(bloom and bloom.Intensity <= 0.3 and bloom.Threshold >= 0.9, "halo lumineux trop fort")
		-- rendu « film » : le ciel éclaire et se reflète, ombres nettes, lointains adoucis
		assert(lighting.EnvironmentDiffuseScale == 1 and lighting.EnvironmentSpecularScale == 1, "reflets du ciel")
		assert(lighting.ShadowSoftness <= 0.2, "ombres nettes")
		local focus = lighting:FindFirstChild("MapFocus")
		assert(focus and focus:IsA("DepthOfFieldEffect") and focus.NearIntensity == 0 and focus.FarIntensity <= 0.25, "flou des lointains léger")
		local rays = lighting:FindFirstChild("MapRays")
		assert(rays and rays:IsA("SunRaysEffect") and rays.Intensity <= 0.15, "rayons du soleil discrets")
	end
	assert(#slots == 5, "5 bases attendues")
	local decorParts = 0
	local towerItems = 0
	for _, item in Items.List do
		local model = ModelLibrary.buildItem(slots[1].buildings, slots[1].origin, item, slots[1].color)
		assert(model.PrimaryPart ~= nil, "pas de PrimaryPart pour " .. item.id)
		if item.kind == "tower" then
			local turret = model:FindFirstChild("Turret")
			assert(turret and turret.PrimaryPart, "tour sans tireur : " .. item.id)
			assert(model:FindFirstChild("HealthGui"), "tour sans barre de vie : " .. item.id)
		elseif item.kind == "barrier" then
			assert(model:FindFirstChild("Laser"), "barrière sans laser : " .. item.id)
		end
		-- les pièces de la tour restent entre leur plancher et le plafond de leur niveau
		local T = Items.Layout.Tower
		if item.level ~= 0 or item.z > T.z1 then
			local floorY = Items.levelY(item.level)
			local ceiling = if item.level == T.roofLevel then 80 elseif item.level < 0 then -T.basementY - 6 else T.levelHeight
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") then
					local p = slots[1].origin:PointToObjectSpace(d.CFrame.Position)
					local y = p.Y - floorY
					assert(y > -0.6 and y < ceiling, string.format("%s : %s hors de son niveau (y=%.1f)", item.id, d.Name, y))
					assert(p.X > T.x1 - 0.8 and p.X < T.x2 + 0.8 and p.Z > T.z1 - 0.8 and p.Z < T.z2 + 0.8, string.format("%s : %s hors de la tour (%.1f, %.1f)", item.id, d.Name, p.X, p.Z))
				end
			end
			towerItems += 1
		end
		if item.kind == "decor" then
			-- la décoration reste dans son emprise, et les tirs la traversent
			local areas = item.areas or { { x = item.x, z = item.z, sx = item.footprint.x, sz = item.footprint.z } }
			local count = 0
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") then
					count += 1
					assert(d.CanQuery == false, item.id .. " : " .. d.Name .. " arrête les tirs")
					local p = slots[1].origin:PointToObjectSpace(d.CFrame.Position)
					local radius = math.max(d.Size.X, d.Size.Z) / 2
					local inside = false
					for _, a in areas do
						if math.abs(p.X - a.x) <= a.sx / 2 + 0.6 and math.abs(p.Z - a.z) <= a.sz / 2 + 0.6 then
							inside = true
						end
					end
					assert(inside, string.format("%s : %s hors de son emprise (%.1f, %.1f), taille %.1f", item.id, d.Name, p.X, p.Z, radius))
					assert(p.Y > -0.5 and p.Y < 32, item.id .. " : " .. d.Name .. " à une hauteur anormale")
				end
			end
			assert(count >= 3, item.id .. " : modèle presque vide")
			decorParts += count
		end
	end
	local scientist = ModelLibrary.buildScientist(slots[1].lab.scientists, slots[1].lab.slots[1], roblox.Color3.new(1, 0.8, 0.2), "Nina Calcul", "Légendaire · 4 PR/s", roblox.Color3.new(0.5, 0.8, 0.5), true)
	assert(scientist.PrimaryPart and scientist:FindFirstChild("Hat") and scientist:FindFirstChild("Halo"), "scientifique incomplet")
	local shop = WorldBuilder.shop
	assert(shop and shop.model.Parent and #shop.prompts == 5, "boutique de scientifiques incomplète")
	for _, prompt in shop.prompts do
		assert(prompt.Name == "PackPrompt" and type(prompt:GetAttribute("PackId")) == "string", "présentoir sans bouton")
	end
	local sx, sz = serverLoad("shared/Config").shopCenter()
	local platform = shop.model:FindFirstChild("Platform")
	assert(math.abs(platform.CFrame.Position.X - sx) < 0.01 and math.abs(platform.CFrame.Position.Z - sz) < 0.01, "boutique mal placée")
	print("      " .. decorParts .. " pièces de décoration vérifiées (emprise, tirs)")
	print("      " .. towerItems .. " pièces de la tour vérifiées (niveau, emprise)")
	local arena = WorldBuilder.arena
	assert(arena and arena.model.Parent and arena.flag and arena.captureRing, "Arène incomplète")
	assert(arena.model:GetAttribute("OwnerPlotId") == 0, "drapeau libre au départ")
	for _, slot in slots do
		assert(slot.vault.collectPrompt.Parent and slot.vault.raidPrompt.Parent, "coffre sans boutons")
		local static = slot.model:FindFirstChild("Static")
		for _, name in { "WallFrontLeft", "WallFrontRight", "WallBack", "WallLeft", "WallRight" } do
			local wall = static:FindFirstChild(name)
			assert(wall and wall.CanQuery == false, "mur manquant : " .. name)
		end
		assert(#slot.lab.slots == Research.maxScientists and slot.lab.prompt.Parent and slot.lab.screen, "centre de recherche incomplet")
		assert(#slot.lab.waiting >= Research.maxScientists - Research.baseSlots, "pas assez de places d'attente au sous-sol")
		local labY = slot.origin:PointToObjectSpace(slot.lab.slots[1].Position).Y
		assert(labY < -10, "les postes de recherche doivent être au sous-sol")
		assert(static:FindFirstChild("WallBackRight"), "mur arrière droit manquant")
		local tower = static:FindFirstChild("Tower")
		assert(tower and tower:FindFirstChild("TowerFloor") and tower:FindFirstChild("BasementFloor"), "tour du QG incomplète")
		local elevator = { up = 0, down = 0 }
		for _, d in tower:GetDescendants() do
			if d:IsA("ProximityPrompt") then
				if d.Name == "ElevatorUp" then
					elevator.up += 1
				elseif d.Name == "ElevatorDown" then
					elevator.down += 1
				end
			end
		end
		assert(elevator.up == 2 and elevator.down == 1, "ascenseur du sous-sol et du rez-de-chaussée")
		-- l'entrée de chaque base regarde vers l'Arène
		local toCenter = (-slot.origin.Position).Unit
		assert(slot.origin.LookVector:Dot(toCenter) > 0.99, "base " .. slot.id .. " mal orientée")
	end
	-- thèmes de base appliqués sur une vraie base
	local ThemeService = serverLoad("server/Services/ThemeService")
	local Themes = serverLoad("shared/Themes")
	local themed = { slot = slots[2], base = { theme = "default" } }
	ModelLibrary.buildItem(slots[2].buildings, slots[2].origin, Items.ById.tower_1, ThemeService.accent(themed))
	for _, theme in Themes.List do
		assert(roblox.Enum.Material[theme.floorMaterial], "matière de sol inconnue : " .. theme.floorMaterial)
		themed.base.theme = theme.id
		ThemeService.apply(themed)
		assert(slots[2].model:GetAttribute("Theme") == theme.id, "thème non appliqué : " .. theme.id)
		assert(slots[2].model.PrimaryPart.Material == roblox.Enum.Material[theme.floorMaterial], "sol du thème " .. theme.id)
	end
	-- skin « Atelier du Père Noël » : décor posé sur la base, retiré au changement de thème
	themed.base.theme = "workshop"
	ThemeService.apply(themed)
	local workshopDecor = slots[2].model:FindFirstChild("ThemeDecor")
	assert(workshopDecor, "décor de l'atelier absent")
	local posts, pillars = 0, 0
	for _, d in slots[2].model:GetDescendants() do
		if d:IsA("BasePart") and not d:IsDescendantOf(workshopDecor) then
			if d.Name == "FencePost" then
				posts += 1
			elseif d.Name == "GatePillar" then
				pillars += 1
			end
		end
	end
	local counts = {}
	local plotFloor = slots[2].model.PrimaryPart
	local plotSize = serverLoad("shared/Config").PlotSize
	for _, d in workshopDecor:GetDescendants() do
		if d:IsA("BasePart") then
			counts[d.Name] = (counts[d.Name] or 0) + 1
			assert(not d.CanCollide and not d.CanQuery and not d.CanTouch, "décor de l'atelier sans collision ni tirs")
			local localPosition = plotFloor.CFrame:PointToObjectSpace(d.CFrame.Position)
			assert(math.abs(localPosition.X) <= plotSize.x / 2 + 2 and math.abs(localPosition.Z) <= plotSize.z / 2 + 2, "décor de l'atelier hors de la base : " .. d.Name)
		end
	end
	assert(pillars == 2, "deux piliers de portail nommés")
	assert(counts.CandyCane == posts + pillars, "un sucre d'orge par poteau et pilier")
	assert(counts.Bow == 2 and (counts.Wreath or 0) >= 20, "couronnes sur les piliers du portail")
	assert(counts.Gift == 8 and (counts.Bulb or 0) > 20 and (counts.Garland or 0) > 0, "cadeaux et guirlandes")
	local decorParts = #workshopDecor:GetDescendants()
	assert(decorParts < 1200, "décor de l'atelier trop lourd : " .. decorParts .. " pièces")
	print(string.format("      atelier du Père Noël : %d pièces de décor", decorParts))
	themed.base.theme = "gold"
	ThemeService.apply(themed)
	assert(slots[2].model:FindFirstChild("ThemeDecor") == nil, "décor de l'atelier retiré avec le thème")
	themed.base = nil
	ThemeService.apply(themed)
	assert(slots[2].model.PrimaryPart.Material == roblox.Enum.Material.DiamondPlate, "terrain libre : thème Standard")
	-- traînée cosmique sur un vrai personnage
	local CosmeticService = serverLoad("server/Services/CosmeticService")
	local character = RealInstance.new("Model")
	local root = RealInstance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Parent = character
	local cosmeticAttributes = { Cosmetic_Trail = true, Setting_trail = true }
	local fakePlayer = {
		Character = character,
		GetAttribute = function(_, key)
			return cosmeticAttributes[key]
		end,
	}
	CosmeticService.apply(fakePlayer :: any)
	assert(root:FindFirstChild("CosmicTrail"), "traînée cosmique absente")
	cosmeticAttributes.Setting_trail = false
	CosmeticService.apply(fakePlayer :: any)
	assert(root:FindFirstChild("CosmicTrail") == nil and root:FindFirstChild("CosmicTrailTop") == nil, "traînée non retirée")
	local hub = Workspace:FindFirstChild("World"):FindFirstChild("Hub")
	local spawn = hub:FindFirstChild("HubSpawn")
	local hx, hz = serverLoad("shared/Config").hubCenter()
	local spawnPosition = spawn.CFrame.Position
	assert(math.abs(spawnPosition.X - hx) < 0.01 and math.abs(spawnPosition.Z - hz) < 0.01, "station mal placée")
	local parts = 0
	for _, d in Workspace:GetDescendants() do
		if d:IsA("BasePart") then
			parts += 1
		end
	end
	print(string.format("      %d pièces générées", parts))

	-- le décor de la planète ne déborde sur aucune zone de jeu
	local Config = serverLoad("shared/Config")
	local world = Workspace:FindFirstChild("World")
	local sx, sz = Config.shopCenter()
	local zones = {
		{ center = Vector3.new(0, 0, 0), radius = Config.Arena.radius + 2, name = "Arène" },
		{ center = Vector3.new(hx, 0, hz), radius = Config.HubRadius + 2, name = "station" },
		{ center = Vector3.new(sx, 0, sz), radius = Config.Shop.radius + 2, name = "boutique" },
	}
	local halfDiagonal = math.sqrt((Config.PlotSize.x / 2) ^ 2 + (Config.PlotSize.z / 2) ^ 2)
	for index = 1, Config.PlotCount do
		local px, pz = Config.plotCenter(index)
		table.insert(zones, { center = Vector3.new(px, 0, pz), radius = halfDiagonal + 2, name = "base " .. index })
	end
	local decorNames = { Rock = true, Spire = true, SpireTop = true, Column = true }
	local checked, pads = 0, 0
	local function checkFootprint(position: Vector3, radius: number, what: string)
		local flat = Vector3.new(position.X, 0, position.Z)
		for _, zone in zones do
			assert((flat - zone.center).Magnitude > zone.radius + radius, what .. " déborde sur " .. zone.name)
		end
		-- allées : une tous les 60° depuis l'Arène
		local angle = math.deg(math.atan2(flat.Z, flat.X)) % 360
		local offset = (angle - Config.HubAngleDegrees) % Config.ArcStepDegrees
		local gap = math.rad(math.min(offset, Config.ArcStepDegrees - offset)) * flat.Magnitude
		assert(gap > 5 + radius * 0.9, what .. " sur une allée (angle " .. math.floor(angle) .. "°)")
		assert(flat.Magnitude + radius < Config.GroundRadius + 2, what .. " hors du sol jouable")
		checked += 1
	end
	for _, d in world:GetDescendants() do
		if d:IsA("BasePart") and decorNames[d.Name] then
			local size = d.Size
			local radius = math.max(size.X, size.Z) / 2
			checkFootprint(d.CFrame.Position, radius, d.Name)
		elseif d:IsA("Model") and d.Name == "AlienTree" then
			checkFootprint(d.PrimaryPart.CFrame.Position, 6, "arbre")
		elseif d:IsA("Model") and d.Name == "LandingPad" then
			pads += 1
			local pad = d:FindFirstChildWhichIsA("BasePart")
			checkFootprint(pad.CFrame.Position, 18, "aire d'atterrissage")
		end
	end
	-- gros rochers et aiguilles en Terrain
	local PlanetTerrain = serverLoad("server/Services/PlanetTerrain")
	local boulders, spires = 0, 0
	for _, feature in PlanetTerrain.features do
		checkFootprint(feature.center, feature.radius * 0.7, feature.kind)
		if feature.kind == "boulder" then
			boulders += 1
		else
			spires += 1
		end
	end
	assert(boulders >= 15 and spires >= 6, string.format("rochers en Terrain : %d gros rochers, %d aiguilles", boulders, spires))
	assert(checked > 100, "décor trop pauvre : " .. checked)
	assert(pads == 2, "2 vaisseaux posés attendus, obtenu " .. pads)
	-- montagnes : en Terrain dans Roblox (boules de roche), sinon en blocs
	local mountains = world:FindFirstChild("Mountains")
	local mountainBalls = 0
	for _, b in terrainLog.balls do
		if Vector3.new(b.center.X, 0, b.center.Z).Magnitude > Config.GroundRadius + 40 then
			mountainBalls += 1
		end
	end
	assert(mountainBalls >= 150, "ceinture de montagnes en Terrain absente : " .. mountainBalls)
	for _, m in mountains:GetChildren() do
		local p = m.CFrame.Position
		local inner = Vector3.new(p.X, 0, p.Z).Magnitude - math.max(m.Size.X, m.Size.Z) * 0.6
		assert(inner > Config.GroundRadius - 40, "montagne trop proche des bases")
	end
	print(string.format("      %d éléments de décor vérifiés, %d vaisseaux posés", checked, pads))

	-- montagnes en Terrain (dans Roblox) : Terrain simulé qui enregistre les boules de roche/sable
	local balls = {}
	local fakeTerrain = {
		SetMaterialColor = function() end,
		FillBall = function(_, center, radius, material)
			table.insert(balls, { center = center, radius = radius, material = material })
		end,
	}
	assert(WorldBuilder.terrainMountains(fakeTerrain, FakeRandom.new(3)), "montagnes en Terrain en échec")
	assert(#balls >= 150, "trop peu de relief : " .. #balls)
	local covered = {}
	for _, b in balls do
		-- rayon du cercle où la boule coupe le sol (y = 0)
		local cut = b.radius * b.radius - b.center.Y * b.center.Y
		if cut > 0 then
			local flat = Vector3.new(b.center.X, 0, b.center.Z)
			local footprint = math.sqrt(cut)
			assert(flat.Magnitude - footprint > Config.GroundRadius, "une montagne mord sur la zone de jeu")
			-- couverture angulaire de la ceinture (par tranches de 2°)
			local spread = math.deg(math.atan2(footprint, flat.Magnitude))
			local mid = math.deg(math.atan2(flat.Z, flat.X)) % 360
			for a = math.floor(mid - spread), math.ceil(mid + spread) do
				covered[(a // 2) % 180] = true
			end
		end
	end
	for slice = 0, 179 do
		assert(covered[slice], "trou dans la ceinture de montagnes vers " .. slice * 2 .. "°")
	end
	local failing = { FillBall = function() error("Terrain indisponible") end, SetMaterialColor = function() end }
	assert(not WorldBuilder.terrainMountains(failing, FakeRandom.new(3)), "l'échec du Terrain doit être signalé (secours en blocs)")
end)

-- 2. Client : interface ---------------------------------------------------------------------------
local attributes: { [string]: any } = { Loaded = true, PlotId = 0, Setting_music = true, Setting_sfx = true, Setting_guide = true }
local attributeSignal, fireAttribute = newSignal()
local playerGui = RealInstance.new("Folder")
playerGui.Name = "PlayerGui"
local backpack = RealInstance.new("Folder")
backpack.Name = "Backpack"
local localPlayer = {
	UserId = 1,
	Name = "Testeur",
	DisplayName = "Testeur",
	Character = nil,
	AttributeChanged = attributeSignal,
	GetAttribute = function(_, name)
		return attributes[name]
	end,
	GetAttributeChangedSignal = function()
		return stubSignal
	end,
	WaitForChild = function(_, name)
		if name == "Backpack" then
			return wrap(backpack)
		end
		assert(name == "PlayerGui")
		return wrap(playerGui)
	end,
	CharacterAdded = stubSignal,
	FindFirstChild = function(_, name)
		return if name == "PlayerGui" then wrap(playerGui) else nil
	end,
}
local friend = {
	UserId = 2,
	DisplayName = "Ami",
	GetAttribute = function(_, name)
		return if name == "PlotId" then 0 else nil
	end,
}
local fakeRemote = { OnClientEvent = stubSignal, FireServer = function() end }
local tweenStub = { Play = function() end, Completed = stubSignal }

-- aperçus 3D des récompenses (construits comme par le serveur dans ReplicatedStorage.Previews)
local previewFolder = RealInstance.new("Folder")
previewFolder.Name = "Previews"
step("aperçus 3D des récompenses", function()
	local PreviewModels = serverLoad("server/Services/PreviewModels")
	local keys = PreviewModels.keys()
	for _, key in keys do
		local model = PreviewModels.build(key)
		assert(model, "aperçu manquant : " .. key)
		model.Name = key
		model.Parent = previewFolder
	end
	assert(#keys >= 15, "au moins 15 aperçus (" .. #keys .. ")")
end)

local clientLoad = makeLoader({
	Players = {
		LocalPlayer = localPlayer,
		GetPlayers = function()
			return { localPlayer, friend }
		end,
		GetPlayerByUserId = function(_, id)
			return if id == 1 then localPlayer elseif id == 2 then friend else nil
		end,
		PlayerAdded = stubSignal,
		PlayerRemoving = stubSignal,
	},
	ReplicatedStorage = {
		WaitForChild = function(_, name)
			if name == "Remotes" then
				return { WaitForChild = function() return fakeRemote end }
			elseif name == "Previews" then
				return wrap(previewFolder)
			end
			return moduleProxy("shared")
		end,
		FindFirstChild = function(_, name)
			return if name == "Previews" then wrap(previewFolder) else nil
		end,
	},
	RunService = { IsServer = function() return false end, Heartbeat = stubSignal },
	Workspace = setmetatable({
		__real = Workspace, -- `part.Parent = Workspace` vise le vrai Workspace
		GetServerTimeNow = function() return os.time() end,
	}, {
		__index = function(_, key)
			if key == "CurrentCamera" then
				return nil -- pas de caméra hors Roblox : échelle d'interface = 1
			end
			return wrap(Workspace)[key]
		end,
	}),
	TweenService = { Create = function() return tweenStub end },
	MarketplaceService = {
		PromptGamePassPurchaseFinished = stubSignal,
		PromptGamePassPurchase = function() end,
		PromptProductPurchase = function() end,
		GetProductInfo = function() return { PriceInRobux = 99 } end,
	},
	SoundService = wrap(dataModel:GetService("SoundService")),
	Lighting = wrap(dataModel:GetService("Lighting")),
	Debris = { AddItem = function() end },
	TextChatService = {},
	StarterGui = { SetCoreGuiEnabled = function() end },
	SocialService = {
		CanSendGameInviteAsync = function()
			return true
		end,
		PromptGameInvite = function() end,
	},
	UserInputService = {
		VREnabled = false,
		GamepadEnabled = false,
		KeyboardEnabled = true,
		TouchEnabled = false,
		JumpRequest = stubSignal,
		IsKeyDown = function()
			return false
		end,
		IsGamepadButtonDown = function()
			return false
		end,
	},
	HttpService = {
		JSONDecode = function(_, text)
			return serde.decode("json", text)
		end,
	},
}, {
	Instance = FakeInstance,
	Random = FakeRandom,
	task = {
		spawn = function() end, -- les boucles de fond ne sont pas lancées
		delay = function() end,
		defer = function() end,
		wait = function() end,
	},
})

local Hud, Panels, Notifications
step("client : initialisation de tous les contrôleurs", function()
	local State = clientLoad("client/Controllers/State")
	Hud = clientLoad("client/Controllers/Hud")
	Panels = clientLoad("client/Controllers/Panels")
	Notifications = clientLoad("client/Controllers/Notifications")
	State.init()
	Hud.init()
	Panels.init()
	clientLoad("client/Controllers/Effects").init()
	Notifications.init()
	clientLoad("client/Controllers/Pads").init()
	local Guide = clientLoad("client/Controllers/Guide")
	Guide.init()
	assert(Guide.hidden(nil, "running") and Guide.hidden(nil, "results"), "flèche cachée pendant les mini-jeux")
	assert(not Guide.hidden(nil, "idle") and not Guide.hidden(nil, "announce") and not Guide.hidden("", nil), "flèche visible le reste du temps")
	assert(Guide.hidden("build", "idle"), "flèche cachée pendant le tutoriel")
	clientLoad("client/Controllers/ChatTags").init()
	clientLoad("client/Controllers/Weapons").init()
	clientLoad("client/Controllers/DayNightController").init()
	clientLoad("client/Controllers/Ambience").init()
	clientLoad("client/Controllers/FilmLook").init()
	local DustDevils = clientLoad("client/Controllers/DustDevils")
	DustDevils.init()
	assert(DustDevils.count() == #DustDevils.Lanes, "tourbillons de poussière créés")
	clientLoad("client/Controllers/SkyController").init()
	clientLoad("client/Controllers/ReportPanel").init()
	clientLoad("client/Controllers/Jetpack").init()
	clientLoad("client/Controllers/RewardsPanel").init()
	clientLoad("client/Controllers/EventBanner").init()
	clientLoad("client/Controllers/SeasonPanel").init()
	clientLoad("client/Controllers/TutorialController").init()
end)

local function openAll(label: string)
	for _, name in { "Season", "Team", "Combat", "Research", "Recruit", "Shop", "Rebirth", "Settings", "Report" } do
		step(label .. " : fenêtre " .. name, function()
			Hud.open(name)
		end)
	end
	step(label .. " : notification", function()
		Notifications.show("Test de notification", "success")
		Notifications.show("Erreur", "error")
	end)
	step(label .. " : bulle d'aide", function()
		Hud.setHint("Prochain achat : Foreuse lunaire")
		Hud.refresh()
	end)
end

openAll("sans base")

-- simule une base active en duo, avec la fusée prête et une surcharge en cours
local plot = Workspace:FindFirstChild("Plots"):FindFirstChild("Plot1")
for key, value in {
	Status = "active", HostUserId = 1, PartnerUserId = 2, TeamName = "Testeur & Ami",
	Credits = 123456, IncomePerSec = 789, Multiplier = 1.8, Rebirths = 2,
	BoostUntil = os.time() + 300, OwnedCount = 23, CanRebirth = true, Theme = "gold",
	Vault = 5000, VaultCapacity = 5000, HasFlag = true,
	ResearchCurrent = "plasma", ResearchProgress = 1200, ResearchRate = 34, ResearchDone = "automation,optics,forcefields",
	Scientists = '[{"id":1,"kind":"ada"},{"id":2,"kind":"clara"},{"id":3,"kind":"zoe"},{"id":4,"kind":"inconnu"}]',
	Discovered = "ada,clara,zoe,leo",
} do
	plot:SetAttribute(key, value)
end
local arenaModel = Workspace:FindFirstChild("World"):FindFirstChild("Arena")
arenaModel:SetAttribute("OwnerPlotId", 1)
arenaModel:SetAttribute("CapturePlotId", 2)
arenaModel:SetAttribute("CaptureProgress", 0.4)
-- quelques bâtiments (armes et défenses débloquées) pour la fenêtre Combat
do
	local Items = serverLoad("shared/Items")
	local ModelLibrary = serverLoad("server/Services/ModelLibrary")
	local slot = { buildings = plot:FindFirstChild("Buildings") }
	for _, id in { "drill_1", "scan_1", "barrier_gate", "tower_1" } do
		ModelLibrary.buildItem(slot.buildings, roblox.CFrame.new(), Items.ById[id], roblox.Color3.new(1, 1, 1))
	end
	plot:FindFirstChild("Buildings"):FindFirstChild("tower_1"):SetAttribute("Destroyed", true)
end
attributes.Loot = 1500
attributes.Cosmetic_Trail = true
attributes.Pass_ThemeGold = true
attributes.PlotId = 1
attributes.Pass_DoubleCredits = true
fireAttribute("PlotId")
openAll("base duo")

step("largage : bannière et caisse", function()
	local Effects = clientLoad("client/Controllers/Effects")
	Effects.airdrop("Généreux", 123456, roblox.Vector3.new(10, 2, 10))
	Effects.airdrop("Généreux", 50, nil)
end)

step("boutons de téléportation", function()
	local gui = playerGui:FindFirstChild("BaseSpatialeUI")
	local travel = gui and gui:FindFirstChild("Travel")
	assert(travel and travel:FindFirstChild("Travel_base") and travel:FindFirstChild("Travel_shop"), "boutons de téléportation absents")
	attributes.TravelReadyAt = os.time() + 10
	Hud.refreshTravel()
	assert(string.find(travel:FindFirstChild("Travel_shop").Text, "s", 1, true), "compte à rebours absent")
	attributes.TravelReadyAt = 0
	Hud.refreshTravel()
	assert(travel:FindFirstChild("Travel_base").Text == "Ma base", "bouton Ma base")
end)

step("carte de recrutement d'un scientifique", function()
	local Effects = clientLoad("client/Controllers/Effects")
	Effects.revealScientist("leo", "Testeur", true)
	Effects.revealScientist("axel", "Testeur", false)
	Effects.revealScientist("omega", "", true)
	Effects.revealScientist("inconnu", "Testeur", true)
end)

step("animation d'ouverture des paquets (une par rareté)", function()
	local PackOpening = clientLoad("client/Controllers/PackOpening")
	local Research = clientLoad("shared/Research")
	local sounds = {}
	local function play(name)
		table.insert(sounds, name)
	end
	for _, rarity in Research.Rarities do
		local style = PackOpening.Styles[rarity.id]
		assert(style, "pas de mise en scène pour la rareté " .. rarity.id)
		local kind
		for _, scientist in Research.Scientists do
			if scientist.rarity == rarity.id then
				kind = scientist
				break
			end
		end
		-- animation complète
		table.clear(sounds)
		local scene = PackOpening.build(wrap(playerGui), kind.id, true, play)
		assert(scene, "scène non construite : " .. kind.id)
		local gui = playerGui:FindFirstChild("PackOpening")
		assert(gui and gui.DisplayOrder >= 50, "écran d'ouverture absent")
		assert(#scene.rays:GetChildren() == style.rays, rarity.id .. " : nombre de rayons")
		PackOpening.run(scene)
		assert(scene.revealed and scene.cardFace.Visible and not scene.cardBack.Visible, rarity.id .. " : carte retournée")
		assert(scene.newBadge and scene.newBadge.Visible, rarity.id .. " : badge « nouveau »")
		assert(scene.banner.TextTransparency == (if style.banner then 0 else 1), rarity.id .. " : bannière de rareté")
		assert(scene.raysSpinning == (style.rays > 0), rarity.id .. " : rayons")
		assert((scene.shine ~= nil) == style.shimmer, rarity.id .. " : reflet sur la carte")
		assert(table.find(sounds, "PackOpen"), rarity.id .. " : son de déchirure")
		local effects = #scene.effects:GetChildren()
		assert(effects >= style.sparkles + style.confetti + style.stars, rarity.id .. " : effets manquants")
		assert(scene.closed, rarity.id .. " : fermeture automatique")
		gui:Destroy()
		-- animation passée d'un clic
		scene = PackOpening.build(wrap(playerGui), kind.id, false, play)
		scene.skipped = true
		PackOpening.run(scene)
		assert(scene.revealed and scene.cardFace.Visible and scene.newBadge == nil, rarity.id .. " : passer l'animation montre la carte")
		assert(#scene.effects:GetChildren() == 0, rarity.id .. " : effets retirés après avoir passé")
		playerGui:FindFirstChild("PackOpening"):Destroy()
	end
	-- les styles montent en intensité avec la rareté
	local previous
	for _, rarity in Research.Rarities do
		local style = PackOpening.Styles[rarity.id]
		if previous then
			assert(style.shake > previous.shake and style.hold > previous.hold and style.sparkles >= previous.sparkles, rarity.id .. " : moins spectaculaire que la rareté d'avant")
		end
		previous = style
	end
	assert(PackOpening.build(wrap(playerGui), "inconnu", false) == nil, "scientifique inconnu ignoré")
end)

step("fenêtre Signaler un bug (joueur et créateur)", function()
	local ReportPanel = clientLoad("client/Controllers/ReportPanel")
	local gui = playerGui:FindFirstChild("BaseSpatialeUI")
	local modal = gui:FindFirstChild("Report")
	assert(modal, "fenêtre Signaler absente")
	assert(gui:FindFirstChild("Menu"):FindFirstChild("Report"), "bouton Signaler absent du menu")
	local content = modal:FindFirstChild("Content")
	local box = content:FindFirstChild("Message")
	local send = content:FindFirstChild("Footer"):FindFirstChild("Send")
	box.Text = "court"
	ReportPanel.refreshForm()
	assert(send:GetAttribute("Enabled") == false, "envoi bloqué pour un message trop court")
	box.Text = "Le tapis roulant se bloque près de la raffinerie"
	ReportPanel.refreshForm()
	assert(send:GetAttribute("Enabled") == true, "envoi possible")
	assert(string.find(content:FindFirstChild("Footer"):FindFirstChild("Counter").Text, "/ 500", 1, true), "compteur de caractères")
	attributes.ReportReadyAt = os.time() + 30
	ReportPanel.refreshForm()
	assert(send:GetAttribute("Enabled") == false and content:FindFirstChild("Cooldown").Visible, "attente entre deux envois")
	attributes.ReportReadyAt = nil
	-- section du créateur
	assert(not content:FindFirstChild("Admin").Visible, "rapports cachés aux joueurs")
	attributes.IsAdmin = true
	ReportPanel.setReports({
		{ id = "a", kind = "bug", text = "Le tapis se bloque", name = "Bob", userId = 2, time = os.time(), placeVersion = 42, device = "mobile", plotId = 2 },
		{ id = "b", kind = "idea", text = "Ajouter des animaux", name = "Carl", userId = 3, time = os.time(), placeVersion = 42, device = "pc" },
	}, 2)
	local admin = content:FindFirstChild("Admin")
	assert(admin.Visible, "rapports visibles pour le créateur")
	local count = 0
	for _, child in admin:FindFirstChild("List"):GetChildren() do
		if child.Name == "Report" then
			count += 1
			assert(child:FindFirstChild("Delete"), "bouton Traité")
		end
	end
	assert(count == 2, "2 rapports affichés")
	ReportPanel.setReports({}, 0)
	attributes.IsAdmin = nil
	box.Text = ""
end)

-- la boutique avec de faux identifiants de produits
step("boutique avec articles configurés", function()
	local Monetization = clientLoad("shared/Monetization")
	for i, pass in Monetization.Passes do
		pass.id = 1000 + i
	end
	for i, product in Monetization.Products do
		product.id = 2000 + i
	end
	Hud.open("Shop")
	Hud.open("Settings")
	attributes.StarterPackBought = true
	Hud.open("Shop")
end)

step("vengeance : bouton et éclair", function()
	local gui = playerGui:FindFirstChild("BaseSpatialeUI")
	local button = gui and gui:FindFirstChild("Revenge")
	assert(button, "bouton de vengeance absent")
	Hud.refreshRevenge()
	assert(not button.Visible, "bouton masqué sans élimination")
	attributes.RevengeTarget = "Bob"
	attributes.RevengeUntil = os.time() + 90
	Hud.refreshRevenge()
	assert(button.Visible, "bouton visible après une élimination")
	assert(string.find(button.Text, "Bob", 1, true) and string.find(button.Text, "1:30", 1, true), "texte du bouton : " .. button.Text)
	attributes.RevengeUntil = os.time() - 1
	Hud.refreshRevenge()
	assert(not button.Visible, "bouton masqué après la fenêtre")
	attributes.RevengeTarget = nil
	attributes.RevengeUntil = nil
	for _, d in gui:GetDescendants() do
		if d:IsA("TextLabel") and d.Text == "Vengeance" then
			error("la vengeance ne doit pas être listée dans la boutique")
		end
	end
	local Effects = clientLoad("client/Controllers/Effects")
	Effects.revenge(roblox.Vector3.new(20, 3, 20), "Alice", "Bob")
end)

step("ciel animé : vaisseaux et étoiles filantes", function()
	local Sky = clientLoad("client/Controllers/SkyController")
	local folder = Workspace:FindFirstChild("SkyAnimations")
	assert(folder, "dossier des animations du ciel absent")
	local ships, _ = Sky.counts()
	assert(ships == 7, "7 vaisseaux attendus, obtenu " .. ships)
	local first = wrap(folder:GetChildren()[1])
	local before = first:GetPivot().Position
	for _ = 1, 600 do -- 60 s d'animation
		Sky.step(0.1)
	end
	local after = first:GetPivot().Position
	assert((after - before).Magnitude > 20, "les vaisseaux ne bougent pas")
	assert(after.Y > 60, "vaisseau trop bas : " .. after.Y)
	local _, stars = Sky.counts()
	assert(stars <= 12, "les étoiles filantes ne disparaissent pas (" .. stars .. ")")
	Sky.spawnShootingStar()
	local _, more = Sky.counts()
	assert(more == stars + 1, "étoile filante non créée")
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") then
			assert(not d.CanCollide and not d.CanQuery, "pièce du ciel tangible : " .. d:GetFullName())
		end
	end
	local trails = 0
	for _, d in folder:GetDescendants() do
		if d:IsA("Trail") then
			trails += 1
		end
	end
	assert(trails >= 7, "traînées des réacteurs absentes")
end)

step("armures et jet pack sur un vrai personnage", function()
	local Gear = serverLoad("shared/Gear")
	local GearModels = serverLoad("server/Services/GearModels")
	local function character(r15: boolean)
		local model = RealInstance.new("Model")
		local function limb(name: string, size, y: number, x: number)
			local p = RealInstance.new("Part")
			p.Name = name
			p.Size = size
			p.CFrame = roblox.CFrame.new(x, y, 0)
			p.Parent = model
			return p
		end
		if r15 then
			limb("UpperTorso", roblox.Vector3.new(2, 1.6, 1), 4, 0)
			limb("LeftUpperArm", roblox.Vector3.new(1, 1.2, 1), 4, -1.5)
			limb("RightUpperArm", roblox.Vector3.new(1, 1.2, 1), 4, 1.5)
		else
			limb("Torso", roblox.Vector3.new(2, 2, 1), 4, 0)
			limb("Left Arm", roblox.Vector3.new(1, 2, 1), 4, -1.5)
			limb("Right Arm", roblox.Vector3.new(1, 2, 1), 4, 1.5)
		end
		return model
	end
	for _, r15 in { true, false } do
		for _, armor in Gear.Armors do
			local model = character(r15)
			local built = GearModels.armor(model, armor)
			assert(built and built.Parent == model and built:GetAttribute("ArmorId") == armor.id, "armure " .. armor.id .. " construite")
			local parts = 0
			for _, child in built:GetDescendants() do
				if child:IsA("BasePart") then
					parts += 1
					assert(not child.CanCollide and child.Massless and not child.CanQuery, "pièce d'armure sans collision ni masse")
					assert(child:FindFirstChildOfClass("WeldConstraint"), "pièce d'armure soudée")
				end
			end
			assert(parts >= 8, "armure complète avec épaulières (" .. parts .. " pièces)")
		end
		local model = character(r15)
		local pack = GearModels.jetpack(model)
		assert(pack and pack.Name == "Jetpack" and pack.Parent == model, "jet pack construit")
		local flames = 0
		for _, child in pack:GetDescendants() do
			if child:IsA("ParticleEmitter") then
				flames += 1
				assert(not child.Enabled, "flammes éteintes au départ")
			elseif child:IsA("BasePart") then
				assert(not child.CanCollide and child.Massless, "pièce de jet pack sans collision ni masse")
			end
		end
		assert(flames == 2, "deux tuyères")
	end
	assert(GearModels.armor(RealInstance.new("Model"), Gear.Armors[1]) == nil, "pas d'armure sans torse")
	-- vol côté client
	local Jetpack = clientLoad("client/Controllers/Jetpack")
	local config = Gear.Jetpack
	local gauge = playerGui:FindFirstChild("JetpackGauge")
	assert(gauge and gauge:FindFirstChild("Gauge"), "jauge de carburant créée")
	Jetpack.update(0.1)
	assert(not gauge:FindFirstChild("Gauge").Visible, "jauge cachée sans jet pack")
	local base = { fuel = config.fuel, held = true, airborne = true, altitude = 5, allowed = true }
	local fuel, thrust = Jetpack.step(base, 0.5)
	assert(thrust and math.abs(fuel - (config.fuel - 0.5)) < 1e-6, "la poussée consomme du carburant")
	local function with(changes)
		local state = table.clone(base)
		for key, value in changes do
			state[key] = value
		end
		return state
	end
	assert(not select(2, Jetpack.step(with({ held = false }), 0.1)), "pas de poussée sans Saut")
	assert(not select(2, Jetpack.step(with({ allowed = false }), 0.1)), "pas de poussée avec un butin")
	assert(not select(2, Jetpack.step(with({ fuel = 0 }), 0.1)), "pas de poussée sans carburant")
	assert(not select(2, Jetpack.step(with({ altitude = config.maxHeight }), 0.1)), "plafond d'altitude")
	assert(select(2, Jetpack.step(with({ altitude = config.maxHeight + 5, ceiling = 38 }), 0.1)), "plafond relevé pendant la Course au jet pack")
	assert(not select(2, Jetpack.step(with({ altitude = 38, ceiling = 38 }), 0.1)), "plafond de la course")
	assert(not select(2, Jetpack.step(with({ airborne = false }), 0.1)), "pas de poussée au sol (le saut décolle)")
	local refill = Jetpack.step(with({ fuel = 0, airborne = false, held = false }), config.recharge / 2)
	assert(math.abs(refill - config.fuel / 2) < 1e-6, "recharge au sol")
	assert(Jetpack.step(with({ fuel = config.fuel, airborne = false, held = false }), 10) == config.fuel, "réservoir plafonné")
	assert(Jetpack.step(with({ fuel = 1, held = false }), 1) == 1, "pas de recharge en l'air")
	-- vol complet : jamais plus de `fuel` secondes de poussée d'affilée
	local state = with({})
	local burned = 0
	for _ = 1, 400 do
		local nextFuel, on = Jetpack.step(state, 1 / 60)
		state.fuel = nextFuel
		if on then
			burned += 1 / 60
		end
	end
	assert(math.abs(burned - config.fuel) < 0.05, "durée de vol = réservoir")
end)

step("récompenses, événements et titres", function()
	local RewardsPanel = clientLoad("client/Controllers/RewardsPanel")
	local EventBanner = clientLoad("client/Controllers/EventBanner")
	local Rewards = clientLoad("shared/Rewards")
	local Events = clientLoad("shared/Events")
	local gui = playerGui:FindFirstChild("BaseSpatialeUI")
	local menuButton = gui:FindFirstChild("Menu"):FindFirstChild("Rewards")
	assert(menuButton and menuButton:FindFirstChild("Badge"), "bouton Récompenses avec pastille")
	local modal = gui:FindFirstChild("Rewards")
	assert(modal, "fenêtre Récompenses absente")
	local content = modal:FindFirstChild("Content")
	local calendar = content:FindFirstChild("Calendar")
	local cards = 0
	for _, child in calendar:GetChildren() do
		if string.match(child.Name, "^Day%d$") then
			cards += 1
		end
	end
	assert(cards == #Rewards.Daily, "7 jours dans le calendrier")
	attributes.DailyStreak = 0
	attributes.DailyLastDay = -1
	attributes.PlaytimeDay = Rewards.dayIndex(os.time())
	attributes.PlaytimeSeconds = 6 * 60
	attributes.PlaytimeClaimed = 0
	attributes.ReferralCount = 2
	attributes.PendingRewards = 1
	RewardsPanel.refresh()
	assert(RewardsPanel.hasClaimable(), "récompense du jour disponible")
	local claim = content:FindFirstChild("ClaimDaily")
	if clientLoad("client/Controllers/State").plot then
		assert(claim.Text == "Récupérer le jour 1" and claim:GetAttribute("Enabled") ~= false, "bouton Récupérer le jour 1")
	else
		assert(string.find(claim.Text, "base", 1, true), "sans base : bouton qui l'explique (" .. claim.Text .. ")")
	end
	local gift1 = content:FindFirstChild("Gift1"):FindFirstChild("Claim")
	local gift2 = content:FindFirstChild("Gift2"):FindFirstChild("Claim")
	assert(not string.find(gift1.Text, "dans", 1, true), "premier cadeau prêt")
	assert(string.find(gift2.Text, "dans", 1, true) and gift2:GetAttribute("Enabled") == false, "cadeau suivant verrouillé")
	attributes.DailyStreak = 3
	attributes.DailyLastDay = Rewards.dayIndex(os.time())
	attributes.PlaytimeClaimed = 1
	RewardsPanel.refresh()
	assert(string.find(claim.Text, "Prochaine", 1, true) and claim:GetAttribute("Enabled") == false, "déjà récupérée aujourd'hui")
	assert(not RewardsPanel.hasClaimable(), "plus rien à récupérer")
	assert(calendar:FindFirstChild("Day3"):FindFirstChild("Check").Visible, "jour 3 coché")
	assert(not calendar:FindFirstChild("Day4"):FindFirstChild("Check").Visible, "jour 4 pas encore")
	assert(RewardsPanel.shortText(Rewards.Daily[7]) ~= "", "texte court des récompenses")
	-- bandeau des événements, pour chaque phase
	local arena = RealInstance.new("Model")
	local now = 5000
	arena:SetAttribute("EventPhase", "idle")
	arena:SetAttribute("EventNextAt", now + 754)
	assert(string.find(EventBanner.describe(arena, now).header, "12:34", 1, true), "compte à rebours du prochain événement")
	arena:SetAttribute("EventPhase", "announce")
	arena:SetAttribute("EventId", "goldflag")
	arena:SetAttribute("EventStartsAt", now + 42)
	local view = EventBanner.describe(arena, now)
	assert(string.find(view.header, "Drapeau d'or", 1, true) and string.find(view.header, "0:42", 1, true), "annonce")
	arena:SetAttribute("EventPhase", "running")
	arena:SetAttribute("EventEndsAt", now + 100)
	arena:SetAttribute("EventScores", Events.encodeScores({ [1] = 4, [2] = 9, [3] = 4 }))
	arena:SetAttribute("EventInfo", "🏴 Bob porte le drapeau d'or")
	view = EventBanner.describe(arena, now)
	assert(view.scores[1].id == 2 and view.scores[2].id == 1 and view.scores[3].id == 3, "classement trié")
	assert(view.info and string.find(view.info, "Bob", 1, true), "info du moment")
	arena:SetAttribute("EventPhase", "results")
	arena:SetAttribute("ChampionNames", "Alice & Bob")
	assert(string.find(EventBanner.describe(arena, now).header, "Alice & Bob gagnent", 1, true), "résultats")
	-- podium et meilleur joueur
	arena:SetAttribute("EventResult", "Bob gagne")
	arena:SetAttribute("EventMVP", "Bob")
	arena:SetAttribute("EventMVPScore", 9)
	view = EventBanner.describe(arena, now)
	assert(view.header == "Bob gagne" and view.medals and view.scores[1].id == 2, "résultats : podium")
	assert(view.info and string.find(view.info, "Meilleur joueur : Bob", 1, true), "résultats : meilleur joueur")
	EventBanner.refresh()
	local podiumRow = gui:FindFirstChild("EventBanner"):FindFirstChild("Row1")
	-- (le bandeau réel lit l'Arène du monde ; on vérifie surtout que l'affichage ne casse pas)
	assert(podiumRow ~= nil, "lignes du podium")
	-- défi solo et points doublés
	arena:SetAttribute("EventPhase", "announce")
	arena:SetAttribute("EventId", "rings")
	arena:SetAttribute("EventSolo", 25)
	view = EventBanner.describe(arena, now)
	assert(view.info and string.find(view.info, "Défi solo", 1, true), "annonce d'un défi solo")
	arena:SetAttribute("EventPhase", "running")
	arena:SetAttribute("EventRush", true)
	arena:SetAttribute("EventInfo", "")
	view = EventBanner.describe(arena, now)
	assert(view.info and string.find(view.info, "Points ×2", 1, true) and string.find(view.info, "Objectif 25", 1, true), "points doublés et objectif affichés")
	arena:SetAttribute("EventPhase", "results")
	arena:SetAttribute("EventResult", "Défi réussi · 27 / 25")
	view = EventBanner.describe(arena, now)
	assert(view.header == "Défi réussi · 27 / 25" and not view.medals, "résultat du défi solo")
	local EffectsModule = clientLoad("client/Controllers/Effects")
	assert(EffectsModule.pointsText(1) == "+1 pt" and EffectsModule.pointsText(1.5) == "+1,5 pts" and EffectsModule.pointsText(6) == "+6 pts", "points affichés au ramassage")
	assert(EventBanner.clockText(3725) == "1:02:05" and EventBanner.clockText(65) == "1:05", "format des durées")
	assert(gui:FindFirstChild("EventBanner"), "bandeau des événements affiché")
	-- titre au-dessus de la tête
	local TitleService = serverLoad("server/Services/TitleService")
	local character = RealInstance.new("Model")
	local head = RealInstance.new("Part")
	head.Name = "Head"
	head.Parent = character
	local tag = TitleService.buildTag(character, "⚔️ Gladiateurs de l'Arène", roblox.Color3.fromRGB(255, 200, 60))
	assert(tag and tag.Parent == head and tag:FindFirstChild("Title").Text == "⚔️ Gladiateurs de l'Arène", "titre au-dessus de la tête")
	TitleService.buildTag(character, "🤝 Ambassadeur", roblox.Color3.fromRGB(120, 220, 255))
	local count = 0
	for _, child in head:GetChildren() do
		if child.Name == "TitleTag" then
			count += 1
		end
	end
	assert(count == 1, "un seul titre à la fois")
end)

step("passe de saison et ambiance de Noël", function()
	local Season = clientLoad("shared/Season")
	local SeasonPanel = clientLoad("client/Controllers/SeasonPanel")
	local gui = playerGui:FindFirstChild("BaseSpatialeUI")
	local menuButton = gui:FindFirstChild("Menu"):FindFirstChild("Season")
	assert(menuButton and menuButton:FindFirstChild("Badge"), "bouton Saison avec pastille")
	local modal = gui:FindFirstChild("Season")
	assert(modal, "fenêtre Saison absente")
	local content = modal:FindFirstChild("Content")
	local function find(name: string): any
		local found = content:FindFirstChild(name, true)
		assert(found, "élément du passe absent : " .. name)
		return found
	end
	for tier = 1, Season.Current.tiers do
		local column = find("Tier" .. tier)
		for _, cardName in { "Free", "Premium" } do
			local card = column:FindFirstChild(cardName)
			assert(card and card:FindFirstChild("Preview") and card:FindFirstChild("Caption") and card:FindFirstChild("Badge"), "palier " .. tier .. " : case " .. cardName)
		end
	end
	for index = 1, Season.QuestsPerDay do
		find("daily" .. index)
	end
	for index = 1, Season.QuestsPerWeek do
		find("weekly" .. index)
	end
	local calendarCards = 0
	for _, child in find("CalendarGrid"):GetChildren() do
		if string.match(child.Name, "^Day%d+$") then
			calendarCards += 1
		end
	end
	assert(calendarCards == #Season.Calendar.rewards, "12 jours dans le calendrier de Noël")
	for _, pageName in { "Pass", "Quests", "Calendar", "Wardrobe" } do
		assert(find("Tab_" .. pageName), "onglet " .. pageName)
	end
	-- état du joueur : 3 paliers, palier 1 gratuit récupéré, un défi terminé, traînée de flocons portée
	attributes.SeasonStars = Season.Current.starsPerTier * 3 + 10
	attributes.SeasonPremium = false
	attributes.SeasonClaimed = "f1"
	attributes.SeasonCalendar = ""
	attributes.SeasonQuests = serde.encode("json", {
		daily = {
			{ id = "d_build", text = "Achète 5 constructions ou décorations", progress = 5, target = 5, stars = 60, done = true },
			{ id = "d_meteor", text = "Récolte 3 météorites", progress = 1, target = 3, stars = 60, done = false },
			{ id = "d_kill", text = "Élimine 3 adversaires", progress = 0, target = 3, stars = 70, done = false },
		},
		weekly = {
			{ id = "w_raid", text = "Pille 5 bases ennemies", progress = 2, target = 5, stars = 400, done = false },
		},
	})
	attributes.Cosmetic_snowTrail = true
	attributes.Equip_trail = "snowTrail"
	SeasonPanel.refresh()
	local claim = find("ClaimAll")
	assert(string.find(claim.Text, "(2)", 1, true), "deux récompenses gratuites à récupérer (" .. claim.Text .. ")")
	assert(SeasonPanel.hasClaimable(), "pastille : récompense disponible")
	local function state(tier: number, cardName: string): string
		return find("Tier" .. tier):FindFirstChild(cardName):GetAttribute("State")
	end
	assert(state(1, "Free") == "claimed", "palier 1 gratuit coché")
	assert(find("Tier1"):FindFirstChild("Free"):FindFirstChild("Badge").Text == "✓", "pastille ✓")
	assert(state(1, "Premium") == "locked", "premium verrouillé sans le passe")
	assert(state(2, "Free") == "claimable", "palier 2 à récupérer")
	assert(state(4, "Free") == "future" and state(4, "Premium") == "future", "palier 4 pas encore atteint")
	-- les récompenses à venir s'affichent en ombre (silhouette), les autres en couleur
	local futurePreview = find("Tier4"):FindFirstChild("Free"):FindFirstChild("Preview")
	assert(string.find(futurePreview:GetAttribute("PreviewState"), "#sil", 1, true), "silhouette pour un palier à venir")
	assert(futurePreview:FindFirstChildOfClass("Model"), "modèle 3D de la silhouette")
	for _, part in futurePreview:FindFirstChildOfClass("Model"):GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			assert(part.Color == roblox.Color3.new(1, 1, 1), "silhouette : pièces unies")
		end
	end
	local reachedPreview = find("Tier2"):FindFirstChild("Free"):FindFirstChild("Preview")
	assert(not string.find(reachedPreview:GetAttribute("PreviewState"), "#sil", 1, true), "palier atteint en couleur")
	assert(find("Tier4"):FindFirstChild("Free"):FindFirstChild("Caption").Text == "?", "légende cachée pour un palier à venir")
	-- grand prix : skin Atelier (gratuit) et Père Noël Quantique (premium) en ombre
	local grand = find("GrandPrize")
	local grandStates = {}
	for _, viewport in grand:GetDescendants() do
		if viewport:IsA("ViewportFrame") then
			table.insert(grandStates, viewport:GetAttribute("PreviewState"))
		end
	end
	table.sort(grandStates)
	assert(grandStates[1] == "cosmetic_workshopTheme#sil" and grandStates[2] == "scientist_santa#sil", "grand prix en ombre : " .. table.concat(grandStates, ", "))
	-- défis et objets
	assert(find("daily1"):FindFirstChild("Status").Text == "+60 ⭐ ✓", "défi terminé affiché")
	assert(string.find(find("daily2"):FindFirstChild("Status").Text, "1 / 3", 1, true), "progression d'un défi")
	assert(find("weekly1").Visible and not find("weekly2").Visible, "défis de la semaine affichés selon les données")
	assert(string.find(find("Tab_Quests").Text, "1/3", 1, true), "onglet des défis : 1/3")
	local trailRow = find("Wardrobe_snowTrail")
	assert(trailRow.Visible and trailRow:FindFirstChild("Toggle").Text == "Retirer", "traînée de flocons portée")
	assert(not find("Wardrobe_santaArmor").Visible, "objet pas encore obtenu caché")
	-- onglets
	SeasonPanel.showPage("Quests")
	assert(find("Quests").Visible and not find("Pass").Visible, "onglet Défis affiché")
	SeasonPanel.showPage("Pass")
	assert(find("Pass").Visible and not find("Quests").Visible, "retour au passe")
	attributes.SeasonPremium = true
	SeasonPanel.refresh()
	assert(string.find(claim.Text, "(5)", 1, true), "avec premium : 2 gratuites + 3 premium (" .. claim.Text .. ")")
	assert(state(1, "Premium") == "claimable", "premium récupérable avec le passe")
	assert(not find("BuyPass").Visible, "bouton d'achat masqué avec le passe")
	attributes.SeasonClaimed = "f1,f2,f3,p1,p2,p3"
	SeasonPanel.refresh()
	assert(string.find(claim.Text, "Rien", 1, true) and claim:GetAttribute("Enabled") == false, "plus rien à récupérer")
	-- tout le passe atteint : le grand prix se dévoile
	attributes.SeasonStars = Season.Current.starsPerTier * Season.Current.tiers
	SeasonPanel.refresh()
	for _, viewport in grand:GetDescendants() do
		if viewport:IsA("ViewportFrame") then
			assert(not string.find(viewport:GetAttribute("PreviewState"), "#sil", 1, true), "grand prix dévoilé au palier 30")
		end
	end
	attributes.SeasonStars = Season.Current.starsPerTier * 3 + 10
	SeasonPanel.refresh()
	assert(SeasonPanel.describe(Season.Premium[30]) ~= "" and string.find(SeasonPanel.describe(Season.Premium[30]), "Père Noël Quantique", 1, true), "récompense finale décrite")
	Hud.open("Season")

	-- skins de saison sur un vrai personnage (R15 et R6)
	local Gear = serverLoad("shared/Gear")
	local GearModels = serverLoad("server/Services/GearModels")
	for _, torsoName in { "UpperTorso", "Torso" } do
		local model = RealInstance.new("Model")
		local torso = RealInstance.new("Part")
		torso.Name = torsoName
		torso.Size = roblox.Vector3.new(2, 1.8, 1)
		torso.Parent = model
		local armor = GearModels.armor(model, Gear.Armors[2], "santaArmor")
		assert(armor and armor:GetAttribute("Skin") == "santaArmor", "armure du Père Noël construite")
		assert(armor:FindFirstChild("Collar") and armor:FindFirstChild("Buckle"), "col et ceinture du Père Noël")
		assert(armor:FindFirstChild("Chest").Material == roblox.Enum.Material.Fabric, "armure en tissu rouge")
		local pack = GearModels.jetpack(model, "sleighJetpack")
		assert(pack and pack:GetAttribute("Skin") == "sleighJetpack", "jet pack traîneau construit")
		local bells, flames = 0, 0
		for _, child in pack:GetDescendants() do
			if child.Name == "Bell" then
				bells += 1
			elseif child:IsA("ParticleEmitter") then
				flames += 1
			end
			if child:IsA("BasePart") then
				assert(not child.CanCollide and child.Massless and not child.CanQuery, "pièce du traîneau sans collision")
			end
		end
		assert(bells == 2 and flames == 2, "clochettes et tuyères du traîneau")
		for _, child in armor:GetDescendants() do
			if child:IsA("BasePart") then
				assert(not child.CanCollide and child.Massless and not child.CanQuery, "pièce d'armure de saison sans collision")
			end
		end
	end
	-- traînée de flocons
	local CosmeticService = serverLoad("server/Services/CosmeticService")
	local character = RealInstance.new("Model")
	local root = RealInstance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Parent = character
	local cosmetic = { Cosmetic_Trail = true, Equip_trail = "snowTrail" }
	local fake = { Character = character, GetAttribute = function(_, key) return cosmetic[key] end }
	CosmeticService.apply(fake :: any)
	assert(root:FindFirstChild("CosmicTrail"):GetAttribute("Style") == "snow", "traînée de flocons")
	assert(root:FindFirstChild("CosmicTrailBottom"):FindFirstChild("SnowFlakes"), "flocons derrière le joueur")
	cosmetic.Equip_trail = ""
	CosmeticService.apply(fake :: any)
	assert(root:FindFirstChild("CosmicTrail"):GetAttribute("Style") == "cosmic", "retour à la traînée cosmique")
	local trails = 0
	for _, child in root:GetChildren() do
		if child:IsA("Trail") then
			trails += 1
		end
	end
	assert(trails == 1, "une seule traînée à la fois")

	-- décor de Noël sur la vraie carte
	local SeasonDecor = serverLoad("server/Services/SeasonDecor")
	local Config = serverLoad("shared/Config")
	local world = Workspace:FindFirstChild("World")
	local decor = SeasonDecor.build(world)
	assert(SeasonDecor.build(world) == decor, "décor posé une seule fois")
	local tree = decor:FindFirstChild("HoloTree")
	assert(tree and tree:FindFirstChild("Star"), "sapin hologramme avec son étoile")
	local hx, hz = Config.hubCenter()
	local treePosition = SeasonDecor.treePosition()
	local fromHub = roblox.Vector3.new(treePosition.X - hx, 0, treePosition.Z - hz).Magnitude
	assert(fromHub < Config.HubRadius - 10 and fromHub > 12, "sapin dans la station, loin du point d'apparition")
	for _, part in tree:GetDescendants() do
		if part:IsA("BasePart") and part.Name ~= "Pedestal" then
			assert(not part.CanCollide and not part.CanQuery, "le sapin hologramme ne bloque ni les joueurs ni les tirs")
		end
	end
	local rocks, caps = 0, #decor:FindFirstChild("SnowCaps"):GetChildren()
	for _, part in world:GetDescendants() do
		if part:IsA("BasePart") and (part.Name == "Rock" or part.Name == "SpireTop") then
			rocks += 1
		end
	end
	assert(rocks > 0 and caps == rocks, "neige sur chaque rocher (" .. caps .. "/" .. rocks .. ")")
	-- décorations en plus : présentes, sans collision, transparentes aux tirs
	local function count(folder: string, name: string): number
		local n = 0
		for _, d in decor:FindFirstChild(folder):GetDescendants() do
			if d.Name == name then
				n += 1
			end
		end
		return n
	end
	local plotCount = #Workspace:FindFirstChild("Plots"):GetChildren()
	assert(count("CandyCanes", "Wreath") >= plotCount * 2 * 2 * 10, "couronnes sur les portails des bases")
	assert(count("CandyCanes", "CandyStripe") > plotCount * 12, "sucres d'orge sur piliers et lampadaires")
	assert(count("FenceLights", "Bulb") > plotCount * 40, "guirlandes sur les clôtures : " .. count("FenceLights", "Bulb"))
	-- neige au sol : le sable des plaques devient de la neige dans le Terrain
	local function replaced(from: string, to: string): number
		local n = 0
		for _, r in terrainLog.replaced do
			if r.from == from and r.to == to then
				n += 1
			end
		end
		return n
	end
	local PlanetTerrain = serverLoad("server/Services/PlanetTerrain")
	assert(replaced("Sand", "Snow") >= 20 and count("SnowGround", "SmallTree") >= 6, string.format("neige et sapins au sol (%d, %d)", replaced("Sand", "Snow"), count("SnowGround", "SmallTree")))
	assert(replaced("Rock", "Snow") + replaced("Basalt", "Snow") == #PlanetTerrain.features, "neige sur chaque gros rocher et aiguille")
	for _, cell in PlanetTerrain.snowCells do
		for _, plot in Workspace:FindFirstChild("Plots"):GetChildren() do
			local rel = plot.PrimaryPart.CFrame:PointToObjectSpace(roblox.Vector3.new(cell.X, 0, cell.Z))
			local reach = PlanetTerrain.SnowCell * 0.75
			assert(not (math.abs(rel.X) < Config.PlotSize.x / 2 + reach and math.abs(rel.Z) < Config.PlotSize.z / 2 + reach), "plaque de neige sur une base")
		end
	end
	assert(count("HubShopDecor", "Snowman") == 2 and count("HubShopDecor", "GiftPile") == 4, "bonshommes de neige et cadeaux")
	local decorParts = 0
	for _, d in decor:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "Pedestal" then
			decorParts += 1
			assert(not d.CanCollide and not d.CanQuery and not d.CanTouch, "décor de Noël bloquant : " .. d.Name)
		end
	end
	print(("décor de Noël : %d pièces"):format(decorParts))
	-- aucune décoration au sol ne tombe sur un bouton d'achat, ni sur le point d'apparition
	local hub = roblox.Vector3.new(hx, 0, hz)
	for _, folderName in { "SnowGround", "HubShopDecor" } do
		for _, d in decor:FindFirstChild(folderName):GetDescendants() do
			if d:IsA("BasePart") then
				local flat = roblox.Vector3.new(d.CFrame.Position.X, 0, d.CFrame.Position.Z)
				assert((flat - hub).Magnitude > 12, "décor sur le point d'apparition")
				for _, plot in Workspace:FindFirstChild("Plots"):GetChildren() do
					local rel = plot.PrimaryPart.CFrame:PointToObjectSpace(d.CFrame.Position)
					local inside = math.abs(rel.X) < Config.PlotSize.x / 2 + 2 and math.abs(rel.Z) < Config.PlotSize.z / 2 + 2
					assert(not inside, "décor de Noël posé dans une base : " .. d.Name)
				end
				local sx, sz = Config.shopCenter()
				assert((flat - roblox.Vector3.new(sx, 0, sz)).Magnitude > Config.Shop.radius + 1, "décor sur la boutique")
			end
		end
	end
	local snowed = replaced("Sand", "Snow")
	SeasonDecor.remove(world)
	assert(world:FindFirstChild("SeasonDecor") == nil, "décor de Noël retiré")
	assert(replaced("Snow", "Sand") == snowed, "neige du sol retirée")
	assert(replaced("Snow", "Rock") + replaced("Snow", "Basalt") == #PlanetTerrain.features, "neige des rochers retirée")
	-- au retrait, les rochers d'abord (sinon leur neige deviendrait du sable)
	local firstRock, lastRock, firstSand = math.huge, 0, math.huge
	for k, r in terrainLog.replaced do
		if r.from == "Snow" and r.to ~= "Sand" then
			firstRock = math.min(firstRock, k)
			lastRock = math.max(lastRock, k)
		elseif r.from == "Snow" and r.to == "Sand" then
			firstSand = math.min(firstSand, k)
		end
	end
	assert(lastRock < firstSand, "neige des rochers retirée avant celle du sol")

	-- traîneau du Père Noël et neige dans le ciel
	local Sky = clientLoad("client/Controllers/SkyController")
	local folder = Workspace:FindFirstChild("SkyAnimations")
	Sky.setChristmas(true)
	local sleigh = folder:FindFirstChild("SantaSleigh")
	assert(sleigh and folder:FindFirstChild("SnowEmitter"), "traîneau et neige pendant la saison")
	local reindeer = 0
	for _, part in sleigh:GetDescendants() do
		if part:IsA("BasePart") then
			assert(not part.CanCollide and not part.CanQuery, "traîneau intangible")
			if part.Name == "Reindeer" then
				reindeer += 1
			end
		end
	end
	assert(reindeer == 4, "quatre rennes-robots")
	local body = sleigh.PrimaryPart
	local before = body.CFrame.Position
	for _ = 1, 100 do
		Sky.step(0.1)
	end
	local after = body.CFrame.Position
	assert((after - before).Magnitude > 5 and after.Y > 80, "le traîneau vole dans le ciel")
	local ships = Sky.counts()
	assert(ships == 7, "toujours 7 vaisseaux")
	Sky.setChristmas(false)
	assert(folder:FindFirstChild("SantaSleigh") == nil and folder:FindFirstChild("SnowEmitter") == nil, "plus de traîneau après la saison")
end)

step("écran de chargement", function()
	local LoadingScreen = clientLoad("first/LoadingScreen")
	-- étapes : monde, 5 bases et interface sont prêts ; textures et sons pas encore téléchargés
	local done = LoadingScreen.completedStages()
	assert(done == 4, "4 étapes terminées attendues, obtenu " .. done)
	local preloadIndex = 0
	for i, stage in LoadingScreen.Stages do
		if stage.progress then
			preloadIndex = i
		end
	end
	assert(preloadIndex == 5 and LoadingScreen.Stages[6].label == "Arrivée de ton astronaute", "textures et sons juste avant le personnage")
	assert(LoadingScreen.Preload.started and not LoadingScreen.Preload.finished, "téléchargement lancé une fois la carte et l'interface arrivées")
	assert(LoadingScreen.MIN_TIME >= 6 and LoadingScreen.SKIP_AFTER <= 4 and LoadingScreen.TIMEOUT >= 90, "écran plus long, toujours passable")
	-- téléchargement simulé : l'écran attend la fin, avec un avancement réel
	local Sounds = clientLoad("shared/Sounds")
	LoadingScreen.SoundsModule = Sounds
	local received: { any } = {}
	local midway = -1
	LoadingScreen.ContentProvider = {
		RequestQueueSize = 3,
		PreloadAsync = function(self, list, callback)
			received = list
			callback("a", roblox.Enum.AssetFetchStatus.Success)
			callback("b", roblox.Enum.AssetFetchStatus.Failure)
			midway = LoadingScreen.preloadProgress()
			self.RequestQueueSize = 0
		end,
	}
	assert(LoadingScreen.preloadProgress() == 0, "rien de reçu au départ")
	LoadingScreen.preload()
	assert(math.abs(midway - 0.4) < 1e-6, "avancement = reçus / (reçus + en attente) : " .. midway)
	assert(LoadingScreen.Preload.finished and LoadingScreen.preloadProgress() == 1, "téléchargement terminé")
	assert(LoadingScreen.completedStages() == 5, "étape des textures cochée, personnage encore attendu")
	local hasMusic, hasImage = false, false
	for _, item in received do
		if type(item) == "string" and item == LoadingScreen.BackgroundImage then
			hasImage = true
		elseif type(item) ~= "string" and item.ClassName == "Sound" and item.SoundId == Sounds.Music.Game.id then
			hasMusic = true
		end
	end
	assert(hasMusic and hasImage, "sons du jeu et image de fond dans la liste à télécharger")
	assert(#LoadingScreen.soundIds() >= 10, "tous les sons du catalogue")
	-- une erreur de téléchargement ne bloque pas l'écran
	LoadingScreen.Preload = { started = false, finished = false, done = 0, total = 0 }
	LoadingScreen.ContentProvider = {
		RequestQueueSize = 0,
		PreloadAsync = function()
			error("réseau coupé")
		end,
	}
	LoadingScreen.preload()
	assert(LoadingScreen.Preload.finished, "fini même après une erreur")
	LoadingScreen.ContentProvider = nil
	LoadingScreen.SoundsModule = nil
	local configuredImage = LoadingScreen.BackgroundImage
	assert(string.match(configuredImage, "^rbxassetid://%d+$"), "identifiant de l'image de fond mal écrit")
	LoadingScreen.BackgroundImage = ""
	local screen = LoadingScreen.create(wrap(playerGui))
	local gui = playerGui:FindFirstChild("LoadingScreen")
	assert(gui and gui.IgnoreGuiInset and gui.DisplayOrder >= 1000, "écran de chargement absent ou mal placé")
	local panel = gui:FindFirstChild("Panel")
	assert(panel and panel:FindFirstChild("Title").Text == "BASE" and panel:FindFirstChild("Title2").Text == "SPATIALE", "titre du jeu")
	assert(panel:FindFirstChild("Title").FontFace.Family == "rbxasset://fonts/families/Michroma.json", "police fine du titre")
	assert(LoadingScreen.spaced("TYCOON") == "T Y C O O N" and LoadingScreen.spaced("NOËL") == "N O Ë L", "lettres espacées")
	-- paysage dessiné quand aucune image n'est fournie, image par-dessus sinon
	local scene = gui:FindFirstChild("Backdrop"):FindFirstChild("Scene")
	assert(scene:FindFirstChild("Sky") and scene:FindFirstChild("Background") == nil, "crépuscule dessiné sans image")
	assert(gui:FindFirstChild("Shade") and gui:FindFirstChild("FloorShade"), "voiles de lisibilité")
	-- une ligne par étape, cochées au fur et à mesure
	local steps = panel:FindFirstChild("Steps")
	assert(#steps:GetChildren() == #LoadingScreen.Stages, "une ligne par étape")
	for i, stage in LoadingScreen.Stages do
		assert(steps:FindFirstChild("Step" .. i):FindFirstChild("Label").Text == stage.label, "nom de l'étape " .. i)
	end
	local function state(i: number): string
		return steps:FindFirstChild("Step" .. i):FindFirstChild("State").Text
	end
	assert(state(1) == "0 %" and state(2) == "", "au départ, seule la première étape est en cours")
	screen:setStage(2, 0.64)
	assert(state(1) == "OK" and state(2) == "OK" and state(3) == "64 %" and state(4) == "" and state(5) == "", "étapes cochées, en cours, en attente")
	screen:setStage(3, 1)
	assert(state(4) == "99 %", "une étape en cours n'affiche jamais 100 %")
	screen:setStage(#LoadingScreen.Stages, 0)
	for i = 1, #LoadingScreen.Stages do
		assert(state(i) == "OK", "toutes les étapes cochées à la fin")
	end
	screen:setProgress(0.5)
	local fill = panel:FindFirstChild("Bar"):FindFirstChild("Fill")
	assert(math.abs(fill.Size.X.Scale - 0.5) < 1e-6, "barre de progression")
	assert(panel:FindFirstChild("Percent").Text == "50 %", "pourcentage")
	screen:setProgress(2)
	assert(fill.Size.X.Scale == 1, "barre bornée à 100 %")
	screen:setStatus("Construction de la planète…")
	local tips = LoadingScreen.tipsFor(os.time())
	for i = 1, #tips + 1 do
		screen:showTip(i)
	end
	local tipLabel = gui:FindFirstChild("TipBlock"):FindFirstChild("Tip")
	assert(tipLabel.Text == tips[1], "les astuces tournent en boucle, sans emoji")
	assert(#LoadingScreen.tipsFor(LoadingScreen.Christmas.startsAt) == #LoadingScreen.Tips + #LoadingScreen.ChristmasTips, "astuces de Noël pendant la saison")
	assert(LoadingScreen.tipsFor(LoadingScreen.Christmas.endsAt) == LoadingScreen.Tips, "plus d'astuces de Noël après la saison")
	screen:showSkip(function() end)
	assert(gui:FindFirstChild("SkipBlock"):FindFirstChild("Skip").Visible, "bouton Passer")
	screen:close()
	assert(screen.closed, "fermeture")
	gui:Destroy()
	-- avec une image de fond, elle recouvre le paysage dessiné
	LoadingScreen.BackgroundImage = "rbxassetid://1"
	local withImage = LoadingScreen.create(wrap(playerGui))
	local image = playerGui:FindFirstChild("LoadingScreen"):FindFirstChild("Backdrop"):FindFirstChild("Scene"):FindFirstChild("Background")
	assert(image and image.Image == "rbxassetid://1" and image.ScaleType == roblox.Enum.ScaleType.Crop, "image de fond")
	withImage:close()
	playerGui:FindFirstChild("LoadingScreen"):Destroy()
	LoadingScreen.BackgroundImage = configuredImage
end)

step("tutoriel : stations d'entraînement, interface de NOVA et diplôme", function()
	local Tutorial = serverLoad("shared/Tutorial")
	local Items = serverLoad("shared/Items")
	-- chargeur à part : la sauvegarde (ProfileStore) et la production physique ne servent pas ici
	local tutorialLoad = makeLoader({
		Workspace = Workspace,
		Players = { GetPlayers = function() return {} end, PlayerRemoving = { Connect = function() end } },
		Lighting = dataModel:GetService("Lighting"),
		ServerStorage = dataModel:GetService("ServerStorage"),
		ReplicatedStorage = { WaitForChild = function() return moduleProxy("shared") end },
		RunService = { IsServer = function() return true end },
	}, { Instance = FakeInstance, Random = FakeRandom }, {
		["server/Services/DataService"] = {},
		["server/Services/ProductionService"] = {},
	})
	local TutorialService = tutorialLoad("server/Services/TutorialService")
	-- les stations sont loin de la carte (au-delà des montagnes) et ne se touchent pas
	local f = Tutorial.Stations.floor
	local halfDiagonal = math.sqrt(math.max(-f.x1, f.x2) ^ 2 + math.max(-f.z1, f.z2) ^ 2)
	local origins = {}
	for index = 1, Tutorial.Stations.count do
		local origin = Tutorial.stationOrigin(index)
		local p = origin.Position
		assert(roblox.Vector3.new(p.X, 0, p.Z).Magnitude - halfDiagonal > 560, "station " .. index .. " loin de la carte")
		assert(p.Y > 200, "station " .. index .. " en orbite, au-dessus des montagnes")
		for other, previous in origins do
			assert((previous.Position - p).Magnitude > 2 * halfDiagonal + 20, "stations " .. other .. " et " .. index .. " séparées")
		end
		origins[index] = origin
		-- point d'apparition sur la plateforme
		local spawn = origin:PointToObjectSpace(Tutorial.spawnCFrame(origin).Position)
		assert(spawn.X > f.x1 and spawn.X < f.x2 and spawn.Z > f.z1 and spawn.Z < f.z2, "apparition sur la plateforme")
	end
	-- construction d'une station : boutons des 5 constructions, coffre, NOVA, présentoir du paquet
	local holder = RealInstance.new("Folder")
	local station, parts = TutorialService.buildStation(holder, origins[1], "Station_1")
	local pads = station:FindFirstChild("Pads")
	for _, itemId in Tutorial.Items do
		local pad = pads:FindFirstChild(itemId)
		assert(pad and parts.pads[itemId] == pad, "bouton " .. itemId)
		local rel = origins[1]:PointToObjectSpace(pad.CFrame.Position)
		assert(rel.X > f.x1 and rel.X < f.x2 and rel.Z > f.z1 and rel.Z < f.z2, itemId .. " : bouton sur la plateforme")
	end
	local static = station:FindFirstChild("Static")
	for _, name in { "Vault", "Nova", "WelcomePack" } do
		assert(static:FindFirstChild(name), name .. " présent")
	end
	local door = static:FindFirstChild("Vault"):FindFirstChild("Door")
	local doorRel = origins[1]:PointToObjectSpace(door.CFrame.Position)
	assert(doorRel.X > f.x1 and doorRel.X < f.x2 and doorRel.Z > f.z1 and doorRel.Z < f.z2, "coffre sur la plateforme")
	local stand = static:FindFirstChild("WelcomePack")
	assert(stand:FindFirstChild("Pack"), "paquet de bienvenue")
	assert(stand:FindFirstChild("Column"):FindFirstChild("PackPrompt"), "bouton du paquet de bienvenue")
	assert(Items.Layout.Vault ~= nil, "plan du coffre")

	-- interface du joueur
	local TutorialController = clientLoad("client/Controllers/TutorialController")
	local folder = RealInstance.new("Folder")
	folder.Name = "Tutorial"
	station.Parent = folder
	for _, stepInfo in Tutorial.Steps do
		local target = TutorialController.targetFor(stepInfo.id, station)
		if stepInfo.item then
			assert(target == pads:FindFirstChild(stepInfo.item), stepInfo.id .. " : flèche sur le bouton")
		elseif stepInfo.id == "collect" or stepInfo.id == "watch" then
			assert(target == door, stepInfo.id .. " : flèche sur le coffre")
		elseif stepInfo.id == "pack" then
			assert(target == stand:FindFirstChild("Column"), "flèche sur le paquet")
		end
	end
	assert(TutorialController.targetFor("raid", station) == nil, "pas de flèche sans drone")
	assert(TutorialController.targetFor("drill_1", nil) == nil, "pas de flèche sans station")

	local gui = TutorialController.build(playerGui)
	local function render(stepId: string, credits: number?, scientist: string?)
		TutorialController.render(gui, { step = stepId, credits = credits or 0, vault = 35, scientist = scientist or "" })
	end
	render("welcome")
	assert(gui.Enabled, "interface du tutoriel affichée")
	assert(gui:FindFirstChild("Nova"):FindFirstChild("Continue").Visible, "bouton Continuer à l'accueil")
	render("drill_1")
	assert(not gui:FindFirstChild("Nova"):FindFirstChild("Continue").Visible, "plus de Continuer ensuite")
	assert(string.find(gui:FindFirstChild("Goal"):FindFirstChild("Text").Text, "gratuit", 1, true), "première foreuse offerte")
	render("solar", 0)
	assert(string.find(gui:FindFirstChild("Goal"):FindFirstChild("Text").Text, "coffre", 1, true), "objectif : vider le coffre si pas assez")
	assert(string.find(gui:FindFirstChild("Wallet"):FindFirstChild("Vault").Text, "35", 1, true), "coffre de la station affiché")
	local dots = gui:FindFirstChild("Goal"):FindFirstChild("Dots")
	local solarIndex = table.find(TutorialController.Dots, "solar")
	assert(dots:FindFirstChild("Dot" .. solarIndex).BackgroundColor3 ~= dots:FindFirstChild("Dot" .. (solarIndex + 1)).BackgroundColor3, "pastille de l'étape en cours")
	render("graduate", 0, "zoe")
	local diploma = gui:FindFirstChild("Diploma")
	assert(diploma.Visible and not gui:FindFirstChild("Nova").Visible, "diplôme à la fin")
	assert(not gui:FindFirstChild("Skip").Visible, "plus de bouton Passer au diplôme")
	assert(diploma:FindFirstChild("Prizes"):FindFirstChild("Scientist"):FindFirstChild("Value").Text == "Zoé Pipette", "scientifique dans la prime")
	assert(string.find(diploma:FindFirstChild("Prizes"):FindFirstChild("Credits"):FindFirstChild("Value").Text, "%d"), "crédits dans la prime")
	render("")
	assert(not gui.Enabled, "interface cachée hors tutoriel")
	gui:Destroy()

	-- mode tutoriel du HUD : menus cachés, fenêtres bloquées (sauf réglages)
	Hud.setTutorialMode(true)
	assert(not Hud.gui:FindFirstChild("Menu").Visible and not Hud.gui:FindFirstChild("Credits").Visible, "HUD caché pendant le tutoriel")
	local eventBanner = Hud.gui:FindFirstChild("EventBanner")
	assert(eventBanner == nil or not eventBanner.Visible, "pas de bandeau d'événement pendant le tutoriel")
	Hud.open("Shop")
	assert(not Hud.isOpen("Shop"), "pas de boutique pendant le tutoriel")
	Hud.open("Settings")
	assert(Hud.isOpen("Settings"), "réglages accessibles")
	Hud.close()
	Hud.setTutorialMode(false)
	assert(Hud.gui:FindFirstChild("Menu").Visible and Hud.gui:FindFirstChild("Credits").Visible, "HUD revenu après le tutoriel")
end)

step("cinématique d'annonce de la saison", function()
	local Season = clientLoad("shared/Season")
	local SeasonIntro = clientLoad("client/Controllers/SeasonIntro")
	local inSeason = Season.Current.startsAt + 3 * 86400
	assert(SeasonIntro.shouldPlay(inSeason), "jouée à chaque connexion pendant la saison")
	assert(not SeasonIntro.shouldPlay(Season.Current.endsAt + 10), "pas de cinématique hors saison")
	assert(SeasonIntro.hideMapLabels == clientLoad("client/Controllers/LaunchIntro").hideMapLabels, "textes de la carte gérés au même endroit")
	-- la caméra bouge sans à-coups (avec et sans traîneau), et revient à la caméra du joueur
	local home = roblox.CFrame.lookAt(roblox.Vector3.new(0, 20, -230), roblox.Vector3.new(0, 5, -200))
	for _, sleigh in { roblox.CFrame.lookAt(roblox.Vector3.new(240, 110, 0), roblox.Vector3.new(240, 110, 10)), nil } do
		local previousEye, previousTarget = SeasonIntro.cameraAt(0, sleigh, home)
		local t = 0
		while t < SeasonIntro.Duration do
			t += 1 / 60
			local eye, target = SeasonIntro.cameraAt(t, sleigh, home)
			assert((eye - previousEye).Magnitude < 12, string.format("saut de caméra à t = %.2f (%.1f studs)", t, (eye - previousEye).Magnitude))
			assert((target - previousTarget).Magnitude < 12, string.format("saut de la cible à t = %.2f", t))
			previousEye, previousTarget = eye, target
		end
		local eye = SeasonIntro.cameraAt(SeasonIntro.Duration, sleigh, home)
		assert((eye - home.Position).Magnitude < 0.5, "retour à la caméra du joueur")
	end
	-- interface : bandes noires, légendes, grands prix en silhouette, bouton Passer
	local gui = SeasonIntro.build(playerGui)
	SeasonIntro.update(gui, 0)
	assert(gui:FindFirstChild("BarTop").Size.Y.Scale == 0, "bandes fermées au départ")
	assert(not gui:FindFirstChild("Skip").Visible, "pas de bouton Passer tout de suite")
	SeasonIntro.update(gui, 2)
	assert(gui:FindFirstChild("BarTop").Size.Y.Scale > 0.1, "bandes noires de cinéma")
	assert(gui:FindFirstChild("Skip").Visible, "bouton Passer")
	local function visibleCaptions(): { string }
		local list = {}
		for _, label in gui:FindFirstChild("Captions"):GetChildren() do
			if label.TextTransparency < 0.5 then
				table.insert(list, label.Text)
			end
		end
		return list
	end
	local shown = visibleCaptions()
	assert(#shown == 2 and table.find(shown, Season.Current.name), "titre et nom de la saison au début")
	SeasonIntro.update(gui, 6.5)
	assert(string.find(visibleCaptions()[1], "Père Noël", 1, true), "légende du Père Noël pendant le traîneau")
	assert(not gui:FindFirstChild("Prizes").Visible, "grands prix pas encore montrés")
	SeasonIntro.update(gui, 10.5)
	local prizes = gui:FindFirstChild("Prizes")
	assert(prizes.Visible, "grands prix montrés")
	for _, name in { "Free", "Premium" } do
		local box = prizes:FindFirstChild(name)
		assert(box:FindFirstChild("Pop").Scale > 0.9, "case " .. name .. " apparue")
		local viewport = box:FindFirstChildOfClass("ViewportFrame")
		assert(string.find(viewport:GetAttribute("PreviewState"), "#sil", 1, true), "grand prix " .. name .. " en silhouette")
	end
	assert(gui:FindFirstChild("PrizeGlows").Visible, "halos derrière les grands prix")
	assert(SeasonIntro.lookAt(6).blur > SeasonIntro.lookAt(1).blur, "flou d'arrière-plan sur le traîneau")
	assert(SeasonIntro.lookAt(SeasonIntro.Duration).blur < 0.01, "image normale à la fin")
	assert(SeasonIntro.shakeAt(6) > SeasonIntro.shakeAt(1) and SeasonIntro.shakeAt(SeasonIntro.Duration) == 0, "tremblé plus fort derrière le traîneau, nul à la fin")
	local flakes = 0
	for _, flake in gui:FindFirstChild("Snow"):GetChildren() do
		if flake:GetAttribute("Layer") == 2 then
			flakes += 1
		end
	end
	assert(flakes >= 10, "flocons au premier plan")
	SeasonIntro.update(gui, SeasonIntro.Duration)
	assert(gui:FindFirstChild("BarTop").Size.Y.Scale == 0 and #visibleCaptions() == 0, "tout se referme à la fin")
	gui:Destroy()
end)

step("cinématique de lancement : base filmée, personnages, tirs", function()
	local IntroStage = serverLoad("server/Services/IntroStage")
	local Intro = serverLoad("shared/Intro")
	local Items = serverLoad("shared/Items")
	local Config = serverLoad("shared/Config")
	local V3 = roblox.Vector3
	local container = roblox.Instance.new("Folder")
	local stage = IntroStage.build(container)
	local origin = stage:GetAttribute("Origin")
	assert(typeof(origin) == "CFrame" and typeof(stage:GetAttribute("TeamColor")) == "Color3", "repère et couleur de la base filmée")
	-- décor pur, loin de la zone de jeu (derrière les montagnes)
	local nearest, count, nearestName = math.huge, 0, ""
	for _, d in stage:GetDescendants() do
		assert(not d:IsA("ProximityPrompt") and not d:IsA("BillboardGui"), "rien d'interactif dans la base filmée : " .. d:GetFullName())
		if d:IsA("BasePart") then
			count += 1
			assert(d.Anchored and not d.CanCollide and not d.CanQuery and not d.CanTouch, "pièce de décor inerte : " .. d.Name)
			if d.Name ~= "StageGround" then
				-- coin le plus proche du centre de la carte
				local reach = math.huge
				for _, sx in { -0.5, 0.5 } do
					for _, sz in { -0.5, 0.5 } do
						local corner = d.CFrame:PointToWorldSpace(V3.new(d.Size.X * sx, 0, d.Size.Z * sz))
						reach = math.min(reach, V3.new(corner.X, 0, corner.Z).Magnitude)
					end
				end
				if reach < nearest then
					nearest, nearestName = reach, d:GetFullName() .. " " .. tostring(d.Size)
				end
			end
		end
	end
	assert(nearest > Config.GroundRadius + 235, string.format("base filmée trop près de la carte (%.0f studs du centre, %s)", nearest, nearestName))
	local appear = stage:FindFirstChild("Appear")
	assert(appear and #appear:GetChildren() == #Intro.Builds, "bâtiments qui sortent du sol")
	assert(#stage:FindFirstChild("Pads"):GetChildren() == #Intro.Builds, "seuls leurs boutons d'achat restent")
	assert(#stage:FindFirstChild("Buildings"):GetChildren() == #Intro.Built, "bâtiments déjà construits")
	print(string.format("      base filmée : %d pièces, à %.0f studs du centre", count, nearest))

	local LaunchIntro = clientLoad("client/Controllers/LaunchIntro")
	local world = wrap(roblox.Instance.new("Folder"))
	local scene = LaunchIntro.buildScene(world, wrap(stage))
	assert(#scene.rises == #Intro.Builds, "3 constructions animées")
	local function localPos(part): any
		return scene.origin:PointToObjectSpace(part.CFrame.Position)
	end
	local first = scene.rises[1]
	LaunchIntro.step(scene, 0)
	for _, rise in scene.rises do
		for _, entry in rise.parts do
			assert(entry.part.Transparency == 1, rise.id .. " caché au départ")
		end
		assert(rise.pad.Transparency == 0, "bouton de " .. rise.id .. " visible au départ")
	end
	local builder = scene.actors.Builder.parts.Torso
	assert(math.abs(localPos(builder).Y - 3) < 0.5, "le constructeur marche sur le sol de la base")
	LaunchIntro.step(scene, first.at + 0.15)
	local entry = first.parts[1]
	assert(entry.part.CFrame.Position.Y < entry.cf.Position.Y - 0.2, first.id .. " en train de sortir du sol")
	assert(first.ring.Transparency < 1, "anneau de chantier")
	assert(first.pad.Transparency == 1, "bouton utilisé")
	LaunchIntro.step(scene, Intro.Shots[1].to - 0.01)
	for _, rise in scene.rises do
		for _, e in rise.parts do
			assert((e.part.CFrame.Position - e.cf.Position).Magnitude < 0.05 and e.part.Transparency == e.transparency, rise.id .. " en place à la fin du plan 1")
		end
	end
	local pad = Items.ById[Intro.Builds[2]]
	local bp = localPos(builder)
	assert(math.abs(bp.X - pad.padX) < 1 and math.abs(bp.Z - pad.padZ) < 3, "le constructeur est passé sur le 2e bouton")

	-- plan 2 : combat
	local fight = Intro.Shots[2].from
	LaunchIntro.step(scene, fight + 0.5)
	assert(builder.CFrame.Position.Y < -400, "le constructeur sort du champ")
	local blue = scene.actors.Blue1
	local look = blue.parts.Torso.CFrame.LookVector
	assert(blue.parts.Gun.CFrame.LookVector:Dot(look) > 0.95, "arme pointée devant le tireur")
	assert((blue.parts.Muzzle.CFrame.Position - blue.parts.Torso.CFrame.Position):Dot(look) > 1.5, "canon devant le torse")
	assert(math.abs(blue.parts.Torso.CFrame.Position.Y - 3.6) < 0.5, "les combattants sont sur le sol de l'Arène")
	local flying = 0
	for _, bolt in scene.bolts do
		if bolt.Transparency == 0 then
			flying += 1
		end
	end
	assert(flying >= 1, "des tirs en vol")
	local red = scene.actors.Red1
	LaunchIntro.step(scene, fight + LaunchIntro.HitTime + 0.05)
	assert(red.highlight.Enabled, "Red1 touché : éclair blanc")
	LaunchIntro.step(scene, fight + LaunchIntro.HitTime + 0.7)
	assert(red.parts.Torso.CFrame.UpVector.Y < 0.4, "Red1 tombe")

	-- plan 3 : braquage
	local raid = Intro.Shots[3].from
	LaunchIntro.step(scene, raid + 0.2)
	local raider = scene.actors.Raider
	assert(raider.parts.Loot.Transparency == 1 and scene.alarms[1].Transparency == 1, "pas encore de butin ni d'alarme")
	LaunchIntro.step(scene, raid + 0.9)
	assert(raider.parts.Loot.Transparency == 0, "sac de butin sur le dos")
	local alarmOn = false
	for i = 0, 6 do
		LaunchIntro.step(scene, raid + 0.9 + i * 0.03)
		alarmOn = alarmOn or (scene.alarms[1].Transparency < 0.6 and scene.lights[1].Brightness > 1)
	end
	assert(alarmOn, "alarme qui clignote")
	-- le pilleur passe le portail
	local crossed = false
	for i = 0, 30 do
		LaunchIntro.step(scene, raid + 1.4 + i * 0.06)
		local p = localPos(raider.parts.Torso)
		if p.Z < Items.Layout.Gate.z then
			crossed = true
			assert(math.abs(p.X) < 12, "le pilleur sort par le portail, pas à travers la clôture")
		end
	end
	assert(crossed, "le pilleur s'enfuit hors de la base")

	-- caméra : pas de saut en dehors des coupes, toujours au-dessus du sol
	local previous = LaunchIntro.cameraAt(scene, 0)
	local t = 0
	while t < Intro.Duration do
		t += 1 / 60
		local eye, target = LaunchIntro.cameraAt(scene, t)
		assert(eye == eye and target == target, "caméra valide")
		assert(eye.Y > 1.5, string.format("caméra sous le sol à t = %.2f", t))
		local nearCut = false
		for _, cut in LaunchIntro.Cuts do
			nearCut = nearCut or math.abs(t - cut) < 1 / 30
		end
		if not nearCut then
			assert((eye - previous).Magnitude < 3, string.format("saut de caméra à t = %.2f", t))
		end
		previous = eye
	end
	assert(LaunchIntro.fadeAt(0) > 0.99 and LaunchIntro.fadeAt(1.5) < 0.01, "ouverture en fondu")
	for _, cut in LaunchIntro.Cuts do
		assert(LaunchIntro.fadeAt(cut) > 0.99, "les coupes passent par le noir")
	end
	assert(LaunchIntro.fadeAt(Intro.Duration) > 0.99, "fondu au noir final")

	-- interface
	local gui = LaunchIntro.buildGui(playerGui)
	local function captions(): { string }
		local list = {}
		for _, label in gui:FindFirstChild("Captions"):GetChildren() do
			if label.TextTransparency < 0.5 then
				table.insert(list, label.Text)
			end
		end
		return list
	end
	-- bruitages : triés, dans la durée, tous dans le catalogue
	local Sounds = clientLoad("shared/Sounds")
	local cues = LaunchIntro.cues(scene)
	local seen: { [string]: boolean } = {}
	for index, cue in cues do
		assert((Sounds.Effects :: any)[cue.name], "bruitage inconnu : " .. cue.name)
		assert(cue.at >= 0 and cue.at < Intro.Duration, "bruitage hors de la cinématique : " .. cue.name)
		assert(index == 1 or cues[index - 1].at <= cue.at, "bruitages triés")
		seen[cue.name] = true
	end
	for _, name in { "CineWhoosh", "Build", "Shoot", "TowerShot", "Impact", "Alarm", "CineTitle" } do
		assert(seen[name], "bruitage manquant dans la cinématique : " .. name)
	end
	LaunchIntro.updateGui(gui, 0.2)
	assert(not gui:FindFirstChild("Skip").Visible, "pas de bouton Passer tout de suite")
	LaunchIntro.updateGui(gui, 1.5)
	assert(gui:FindFirstChild("Skip").Visible, "bouton Passer")
	assert(captions()[1] == Intro.Captions[1].text, "légende du plan 1")
	LaunchIntro.updateGui(gui, 5)
	assert(captions()[1] == Intro.Captions[2].text, "légende du plan 2")
	LaunchIntro.updateGui(gui, 7.8)
	assert(captions()[1] == Intro.Captions[3].text, "légende du plan 3")
	LaunchIntro.updateGui(gui, 9.5)
	assert(gui:FindFirstChild("Title"):FindFirstChild("Main").TextTransparency < 0.5, "titre du jeu à la fin")
	-- effets de cinéma : étalonnage par plan, chocs de caméra, éclair, particules, reflet du titre
	local CinemaFx = clientLoad("client/UI/CinemaFx")
	local raid = Intro.Shots[3].from
	local buildLook, fightLook = LaunchIntro.lookAt(1), LaunchIntro.lookAt(Intro.Shots[2].from + 1)
	assert(buildLook.tint.B < buildLook.tint.R and fightLook.tint.B > fightLook.tint.R, "construction chaude, combat froid")
	assert(LaunchIntro.lookAt(Intro.Duration - 0.1).blur > 0.9, "arrière-plan flou derrière le titre")
	assert(LaunchIntro.shakeAt(scene, raid + 0.5) > 2 * LaunchIntro.shakeAt(scene, raid + 2), "secousse à l'explosion du coffre")
	assert(LaunchIntro.shakeAt(scene, 0.2) < 0.5, "tremblé léger en temps normal")
	assert(LaunchIntro.flashAt(raid + 0.47) > 0.5 and LaunchIntro.flashAt(raid + 1.5) == 0, "éclair blanc bref à l'explosion")
	for _, key in { "dust", "impact", "fire", "smoke", "coins", "trail" } do
		assert(scene.emitters[key] and scene.emitters[key]:IsA("ParticleEmitter"), "particules : " .. key)
	end
	assert(scene.emitters.trail.Parent == scene.actors.Raider.parts.Loot, "traînée dorée sur le sac du pilleur")
	for t = 0, Intro.Duration, 1 / 30 do
		LaunchIntro.step(scene, t) -- les déclencheurs de particules passent tous sans erreur
	end
	assert(scene.fired.blast and scene.fired.rise1 and scene.fired.impact1, "explosion, poussière et impacts déclenchés")
	LaunchIntro.step(scene, 0)
	assert(not scene.fired.blast, "les effets se réarment si on revient au début")
	LaunchIntro.step(scene, raid + 1)
	assert(scene.emitters.trail.Enabled, "le butin laisse une traînée pendant la fuite")
	local shine = gui:FindFirstChild("Title"):FindFirstChild("Main"):FindFirstChild("ShineText")
	assert(shine and shine.Text == "Base Spatiale", "reflet sur le titre")
	LaunchIntro.updateGui(gui, Intro.TitleFrom + 0.6)
	assert(shine.Visible, "le reflet traverse le titre")
	LaunchIntro.updateGui(gui, Intro.Duration - 0.05)
	assert(not shine.Visible, "reflet passé")
	-- les effets d'image s'ajoutent puis se retirent, le halo de la carte est remis comme avant
	local lighting = dataModel:GetService("Lighting")
	local bloom = lighting:FindFirstChildOfClass("BloomEffect")
	local ownBloom = bloom == nil
	if not bloom then
		bloom = roblox.Instance.new("BloomEffect")
		bloom.Parent = lighting
	end
	bloom.Intensity = 0.4
	local fx = CinemaFx.start(wrap(lighting))
	CinemaFx.apply(fx, (function()
		local look = LaunchIntro.lookAt(raid + 0.6)
		look.focus = 30
		return look
	end)())
	assert(lighting:FindFirstChild("CinemaGrade") and lighting:FindFirstChild("CinemaFocus").Enabled, "étalonnage et flou actifs")
	assert(bloom.Intensity > 0.5, "halo renforcé")
	CinemaFx.stop(fx)
	assert(lighting:FindFirstChild("CinemaGrade") == nil and math.abs(bloom.Intensity - 0.4) < 1e-6, "effets retirés, halo remis")
	if ownBloom then
		bloom:Destroy()
	end
	gui:Destroy()
	world:Destroy()
end)

step("graphismes : dallage des bases et socles des bâtiments", function()
	local Items = serverLoad("shared/Items")
	local ModelLibrary = serverLoad("server/Services/ModelLibrary")
	local FloorTiles = serverLoad("server/Services/FloorTiles")
	-- les socles ne recouvrent aucun bouton d'achat (rayon 2,5) au même niveau
	local plinths = 0
	for _, item in Items.List do
		if ModelLibrary.hasPlinth(item) then
			plinths += 1
			local x, z, sx, sz = ModelLibrary.plinthArea(item)
			for _, other in Items.List do
				if other.padX and (other.padLevel or 0) == 0 then
					local dx = math.max(math.abs(other.padX - x) - sx / 2, 0)
					local dz = math.max(math.abs(other.padZ - z) - sz / 2, 0)
					assert(dx * dx + dz * dz > 2.5 * 2.5, "le socle de " .. item.id .. " recouvre le bouton de " .. other.id)
				end
			end
		end
	end
	assert(plinths >= 10, "socles sous les bâtiments : " .. plinths)
	-- câbles lumineux : chaque voie mène au coffre, aucun câble ne passe sur un bouton d'achat,
	-- et ils restent sous le dessus des socles qu'ils traversent
	local cables = 0
	for _, item in Items.List do
		local path = ModelLibrary.cablePath(item)
		if path then
			cables += 1
			assert(ModelLibrary.hasPlinth(item), "câble sans socle : " .. item.id)
			local last = path[#path]
			local vault = Items.Layout.Vault
			assert(math.abs(last.X - (vault.x - vault.size / 2)) < 1e-6 and math.abs(last.Z - vault.z) <= vault.size / 2, "le câble de " .. item.id .. " n'arrive pas au coffre")
			assert(last.Y + 0.15 + 0.02 < 0.45, "câble plus haut que les socles")
			for k = 1, #path - 1 do
				local a, b = path[k], path[k + 1]
				for _, other in Items.List do
					if other.padX and (other.padLevel or 0) == 0 then
						-- distance du centre du bouton au segment (vu du dessus)
						local p = roblox.Vector3.new(other.padX, a.Y, other.padZ)
						local ab = b - a
						local t = math.clamp((p - a):Dot(ab) / math.max(ab:Dot(ab), 1e-9), 0, 1)
						local d = (a + ab * t - p).Magnitude
						assert(d > 3, "le câble de " .. item.id .. " passe sur le bouton de " .. other.id)
					end
				end
			end
		end
	end
	assert(cables == 7, "7 bâtiments reliés au coffre, obtenu " .. cables)
	-- dallage : présent sur chaque base, sans collision, teint par le thème
	local plots = Workspace:FindFirstChild("Plots")
	local tiles = 0
	for _, plot in plots:GetChildren() do
		local static = plot:FindFirstChild("Static")
		for _, d in static:GetChildren() do
			if d.Name == "Tile" then
				tiles += 1
				assert(not d.CanCollide and not d.CanQuery, "une dalle bloque les tirs ou les joueurs")
			end
		end
	end
	assert(tiles >= 5 * 50, "dalles posées : " .. tiles)
	local plot = plots:GetChildren()[1]
	FloorTiles.paint(plot, roblox.Color3.fromRGB(200, 100, 50), roblox.Enum.Material.Snow)
	for _, d in plot:FindFirstChild("Static"):GetChildren() do
		if d.Name == "Tile" then
			assert(d.Material == roblox.Enum.Material.Snow, "dalle teinte par le thème")
		end
	end
	FloorTiles.paint(plot, roblox.Color3.fromRGB(126, 130, 140), roblox.Enum.Material.DiamondPlate)
	print(string.format("      %d dalles, %d bâtiments sur socle", tiles, plinths))
end)

step("sol en relief lisse, facettes de secours et orgues de basalte", function()
	local Config = serverLoad("shared/Config")
	local PlanetSurface = serverLoad("server/Services/PlanetSurface")
	local WorldBuilder = serverLoad("server/Services/WorldBuilder")
	-- géométrie : les deux coins forment exactement le triangle (face du dessus)
	local folder = RealInstance.new("Folder")
	math.randomseed(5)
	for _ = 1, 40 do
		local function point()
			return roblox.Vector3.new(math.random() * 60 - 30, math.random() * 8 - 4, math.random() * 60 - 30)
		end
		local a, b, c = point(), point(), point()
		local normal = (b - a):Cross(c - a)
		if normal.Magnitude > 20 then
			local wedges = PlanetSurface.triangle(folder, a, b, c, 1.2, { Name = "T" })
			local found = { false, false, false }
			for _, w in wedges do
				local real = unwrap(w)
				local size, cf = real.Size, real.CFrame
				local up = if cf.RightVector.Y >= 0 then 1 else -1
				local x0 = size.X / 2 * up
				for _, corner in { roblox.Vector3.new(x0, -size.Y / 2, -size.Z / 2), roblox.Vector3.new(x0, -size.Y / 2, size.Z / 2), roblox.Vector3.new(x0, size.Y / 2, size.Z / 2) } do
					local world = cf:PointToWorldSpace(corner)
					for k, v in { a, b, c } do
						if (world - v).Magnitude < 1e-3 then
							found[k] = true
						end
					end
					-- chaque coin est dans le plan du triangle
					assert(math.abs((world - a):Dot(normal.Unit)) < 1e-3, "coin hors du plan du triangle")
				end
				-- l'épaisseur part sous la surface
				assert(math.abs(cf.RightVector:Dot(normal.Unit)) > 0.999, "épaisseur perpendiculaire au triangle")
			end
			assert(found[1] and found[2] and found[3], "les deux coins ne recouvrent pas le triangle")
		end
	end
	folder:Destroy()
	-- sol en facettes (secours hors de Roblox) : hauteur identique aux sommets de la grille
	local surface = PlanetSurface.new(200, function(x, z)
		return if x * x + z * z < 60 * 60 then 0 else 1
	end, 7)
	for i = -3, 3 do
		for j = -3, 3 do
			local v = PlanetSurface.vertex(surface, i, j)
			assert(math.abs(PlanetSurface.heightAt(surface, v.X, v.Z) - v.Y) < 1e-6, "hauteur au sommet")
			-- au milieu d'une case aussi : sur le plan d'une facette, entre ses sommets
			local mid = PlanetSurface.heightAt(surface, (i + 0.5) * surface.cell, (j + 0.5) * surface.cell)
			assert(mid > PlanetSurface.EdgeLevel - 1e-6 and mid < PlanetSurface.RimHeight + PlanetSurface.MaxBump, "hauteur hors du relief")
		end
	end
	assert(math.abs(PlanetSurface.heightAt(surface, 0, 0) - PlanetSurface.BaseLevel) < 1e-6, "facettes plates au centre")
	local facetFolder = RealInstance.new("Folder")
	local facets = PlanetSurface.build(surface, facetFolder)
	assert(facets > 100, "facettes : " .. facets)
	facetFolder:Destroy()

	-- sol en relief lisse (Terrain) : plat partout dans les zones de jeu
	local PlanetTerrain = serverLoad("server/Services/PlanetTerrain")
	local field = WorldBuilder.field
	assert(field, "le sol en relief n'est pas construit")
	local base = PlanetTerrain.BaseLevel
	local function flatAt(position: Vector3, what: string)
		local h = WorldBuilder.groundHeight(position.X, position.Z)
		assert(math.abs(h - base) < 1e-6, what .. " : le sol n'est pas plat (" .. h .. ")")
	end
	-- partout sur le sol des bases (coins compris), l'Arène, la station et la boutique
	local halfX, halfZ = Config.PlotSize.x / 2, Config.PlotSize.z / 2
	for index = 1, Config.PlotCount do
		local px, pz = Config.plotCenter(index)
		local frame = roblox.CFrame.lookAt(roblox.Vector3.new(px, 0, pz), roblox.Vector3.new(0, 0, 0))
		for u = -1, 1, 0.25 do
			for v = -1, 1, 0.25 do
				flatAt(frame:PointToWorldSpace(roblox.Vector3.new(u * halfX, 0, v * halfZ)), "base " .. index)
			end
		end
	end
	for angle = 0, 350, 10 do
		local a = math.rad(angle)
		flatAt(roblox.Vector3.new(math.cos(a), 0, math.sin(a)) * Config.Arena.radius, "bord de l'Arène")
	end
	flatAt(roblox.Vector3.new(0, 0, 0), "Arène")
	local hx, hz = Config.hubCenter()
	flatAt(roblox.Vector3.new(hx, 0, hz), "station")
	local sx, sz = Config.shopCenter()
	flatAt(roblox.Vector3.new(sx, 0, sz), "boutique")
	-- relief ailleurs : dunes, cratères, et rien de trop haut ni trop bas
	local highest, lowest, raised, columns = -math.huge, math.huge, 0, 0
	local kinds = {}
	for i = -field.count, field.count - 1 do
		for j = -field.count, field.count - 1 do
			local h = PlanetTerrain.columnHeight(field, i, j)
			if h then
				columns += 1
				highest = math.max(highest, h)
				lowest = math.min(lowest, h)
				if h > base + 1.5 then
					raised += 1
				end
				kinds[PlanetTerrain.columnMaterial(field, i, j).Name] = true
			end
		end
	end
	assert(raised > columns * 0.2, string.format("trop peu de relief : %d / %d colonnes", raised, columns))
	assert(highest < PlanetTerrain.Top - 2 and lowest > PlanetTerrain.Bottom + 4, string.format("relief hors des voxels écrits (%.1f à %.1f)", lowest, highest))
	assert(kinds.Sand and kinds.Sandstone and kinds.Ground and kinds.Salt, "matériaux variés au sol")
	assert(#field.craters >= 3, "cratères : " .. #field.craters)
	for _, c in field.craters do
		local bottom = WorldBuilder.groundHeight(c.x, c.z)
		local rim = 0
		for k = 0, 3 do
			local a = k * math.pi / 2
			rim += WorldBuilder.groundHeight(c.x + math.cos(a) * c.radius, c.z + math.sin(a) * c.radius) / 4
		end
		assert(bottom < rim - 2, string.format("cratère sans creux (fond %.1f, bord %.1f)", bottom, rim))
	end
	-- le sol de secours et l'horizon sont sous le relief
	local ground = Workspace:FindFirstChild("PlanetGround", true)
	assert(ground and ground.CFrame.Position.Y + ground.Size.X / 2 < base - 0.2, "sol de secours au-dessus du relief")
	-- style réaliste : pas d'arbres fluo ni de cristaux lumineux, des orgues de basalte posées au sol
	local trees, columns3 = 0, 0
	for _, d in Workspace:GetDescendants() do
		if d:IsA("Model") and (d.Name == "AlienTree" or d.Name == "Crystals") then
			trees += 1
		elseif d:IsA("Model") and d.Name == "BasaltColumns" then
			columns3 += 1
			for _, column in d:GetChildren() do
				assert(column.Material ~= roblox.Enum.Material.Neon and column.Material ~= roblox.Enum.Material.Glass, "colonne de basalte lumineuse")
				assert(column:FindFirstChildWhichIsA("Light") == nil, "colonne de basalte éclairée")
				local foot = column.CFrame.Position - column.CFrame.UpVector * (column.Size.Y / 2)
				local h = WorldBuilder.groundHeight(foot.X, foot.Z)
				assert(foot.Y <= h + 0.5 and foot.Y > h - 2, "colonne qui flotte ou s'enfonce")
			end
		end
	end
	assert(trees == 0, "décor de dessin animé restant : " .. trees)
	assert(columns3 >= 10, "orgues de basalte : " .. columns3)
	print(string.format("      %d colonnes de relief (%d en relief, %.1f à %.1f studs), %d cratères, %d orgues de basalte", columns, raised, lowest, highest, #field.craters, columns3))
end)

step("arêtes arrondies des bâtiments", function()
	local Soften = serverLoad("server/Services/Soften")
	-- un mur : même encombrement, quatre arêtes arrondies le long de sa longueur
	local folder = RealInstance.new("Folder")
	local wall = RealInstance.new("Part")
	wall.Anchored = true
	wall.Size = roblox.Vector3.new(20, 7, 2)
	wall.CFrame = roblox.CFrame.new(5, 3.5, -4) * roblox.CFrame.Angles(0, 0.7, 0)
	wall.Color = roblox.Color3.fromRGB(200, 205, 215)
	wall.Material = roblox.Enum.Material.Metal
	wall.CanQuery = false
	wall.Parent = folder
	assert(Soften.eligible(wall, folder), "mur éligible")
	assert(Soften.part(wall) == 5, "deux pavés et quatre cylindres")
	local low, high = roblox.Vector3.new(math.huge, math.huge, math.huge), roblox.Vector3.new(-math.huge, -math.huge, -math.huge)
	local frame = roblox.CFrame.new(5, 3.5, -4) * roblox.CFrame.Angles(0, 0.7, 0)
	for _, p in folder:GetChildren() do
		assert(p.Color == wall.Color and p.Material == wall.Material and p.CanQuery == false, "les pièces ajoutées copient le mur")
		-- encombrement dans le repère du mur
		local half = p.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = frame:PointToObjectSpace(p.CFrame:PointToWorldSpace(roblox.Vector3.new(sx * half.X, sy * half.Y, sz * half.Z)))
					low = roblox.Vector3.new(math.min(low.X, corner.X), math.min(low.Y, corner.Y), math.min(low.Z, corner.Z))
					high = roblox.Vector3.new(math.max(high.X, corner.X), math.max(high.Y, corner.Y), math.max(high.Z, corner.Z))
				end
			end
		end
	end
	assert((high - low - roblox.Vector3.new(20, 7, 2)).Magnitude < 1e-3, "même encombrement qu'avant")
	assert(wall:GetAttribute("Softened") and not Soften.eligible(wall, folder), "arrondi une seule fois")
	-- ce qui brille, s'affiche ou bouge reste tel quel
	local neon = wall:Clone()
	neon.Material = roblox.Enum.Material.Neon
	neon:SetAttribute("Softened", nil)
	neon.Parent = folder
	assert(not Soften.eligible(neon, folder), "néon laissé tel quel")
	local sign = wall:Clone()
	sign:SetAttribute("Softened", nil)
	RealInstance.new("SurfaceGui").Parent = sign
	sign.Parent = folder
	assert(not Soften.eligible(sign, folder), "panneau avec affichage laissé tel quel")
	local spinning = RealInstance.new("Model")
	spinning:SetAttribute("Spin", 1)
	spinning.Parent = folder
	local blade = wall:Clone()
	blade:SetAttribute("Softened", nil)
	blade.Parent = spinning
	assert(not Soften.eligible(blade, folder), "pièce animée laissée telle quelle")
	folder:Destroy()
	-- sur la carte : clôtures, portail et bâtiments arrondis, jamais dans ce qui est animé
	local softened, bevels = 0, 0
	for _, d in Workspace:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("Softened") then
			softened += 1
		elseif d.Name == "Bevel" then
			bevels += 1
			local node = d.Parent
			while node and node ~= Workspace do
				assert(node:GetAttribute("Spin") == nil and node:GetAttribute("Float") == nil, "arrondi dans une pièce animée")
				node = node.Parent
			end
		end
	end
	assert(softened >= 200 and bevels >= softened * 5, string.format("pièces arrondies : %d (%d ajoutées)", softened, bevels))
	print(string.format("      %d pièces arrondies (%d pièces ajoutées)", softened, bevels))
end)

step("rendu film : matières, joints de panneaux, sable, lumière, tourbillons", function()
	local Detailing = serverLoad("server/Services/Detailing")
	local Soften = serverLoad("server/Services/Soften")
	local V3, CF = roblox.Vector3, roblox.CFrame
	-- un module posé au sol : coque claire -> peinture grainée, joints, sable du côté du vent
	local folder = RealInstance.new("Model")
	local wall = RealInstance.new("Part")
	wall.Anchored = true
	wall.Size = V3.new(12, 8, 6)
	wall.CFrame = CF.new(40, 4, 40)
	wall.Color = roblox.Color3.fromRGB(236, 239, 243)
	wall.Material = roblox.Enum.Material.SmoothPlastic
	wall.Parent = folder
	local pipe = RealInstance.new("Part")
	pipe.Anchored = true
	pipe.Size = V3.new(1, 1, 6)
	pipe.CFrame = CF.new(40, 9, 40)
	pipe.Color = roblox.Color3.fromRGB(150, 156, 166)
	pipe.Material = roblox.Enum.Material.SmoothPlastic
	pipe.Parent = folder
	local accent = RealInstance.new("Part")
	accent.Anchored = true
	accent.Size = V3.new(2, 2, 2)
	accent.CFrame = CF.new(30, 6, 30) -- en hauteur : pas de sable
	accent.Color = roblox.Color3.fromRGB(42, 106, 224)
	accent.Material = roblox.Enum.Material.SmoothPlastic
	accent.Parent = folder
	local report = Detailing.apply(folder, nil, 0)
	assert(wall.Material == Detailing.HullMaterial and pipe.Material == Detailing.MetalMaterial, "coque grainée, gris en métal")
	assert(accent.Material == roblox.Enum.Material.SmoothPlastic, "les couleurs vives restent de la peinture lisse")
	-- faces 12x8 (2 avant/arrière) : 2 joints verticaux + 1 horizontal ; faces 6x8 : 1 + 1 ; dessus 12x6 : 2 + 1
	assert(report.seams == 2 * 3 + 2 * 2 + 3, "joints de panneaux : " .. report.seams)
	assert(report.drifts == 2, "sable sur les deux faces au vent : " .. report.drifts)
	local frame = wall.CFrame
	for _, d in folder:GetChildren() do
		if d:GetAttribute("Detail") then
			assert(not d.CanCollide and not d.CastShadow and not d.CanQuery, "détail décoratif seulement")
			if d.Name == "Seam" then
				local local_ = frame:PointToObjectSpace(d.CFrame.Position)
				assert(math.abs(local_.X) <= 6.1 and math.abs(local_.Y) <= 4.1 and math.abs(local_.Z) <= 3.1, "joint posé sur une face")
				assert(local_.Y > -4, "pas de joint dessous")
			elseif d.Name == "SandDrift" then
				local mesh = d:FindFirstChildOfClass("SpecialMesh")
				assert(mesh and mesh.MeshType == roblox.Enum.MeshType.Sphere, "congère arrondie")
				assert(d.CFrame.LookVector:Dot(Detailing.Wind) < 0, "sable du côté d'où vient le vent")
				assert(math.abs(d.CFrame.Position.Y) < 0.01, "congère à moitié enfouie dans le sol")
			end
		end
	end
	-- texture de coque importée : elle dessine déjà les panneaux, pas de joints en pièces
	do
		local Textures = serverLoad("shared/Textures")
		local saved = Textures.Slots.Plastic.color
		Textures.Slots.Plastic.color = "rbxassetid://1"
		local other = RealInstance.new("Model")
		local copy = wall:Clone()
		copy.Parent = other
		local again = Detailing.apply(other, nil, 0)
		Textures.Slots.Plastic.color = saved
		assert(again.seams == 0 and again.drifts == 2, "texture importée : sable mais pas de joints")
		other:Destroy()
	end
	-- arrondi ensuite : le mur est arrondi, jamais les détails
	Soften.apply(folder)
	assert(wall:GetAttribute("Softened"), "le mur s'arrondit toujours")
	for _, d in folder:GetChildren() do
		assert(not (d:GetAttribute("Detail") and d:GetAttribute("Softened")), "détail arrondi par erreur")
	end
	-- ce qui bouge ou s'affiche n'a pas de détails
	local spinning = RealInstance.new("Model")
	spinning:SetAttribute("Spin", 1)
	spinning.Parent = folder
	local blade = wall:Clone()
	blade:SetAttribute("Softened", nil)
	blade.Parent = spinning
	assert(not Detailing.eligible(blade, folder), "pièce animée sans détails")
	local screen = wall:Clone()
	screen:SetAttribute("Softened", nil)
	RealInstance.new("SurfaceGui").Parent = screen
	screen.Parent = folder
	assert(not Detailing.eligible(screen, folder), "écran sans détails")
	folder:Destroy()
	-- sur la carte : joints, congères, socles en béton, gaines en caoutchouc, coque grainée
	local seams, drifts, plinths, sheaths, hull = 0, 0, 0, 0, 0
	for _, d in Workspace:GetDescendants() do
		if d:IsA("BasePart") then
			if d.Name == "Seam" then
				seams += 1
			elseif d.Name == "SandDrift" then
				drifts += 1
			elseif d.Name == "Plinth" then
				assert(d.Material == roblox.Enum.Material.Concrete, "socle en béton")
				plinths += 1
			elseif d.Name == "CableSheath" then
				assert(d.Material == roblox.Enum.Material.Rubber, "gaine de câble en caoutchouc")
				sheaths += 1
			elseif d.Material == Detailing.HullMaterial then
				hull += 1
			end
		end
	end
	assert(seams >= 300 and drifts >= 30 and plinths > 0 and sheaths > 0 and hull >= 200, string.format("finitions : %d joints, %d congères, %d coques", seams, drifts, hull))
	print(string.format("      %d joints de panneaux, %d congères de sable, %d pièces de coque grainée", seams, drifts, hull))

	-- style réaliste : couleurs ternies, couleurs d'équipe et lasers gardés, grands néons en métal
	local Realism = serverLoad("server/Services/Realism")
	local vivid = roblox.Color3.fromRGB(0, 200, 255)
	local _, s1 = vivid:ToHSV()
	local _, s2, v2 = Realism.color(vivid):ToHSV()
	assert(s2 < s1 * 0.6 and v2 <= Realism.MaxValue + 0.01, "couleur vive ternie")
	local team = roblox.Color3.fromRGB(70, 132, 160)
	local sampleModel = RealInstance.new("Model")
	local function sample(name, color, material, size)
		local p = RealInstance.new("Part")
		p.Name = name
		p.Color = color
		p.Material = material
		p.Size = size
		p.Parent = sampleModel
		return p
	end
	local wallPart = sample("Wall", vivid, roblox.Enum.Material.SmoothPlastic, V3.new(4, 4, 4))
	local teamPart = sample("Accent", team, roblox.Enum.Material.SmoothPlastic, V3.new(2, 2, 2))
	local laserPart = sample("Laser", roblox.Color3.fromRGB(255, 40, 40), roblox.Enum.Material.Neon, V3.new(0.2, 0.2, 8))
	local bandPart = sample("Band", vivid, roblox.Enum.Material.Neon, V3.new(8, 0.6, 0.6))
	local ledPart = sample("Led", vivid, roblox.Enum.Material.Neon, V3.new(0.4, 0.4, 0.4))
	Realism.apply(sampleModel, { team })
	assert(wallPart.Color ~= vivid and teamPart.Color == team, "couleur d'équipe gardée, le reste terni")
	assert(laserPart.Color == roblox.Color3.fromRGB(255, 40, 40) and laserPart.Material == roblox.Enum.Material.Neon, "lasers gardés")
	assert(bandPart.Material == roblox.Enum.Material.Metal, "grand néon devenu métal peint")
	assert(ledPart.Material == roblox.Enum.Material.Neon and ledPart.Color ~= vivid, "voyant gardé, moins criard")
	local once = wallPart.Color
	Realism.apply(sampleModel, { team })
	assert(wallPart.Color == once, "une seule passe par pièce")
	sampleModel:Destroy()
	-- sur la carte : presque plus de couleurs criardes (hors voyants, lasers, champs, équipes)
	local plotColors = serverLoad("server/Services/WorldBuilder").PlotColors
	local opaque, loud = 0, 0
	for _, d in Workspace:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 0.5 and d.Material ~= roblox.Enum.Material.Neon and d.Material ~= roblox.Enum.Material.ForceField and d.Name ~= "Laser" then
			opaque += 1
			local _, sat, val = d.Color:ToHSV()
			local isTeam = false
			for _, c in plotColors do
				if (d.Color.R - c.R) ^ 2 + (d.Color.G - c.G) ^ 2 + (d.Color.B - c.B) ^ 2 < 1e-4 then
					isTeam = true
				end
			end
			if sat > 0.6 and val > 0.5 and not isTeam then
				loud += 1
			end
		end
	end
	assert(loud <= opaque * 0.01, string.format("trop de couleurs criardes : %d sur %d", loud, opaque))
	print(string.format("      style réaliste : %d pièces vives sur %d", loud, opaque))

	-- lumière : rayons forts quand le soleil est bas, flou des lointains léger
	local DayNight = clientLoad("shared/DayNight")
	for name, preset in DayNight.Presets do
		assert(preset.rays >= 0 and preset.rays <= 0.15, "rayons trop forts : " .. name)
		assert(preset.far >= 0 and preset.far <= 0.25, "flou trop fort : " .. name)
	end
	assert(DayNight.Presets.dusk.rays > DayNight.Presets.day.rays and DayNight.Presets.dawn.rays > DayNight.Presets.day.rays, "heure dorée")
	local Controller = clientLoad("client/Controllers/DayNightController")
	local lighting = dataModel:GetService("Lighting")
	Controller.apply(12)
	local noon = lighting:FindFirstChild("MapRays").Intensity
	Controller.apply(18.3)
	assert(lighting:FindFirstChild("MapRays").Intensity > noon, "rayons du crépuscule")
	assert(math.abs(lighting:FindFirstChild("MapFocus").FarIntensity - DayNight.presetAt(18.3).far) < 1e-4, "flou réglé par le cycle")
	Controller.apply(12)
	-- les cinématiques coupent le flou de la carte puis le remettent
	local CinemaFx = clientLoad("client/UI/CinemaFx")
	local fx = CinemaFx.start(wrap(lighting))
	assert(not lighting:FindFirstChild("MapFocus").Enabled, "un seul flou pendant la cinématique")
	CinemaFx.stop(fx)
	assert(lighting:FindFirstChild("MapFocus").Enabled, "flou de la carte remis")
	-- mise au point sur le joueur, vignette sous l'interface
	local FilmLook = clientLoad("client/Controllers/FilmLook")
	local d1, r1 = FilmLook.focusFor(20)
	local d2, r2 = FilmLook.focusFor(120)
	assert(d1 == 20 and r1 >= FilmLook.MinFocusRadius and d2 == 120 and r2 > r1, "mise au point qui suit la caméra")
	local holder = FakeInstance.new("Folder")
	local gui = FilmLook.buildVignette(holder)
	assert(gui.DisplayOrder < 0 and gui.IgnoreGuiInset and gui:FindFirstChild("Vignette"), "vignette sous l'interface")
	-- tourbillons : naissent et s'éteignent doucement, ne quittent jamais leur zone
	local DustDevils = clientLoad("client/Controllers/DustDevils")
	assert(DustDevils.strength(0, 40) == 0 and DustDevils.strength(20, 40) == 1 and DustDevils.strength(40, 40) == 0, "fondu des tourbillons")
	local random = FakeRandom.new(7)
	for _, lane in DustDevils.Lanes do
		for _ = 1, 20 do
			local devil = { lane = lane, angle = 0, radius = 1, dir = 1, wobble = 0, born = 0, life = 1 }
			DustDevils.respawn(devil, 0, random)
			for age = 0, devil.life, 2 do
				local spot = DustDevils.positionAt(devil, age)
				local r = math.sqrt(spot.X * spot.X + spot.Z * spot.Z)
				assert(r >= lane.inner - 4 and r <= lane.outer + 4, string.format("tourbillon hors de sa zone (%.0f)", r))
			end
		end
	end
end)

step("ambiance : poussière, balancement, câbles", function()
	local Ambience = clientLoad("client/Controllers/Ambience")
	-- la carte n'a plus d'arbres (style réaliste) : un arbre d'essai vérifie que le balancement marche
	local sample = RealInstance.new("Folder")
	sample.Name = "SampleTree"
	sample.Parent = Workspace
	serverLoad("server/Services/PlanetSurface").alienTree(sample, roblox.CFrame.new(0, 0, 900), 1, roblox.Color3.fromRGB(120, 110, 90), roblox.Color3.fromRGB(80, 70, 60), FakeRandom.new(3))
	Ambience.scan(wrap(Workspace))
	local trees, crystals, cables, movers = Ambience.counts()
	assert(trees >= 1, "arbre d'essai animé")
	assert(movers >= 5 * 4, "spécimens et hologrammes animés dans chaque labo : " .. movers)
	assert(cables >= 7, "impulsions dans les câbles d'une base complète : " .. cables)
	local folder = Workspace:FindFirstChild("Ambience")
	assert(folder and folder:FindFirstChild("WindDust") and folder:FindFirstChild("GroundWisps"), "poussière autour de la caméra")
	-- la poussière suit la caméra et file dans le sens du vent
	Ambience.update(0.1, roblox.Vector3.new(30, 8, -20))
	local dust = folder:FindFirstChild("WindDust")
	assert((dust.CFrame.Position - roblox.Vector3.new(30, 12, -20)).Magnitude < 1e-3, "poussière centrée sur la caméra")
	assert(dust.CFrame.RightVector:Dot(Ambience.Wind.Unit) > 0.999, "poussière poussée par le vent")
	assert(dust:FindFirstChild("Dust").Rate > 0 and folder:FindFirstChild("GroundWisps"):FindFirstChild("Wisps").Rate > 0, "émetteurs actifs")
	-- un arbre proche se balance, sans quitter son pied
	local tree
	for _, d in Workspace:GetDescendants() do
		if d:IsA("Model") and d.Name == "AlienTree" then
			tree = d
			break
		end
	end
	local crown = wrap(tree:FindFirstChild("Crown"))
	local before = crown:GetPivot()
	local near = before.Position + roblox.Vector3.new(10, 5, 0)
	Ambience.update(0.5, near)
	local after = crown:GetPivot()
	assert((after.Position - before.Position).Magnitude < 1e-3, "le pied de l'arbre ne bouge pas")
	assert(after.UpVector:Dot(before.UpVector) < 1 - 1e-7 and after.UpVector:Dot(before.UpVector) > 0.99, "balancement léger")
	-- impulsions : le long du câble, du bâtiment au coffre
	local cable
	for _, d in Workspace:GetDescendants() do
		if d:IsA("Model") and d.Name == "Cable" then
			cable = d
			break
		end
	end
	local first, last = cable:GetAttribute("P1"), cable:GetAttribute("P" .. cable:GetAttribute("Points"))
	Ambience.update(0.1, first)
	-- chaque impulsion visible court sur l'un des câbles
	local paths = {}
	for _, d in Workspace:GetDescendants() do
		if d:IsA("Model") and d.Name == "Cable" then
			table.insert(paths, d)
		end
	end
	local pulse
	for _, d in folder:GetChildren() do
		if d.Name == "CablePulse" then
			pulse = d
			assert(d.Material == roblox.Enum.Material.Neon and d.Transparency >= 0.2, "impulsion douce")
			local onPath = false
			for _, c in paths do
				for k = 1, c:GetAttribute("Points") - 1 do
					local a, b = c:GetAttribute("P" .. k), c:GetAttribute("P" .. (k + 1))
					local p = d.CFrame.Position - roblox.Vector3.new(0, 0.2, 0)
					local ab = b - a
					local t = math.clamp((p - a):Dot(ab) / ab:Dot(ab), 0, 1)
					if (a + ab * t - p).Magnitude < 1e-3 then
						onPath = true
					end
				end
			end
			assert(onPath, "une impulsion sort des câbles")
		end
	end
	assert(pulse, "impulsion près de la caméra")
	assert((last - first).Magnitude > 10, "câble trop court")
	-- loin de tout : rien ne s'anime, l'impulsion disparaît
	Ambience.update(0.1, roblox.Vector3.new(5000, 0, 5000))
	assert(pulse.Parent == nil, "impulsion masquée loin de la caméra")
	Ambience.updateFootsteps(roblox.Vector3.new(0, 0, 0))
	-- vapeur au pied de la fusée
	local ModelLibrary = serverLoad("server/Services/ModelLibrary")
	local Items = serverLoad("shared/Items")
	local holder = RealInstance.new("Folder")
	local rocket = ModelLibrary.buildItem(holder, roblox.CFrame.new(), Items.ById.rocket, roblox.Color3.new(1, 0, 0))
	local vapor = unwrap(rocket):FindFirstChild("Vapor", true)
	assert(vapor, "vapeur de la fusée")
	holder:Destroy()
	sample:Destroy()
	print(string.format("      %d câbles animés, %d spécimens et hologrammes", cables, movers))
end)

step("labo du sous-sol : cuves, hologramme, lumières douces", function()
	local Items = serverLoad("shared/Items")
	local TowerModels = serverLoad("server/Services/TowerModels")
	local T = Items.Layout.Tower
	-- rien du décor ne gêne un poste de travail, un bouton d'achat, l'ascenseur ou l'allée
	local spots = {}
	for _, spot in TowerModels.LabTanks do
		table.insert(spots, { x = spot.x, z = spot.z, r = 2.8, name = "cuve" })
	end
	table.insert(spots, { x = TowerModels.LabHolo.x, z = TowerModels.LabHolo.z, r = 2.5, name = "hologramme" })
	local e = T.elevator
	for _, spot in spots do
		assert(spot.x - spot.r > T.x1 + T.wall and spot.x + spot.r < T.x2 - T.wall and spot.z - spot.r > T.z1 + T.wall and spot.z + spot.r < T.z2 - T.wall, spot.name .. " hors du sous-sol")
		for _, slot in Items.Layout.Lab.slots do
			assert(math.abs(spot.x - slot.x) > spot.r + 2 or math.abs(spot.z - slot.z) > spot.r + 3, spot.name .. " sur un poste de travail")
		end
		for _, item in Items.List do
			if item.level == -1 and item.padX then
				assert(math.sqrt((spot.x - item.padX) ^ 2 + (spot.z - item.padZ) ^ 2) > spot.r + 3, spot.name .. " sur le bouton de " .. item.id)
			end
			if item.level == -1 and item.footprint and item.kind ~= "labslot" then
				local dx = math.abs(spot.x - item.x) - item.footprint.x / 2
				local dz = math.abs(spot.z - item.z) - item.footprint.z / 2
				assert(dx > spot.r or dz > spot.r, spot.name .. " dans la salle " .. item.id)
			end
		end
		assert(spot.x + spot.r < e.x - e.sx / 2 - 2 or spot.z + spot.r < e.z - e.sz / 2 - 2, spot.name .. " devant l'ascenseur")
	end
	-- dans chaque base : 3 cuves avec spécimen flottant et bulles, une hélice qui tourne
	local plots = Workspace:FindFirstChild("Plots")
	for _, plot in plots:GetChildren() do
		local tanks, helix = 0, 0
		for _, d in plot:GetDescendants() do
			if d:IsA("Model") and d.Name == "SpecimenTank" then
				tanks += 1
				local specimen = d:FindFirstChild("Specimen")
				assert(specimen and specimen:GetAttribute("Float"), "spécimen flottant")
				assert(d:FindFirstChild("Bubbles", true), "bulles dans la cuve")
				for _, part in specimen:GetChildren() do
					assert(not part.CanCollide, "spécimen bloquant")
				end
			elseif d:IsA("Model") and d.Name == "HoloHelix" then
				helix += 1
				assert(type(d:GetAttribute("Spin")) == "number", "hélice qui tourne")
			end
		end
		assert(tanks == 3 and helix == 1, string.format("labo de %s : %d cuves, %d hélices", plot.Name, tanks, helix))
	end
end)

step("cycle jour/nuit et lumières douces", function()
	local DayNight = clientLoad("shared/DayNight")
	local SoftLight = clientLoad("shared/SoftLight")
	local Controller = clientLoad("client/Controllers/DayNightController")
	local Lighting = dataModel:GetService("Lighting")
	-- horloge : lever au début du cycle, coucher après la part du jour, avance sans à-coups
	local length = DayNight.cycleSeconds()
	assert(length == (DayNight.DayMinutes + DayNight.NightMinutes) * 60, "durée du cycle")
	assert(math.abs(DayNight.clockAt(0) - DayNight.SunriseHour) < 1e-6, "le cycle commence au lever")
	local dayShare = DayNight.DayMinutes / (DayNight.DayMinutes + DayNight.NightMinutes)
	assert(math.abs(DayNight.clockAt(length * dayShare) - DayNight.SunsetHour) < 1e-6, "coucher au bon moment")
	local previous = DayNight.clockAt(0)
	for i = 1, 900 do
		local hour = DayNight.clockAt(length * i / 900)
		assert(hour >= 0 and hour < 24, "heure hors du cadran")
		local step = (hour - previous) % 24
		assert(step > 0 and step < 0.2, "le soleil saute : " .. step)
		previous = hour
	end
	-- ambiances : clés triées qui font le tour du cadran, transitions sans saut
	local keys = DayNight.Keys
	assert(keys[1].hour == 0 and keys[#keys].hour == 24, "les clés couvrent 0 à 24 h")
	for i, key in keys do
		assert(DayNight.Presets[key.preset], "ambiance inconnue " .. key.preset)
		assert(i == 1 or key.hour > keys[i - 1].hour, "clés triées")
	end
	local last = DayNight.presetAt(0)
	for i = 1, 480 do
		local p = DayNight.presetAt(i * 0.05)
		assert(math.abs(p.brightness - last.brightness) < 0.25, "saut de luminosité à " .. i * 0.05 .. " h")
		assert(math.abs(p.night - last.night) < 0.1, "saut jour/nuit à " .. i * 0.05 .. " h")
		last = p
	end
	assert(not DayNight.isNight(12) and DayNight.isNight(0) and DayNight.isNight(23), "midi de jour, minuit de nuit")
	assert(DayNight.presetAt(12).brightness > DayNight.presetAt(0).brightness, "le jour est plus lumineux que la nuit")
	-- le contrôleur pose l'heure, l'ambiance et l'attribut Night
	Controller.apply(12)
	assert(math.abs(Lighting.ClockTime - 12) < 1e-3, "heure appliquée")
	assert(Lighting:GetAttribute("Night") < 0.1, "midi : pas la nuit")
	local grade = Lighting:FindFirstChild("MapGrade")
	assert(grade and grade:IsA("ColorCorrectionEffect"), "étalonnage de la carte nommé MapGrade")
	-- lumières : plafonnées ; celles de nuit s'éteignent ou baissent le jour
	local folder = RealInstance.new("Folder")
	local holder = RealInstance.new("Part")
	holder.Parent = folder
	local function newLight(brightness: number, dayLevel: number?)
		local light = RealInstance.new("PointLight")
		light.Brightness = brightness
		if dayLevel then
			SoftLight.nightOnly(wrap(light), dayLevel)
		end
		light.Parent = holder
		return light
	end
	local plain = newLight(2.5)
	local lamp = newLight(3, 0)
	local decor = newLight(1, 0.3)
	folder.Parent = Workspace
	Controller.scan(wrap(folder))
	assert(plain.Brightness <= SoftLight.MAX_BRIGHTNESS + 1e-6, "lumière trop forte non plafonnée")
	Controller.apply(12)
	assert(not lamp.Enabled, "lampadaire éteint à midi")
	assert(math.abs(decor.Brightness - 0.3) < 1e-3 and decor.Enabled, "décor discret le jour")
	Controller.apply(0)
	assert(lamp.Enabled and math.abs(lamp.Brightness - SoftLight.MAX_BRIGHTNESS) < 1e-3, "lampadaire allumé et plafonné la nuit")
	assert(math.abs(decor.Brightness - 1) < 1e-3, "décor à pleine intensité la nuit")
	folder:Destroy()
	-- le monde construit : des lampes de nuit, et aucune lumière éblouissante
	Controller.scan(wrap(Workspace))
	assert(Controller.trackedCount() >= 20, "lampes de nuit dans le monde : " .. Controller.trackedCount())
	Controller.apply(0)
	local count = 0
	for _, d in Workspace:GetDescendants() do
		if d:IsA("Light") then
			count += 1
			assert(d.Brightness <= SoftLight.MAX_BRIGHTNESS + 1e-6, "lumière éblouissante : " .. d:GetFullName())
		end
	end
	Controller.apply(12)
	print(string.format("      %d lumières, %d de nuit", count, Controller.trackedCount()))
end)

step("sons et textures", function()
	local Sounds = clientLoad("shared/Sounds")
	local Textures = clientLoad("shared/Textures")
	local Audio = clientLoad("client/Controllers/Audio")
	Audio.init()
	-- emplacements vides : rien ne joue, rien ne casse
	for name, entry in Sounds.Effects do
		assert(type(entry.search) == "string" and #entry.search > 3, "mots de recherche pour " .. name)
		assert(entry.volume > 0 and entry.volume <= 1, "volume de " .. name)
		if entry.id == "" then
			assert(Audio.play(name) == nil, "emplacement vide silencieux : " .. name)
		end
	end
	assert(Audio.play("Inconnu") == nil, "nom inconnu ignoré")
	for _, track in { "Game", "Arena", "Christmas" } do
		assert((Sounds.Music :: any)[track], "musique " .. track)
	end
	-- musique voulue : Arène pendant un événement, sinon le jeu ; piste vide → celle du jeu
	local saved = { Sounds.Music.Game.id, Sounds.Music.Arena.id, Sounds.Music.Christmas.id }
	Sounds.Music.Game.id, Sounds.Music.Arena.id, Sounds.Music.Christmas.id = "", "", ""
	assert(Audio.wantedTrack("running") == nil, "aucune musique tant que rien n'est renseigné")
	Sounds.Music.Game.id = "rbxassetid://1"
	assert(Audio.wantedTrack("idle") == "Game", "musique du jeu")
	assert(Audio.wantedTrack("running") == "Game", "Arène vide → musique du jeu")
	Sounds.Music.Arena.id = "rbxassetid://2"
	assert(Audio.wantedTrack("running") == "Arena", "musique de l'Arène pendant un événement")
	assert(Audio.wantedTrack("results") == "Game", "retour à la musique du jeu")
	Audio.setMusicOverride("Christmas")
	assert(Audio.wantedTrack("running") == "Game", "Noël vide → musique du jeu")
	Sounds.Music.Christmas.id = "rbxassetid://3"
	assert(Audio.wantedTrack("running") == "Christmas", "musique de Noël pendant la cinématique")
	Audio.setMusicOverride(nil)
	Sounds.Music.Game.id, Sounds.Music.Arena.id, Sounds.Music.Christmas.id = saved[1], saved[2], saved[3]
	-- un bruitage renseigné joue bien (dans le monde s'il est spatial)
	local savedShot = Sounds.Effects.Shoot.id
	Sounds.Effects.Shoot.id = "rbxassetid://4"
	local sound = Audio.play("Shoot", { at = Vector3.new(0, 5, 0) })
	assert(sound and sound.SoundId == "rbxassetid://4", "bruitage renseigné joué")
	assert(sound.Parent and sound.Parent:IsA("BasePart"), "tir placé dans le monde")
	Sounds.Effects.Shoot.id = savedShot
	-- alarme en boucle tant que la base est pillée
	local base = roblox.Instance.new("Model")
	base:SetAttribute("PlotId", 3)
	base:SetAttribute("AlarmAt", Vector3.new(10, 2, 10))
	base:SetAttribute("Alarm", true)
	Audio.updateAlarm(wrap(base))
	assert(Audio.alarmPlaying(wrap(base)), "alarme lancée pendant le pillage")
	Audio.updateAlarm(wrap(base))
	base:SetAttribute("Alarm", false)
	Audio.updateAlarm(wrap(base))
	assert(not Audio.alarmPlaying(wrap(base)), "alarme coupée après le pillage")
	assert(Sounds.Effects.Alarm.loop == true, "l'alarme est une boucle")

	-- textures : vides par défaut ; remplies, elles créent une variante par matériau
	local materials = roblox.Instance.new("MaterialService")
	local before = {}
	-- textures fournies : le fichier existe pour chaque emplacement qui en a une
	local provided = 0
	for name, slot in Textures.Slots do
		if slot.file then
			provided += 1
			assert(fs.isFile("assets/textures/" .. slot.file), "texture fournie absente pour " .. name .. " : " .. slot.file)
		end
		if slot.normalFile then
			assert(fs.isFile("assets/textures/" .. slot.normalFile), "relief fourni absent pour " .. name .. " : " .. slot.normalFile)
		end
	end
	assert(provided >= 8, "textures fournies : " .. provided)
	for name, slot in Textures.Slots do
		assert(#slot.search > 3 and #slot.usedFor > 3, "texte d'aide pour " .. name)
		before[name] = slot.color
		slot.color = "rbxassetid://" .. #name
	end
	Textures.Slots.Metal.normal = "rbxassetid://99"
	local count = Textures.apply(materials)
	local total = 0
	for _ in Textures.Slots do
		total += 1
	end
	assert(count == total, "une texture par emplacement rempli")
	local metal = materials:FindFirstChild(Textures.Prefix .. "Metal")
	assert(metal and metal.BaseMaterial == roblox.Enum.Material.Metal, "variante du métal")
	assert(metal.NormalMap == "rbxassetid://99", "relief du métal")
	assert(Textures.apply(materials) == total and #materials:GetChildren() == total, "pas de doublon au second passage")
	for name, slot in Textures.Slots do
		slot.color = before[name]
	end
	Textures.Slots.Metal.normal = nil
	print(string.format("      %d bruitages, 3 musiques, %d textures", (function()
		local n = 0
		for _ in Sounds.Effects do
			n += 1
		end
		return n
	end)(), total))
end)

local guis = 0
for _, d in playerGui:GetDescendants() do
	if d:IsA("GuiObject") then
		guis += 1
	end
end
print(string.format("      %d éléments d'interface créés", guis))

if failures > 0 then
	print(string.format("\n%d échec(s)", failures))
	process.exit(1)
end
print("\nTous les tests de fumée sont passés.")
