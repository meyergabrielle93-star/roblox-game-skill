--[[
	PreviewModels — petits modèles 3D qui servent d'icônes dans les menus (aperçus dans des ViewportFrame).

	Le serveur les construit une fois au démarrage dans ReplicatedStorage.Previews ; l'interface
	les clone dans ses cases. Une récompense pas encore atteinte s'affiche en SILHOUETTE (ombre unie)
	pour que le joueur devine ce qu'il va gagner.

	Clés : "credits", "boost", "stars", "pack_<id>", "scientist_<id>", "cosmetic_<id>".
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Gear = require(Shared.Gear)
local Research = require(Shared.Research)
local Season = require(Shared.Season)

local GearModels = require(script.Parent.GearModels)
local ModelLibrary = require(script.Parent.ModelLibrary)
local ThemeDecor = require(script.Parent.ThemeDecor)

local PreviewModels = {}

PreviewModels.FolderName = "Previews"

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function piece(parent: Instance, props: { [string]: any }): Part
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

local function newModel(name: string): Model
	local model = Instance.new("Model")
	model.Name = name
	return model
end

-- Pièces de crédits empilées
local function credits(): Model
	local model = newModel("credits")
	for i = 0, 3 do
		piece(model, {
			Name = "Coin",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.45, 2.4, 2.4),
			CFrame = CFrame.new(math.sin(i * 1.7) * 0.18, 0.25 + i * 0.47, math.cos(i * 1.3) * 0.15) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(240, 185, 50),
			Material = Enum.Material.Metal,
		})
	end
	piece(model, {
		Name = "Coin",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.45, 2.4, 2.4),
		CFrame = CFrame.new(1.7, 1.2, 0.4) * CFrame.Angles(math.rad(20), 0, math.rad(15)),
		Color = Color3.fromRGB(250, 200, 70),
		Material = Enum.Material.Metal,
	})
	return model
end

-- Cellule d'énergie avec un éclair (Surcharge)
local function boost(): Model
	local model = newModel("boost")
	piece(model, {
		Name = "Cell",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(3, 1.8, 1.8),
		CFrame = CFrame.new(0, 1.5, 0) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(90, 200, 255),
		Material = Enum.Material.Glass,
		Transparency = 0.2,
	})
	for _, y in { 0.05, 2.95 } do
		piece(model, {
			Name = "Cap",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.4, 2, 2),
			CFrame = CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(90)),
			Color = Color3.fromRGB(70, 80, 100),
			Material = Enum.Material.Metal,
		})
	end
	-- éclair en deux segments
	piece(model, { Name = "Bolt", Size = Vector3.new(0.35, 1.3, 0.3), CFrame = CFrame.new(0.15, 2, -0.95) * CFrame.Angles(0, 0, math.rad(-25)), Color = Color3.fromRGB(255, 220, 70), Material = Enum.Material.Neon })
	piece(model, { Name = "Bolt", Size = Vector3.new(0.35, 1.3, 0.3), CFrame = CFrame.new(-0.1, 1, -0.95) * CFrame.Angles(0, 0, math.rad(-25)), Color = Color3.fromRGB(255, 220, 70), Material = Enum.Material.Neon })
	return model
end

-- Étoile de saison
local function stars(): Model
	local model = newModel("stars")
	for i = 0, 4 do
		piece(model, {
			Name = "Ray",
			Size = Vector3.new(0.9, 1.9, 0.5),
			CFrame = CFrame.new(0, 1.6, 0) * CFrame.Angles(0, 0, math.rad(i * 72)) * CFrame.new(0, 0.8, 0),
			Color = Color3.fromRGB(255, 210, 70),
			Material = Enum.Material.SmoothPlastic,
		})
	end
	piece(model, { Name = "Core", Shape = Enum.PartType.Ball, Size = Vector3.new(1.4, 1.4, 1.4), CFrame = CFrame.new(0, 1.6, 0), Color = Color3.fromRGB(255, 225, 110) })
	return model
end

-- Paquet de cartes scellé, à la couleur du paquet
local function pack(packId: string): Model
	local info = Research.PackById[packId]
	local color = if info then rgb(info.color) else Color3.fromRGB(200, 200, 220)
	local model = newModel("pack_" .. packId)
	local body = piece(model, {
		Name = "Pack",
		Size = Vector3.new(2.2, 3, 0.45),
		CFrame = CFrame.new(0, 1.6, 0) * CFrame.Angles(0, math.rad(-18), math.rad(6)),
		Color = color,
	})
	piece(model, { Name = "Band", Size = Vector3.new(2.25, 0.5, 0.5), CFrame = body.CFrame * CFrame.new(0, 0.6, 0), Color = Color3.fromRGB(255, 255, 255) })
	piece(model, { Name = "Seal", Shape = Enum.PartType.Ball, Size = Vector3.new(0.8, 0.8, 0.8), CFrame = body.CFrame * CFrame.new(0, -0.3, -0.25), Color = Color3.fromRGB(255, 215, 90), Material = Enum.Material.Metal })
	piece(model, {
		Name = "Card",
		Size = Vector3.new(1.8, 2.5, 0.15),
		CFrame = body.CFrame * CFrame.new(0.5, 0.6, 0.35) * CFrame.Angles(0, 0, math.rad(-14)),
		Color = Color3.fromRGB(250, 248, 240),
	})
	return model
end

-- Scientifique (avec les touches de Noël pour ceux de la saison)
local function scientist(kindId: string): Model
	local kind = Research.ScientistById[kindId]
	local rarity = kind and Research.RarityById[kind.rarity]
	local info = kind and Research.PackById[kind.pack]
	local holder = newModel("scientist_" .. kindId)
	local model = ModelLibrary.buildScientist(
		holder,
		CFrame.new(),
		if rarity then rgb(rarity.color) else Color3.fromRGB(200, 200, 200),
		if kind then kind.name else kindId,
		if rarity then rarity.name else "",
		if info then rgb(info.color) else nil,
		false
	)
	-- pas d'étiquette flottante dans une icône
	for _, d in model:GetDescendants() do
		if d:IsA("BillboardGui") then
			d:Destroy()
		end
	end
	local head = CFrame.new(0, 3.9, 0) -- tête du scientifique (ModelLibrary.buildScientist)
	local aura = model:FindFirstChild("Aura")
	if aura then
		aura:Destroy()
	end
	local coat = model:FindFirstChild("Coat")
	if kindId == "santa" then
		if coat and coat:IsA("BasePart") then
			coat.Color = Color3.fromRGB(200, 40, 50)
		end
		piece(model, { Name = "Belt", Size = Vector3.new(1.65, 0.3, 0.95), CFrame = CFrame.new(0, 2.2, 0), Color = Color3.fromRGB(40, 35, 40) })
		piece(model, { Name = "Beard", Shape = Enum.PartType.Ball, Size = Vector3.new(1.1, 1.1, 1.1), CFrame = head * CFrame.new(0, -0.45, -0.3), Color = Color3.fromRGB(250, 250, 250), Material = Enum.Material.Fabric })
		piece(model, { Name = "HatTip", Size = Vector3.new(0.6, 0.7, 0.6), CFrame = head * CFrame.new(0.25, 1.05, 0) * CFrame.Angles(0, 0, math.rad(-30)), Color = Color3.fromRGB(200, 40, 50) })
		piece(model, { Name = "Pompom", Shape = Enum.PartType.Ball, Size = Vector3.new(0.5, 0.5, 0.5), CFrame = head * CFrame.new(0.6, 1.3, 0), Color = Color3.fromRGB(250, 250, 250) })
	elseif kindId == "lutin" then
		if coat and coat:IsA("BasePart") then
			coat.Color = Color3.fromRGB(50, 150, 80)
		end
		for _, side in { -1, 1 } do
			piece(model, { Name = "Ear", Size = Vector3.new(0.55, 0.3, 0.2), CFrame = head * CFrame.new(side * 0.7, 0.15, 0) * CFrame.Angles(0, 0, math.rad(side * 30)), Color = Color3.fromRGB(255, 205, 170) })
		end
		for i, width in { 1.1, 0.8, 0.5, 0.25 } do
			piece(model, { Name = "PointyHat", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, width, width), CFrame = head * CFrame.new(0.06 * i, 0.55 + i * 0.35, 0) * CFrame.Angles(0, 0, math.rad(90 - i * 6)), Color = Color3.fromRGB(200, 40, 50) })
		end
	end
	for _, child in holder:GetChildren() do
		child.Parent = nil
	end
	model.Name = "scientist_" .. kindId
	return model
end

-- Mannequin simple pour montrer une armure ou un jet pack
local function mannequin(name: string): Model
	local model = newModel(name)
	local grey = Color3.fromRGB(205, 210, 220)
	local torso = piece(model, { Name = "UpperTorso", Size = Vector3.new(2, 1.6, 1), CFrame = CFrame.new(0, 3.2, 0), Color = grey })
	piece(model, { Name = "LowerTorso", Size = Vector3.new(2, 0.5, 1), CFrame = CFrame.new(0, 2.15, 0), Color = grey })
	piece(model, { Name = "Head", Shape = Enum.PartType.Ball, Size = Vector3.new(1.3, 1.3, 1.3), CFrame = CFrame.new(0, 4.65, 0), Color = grey })
	for _, side in { "Left", "Right" } do
		local x = if side == "Left" then -1.5 else 1.5
		piece(model, { Name = side .. "UpperArm", Size = Vector3.new(1, 1.4, 1), CFrame = CFrame.new(x, 3.25, 0), Color = grey })
		piece(model, { Name = side .. "LowerArm", Size = Vector3.new(1, 1.3, 1), CFrame = CFrame.new(x, 1.95, 0), Color = grey })
		piece(model, { Name = side .. "Leg", Size = Vector3.new(0.95, 1.9, 1), CFrame = CFrame.new(x / 3, 0.95, 0), Color = grey })
	end
	model.PrimaryPart = torso
	return model
end

local function anchorAll(model: Instance)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		elseif d:IsA("WeldConstraint") or d:IsA("ParticleEmitter") or d:IsA("Light") then
			d:Destroy()
		end
	end
end

local function armorSkin(skin: string): Model
	local model = mannequin("cosmetic_" .. skin)
	GearModels.armor(model, Gear.Armors[#Gear.Armors], skin)
	anchorAll(model)
	return model
end

local function jetpackSkin(skin: string): Model
	local model = mannequin("cosmetic_" .. skin)
	-- mannequin invisible : seul le jet pack se voit
	for _, d in model:GetChildren() do
		if d:IsA("BasePart") then
			d.Transparency = 1
		end
	end
	GearModels.jetpack(model, skin)
	anchorAll(model)
	-- vu de dos et de trois quarts : le jet pack se voit
	model:SetAttribute("PreviewYaw", 150)
	return model
end

-- Flocon (traînée de flocons)
local function snowflake(name: string): Model
	local model = newModel(name)
	local center = CFrame.new(0, 2, 0)
	for i = 0, 2 do
		local arm = center * CFrame.Angles(0, 0, math.rad(i * 60))
		piece(model, { Name = "Arm", Size = Vector3.new(0.35, 3.6, 0.3), CFrame = arm, Color = Color3.fromRGB(170, 225, 255), Material = Enum.Material.Ice })
		for _, y in { -1.3, 1.3 } do
			for _, side in { -1, 1 } do
				piece(model, {
					Name = "Twig",
					Size = Vector3.new(0.25, 0.9, 0.25),
					CFrame = arm * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(side * 45 * (if y > 0 then 1 else -1))) * CFrame.new(0, 0.35 * (if y > 0 then 1 else -1), 0),
					Color = Color3.fromRGB(200, 238, 255),
					Material = Enum.Material.Ice,
				})
			end
		end
	end
	piece(model, { Name = "Core", Shape = Enum.PartType.Ball, Size = Vector3.new(0.8, 0.8, 0.8), CFrame = center, Color = Color3.fromRGB(235, 248, 255) })
	return model
end

-- Petit sapin enneigé sur une dalle de neige (thème Noël Galactique)
local function snowyTree(name: string): Model
	local model = newModel(name)
	piece(model, { Name = "Ground", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 5, 5), CFrame = CFrame.new(0, 0.25, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(236, 242, 250), Material = Enum.Material.Snow })
	piece(model, { Name = "Trunk", Size = Vector3.new(0.6, 0.9, 0.6), CFrame = CFrame.new(0, 0.9, 0), Color = Color3.fromRGB(120, 80, 50), Material = Enum.Material.Wood })
	for index, layer in { { 3, 1.3 }, { 2.3, 2.3 }, { 1.5, 3.2 } } do
		local width, y = layer[1], layer[2]
		piece(model, { Name = "Needles", Size = Vector3.new(width, 1.2, width), CFrame = CFrame.new(0, y, 0) * CFrame.Angles(0, math.rad(index * 30), 0), Color = Color3.fromRGB(45, 140, 80), Material = Enum.Material.Grass })
		piece(model, { Name = "Snow", Size = Vector3.new(width * 0.8, 0.25, width * 0.8), CFrame = CFrame.new(0, y + 0.7, 0) * CFrame.Angles(0, math.rad(index * 30 + 15), 0), Color = Color3.fromRGB(250, 252, 255), Material = Enum.Material.Snow })
	end
	piece(model, { Name = "Star", Shape = Enum.PartType.Ball, Size = Vector3.new(0.6, 0.6, 0.6), CFrame = CFrame.new(0, 4.2, 0), Color = Color3.fromRGB(255, 215, 80), Material = Enum.Material.Neon })
	for i, offset in { Vector3.new(0.9, 1.1, -0.9), Vector3.new(-0.7, 2.1, -0.7), Vector3.new(0.4, 2.9, -0.5) } do
		piece(model, { Name = "Bauble", Shape = Enum.PartType.Ball, Size = Vector3.new(0.4, 0.4, 0.4), CFrame = CFrame.new(offset), Color = if i == 2 then Color3.fromRGB(90, 170, 255) else Color3.fromRGB(230, 60, 70) })
	end
	return model
end

-- Coin de l'Atelier du Père Noël : pilier en sucre d'orge, couronne et pile de cadeaux
local function workshop(name: string): Model
	local model = newModel(name)
	local floor = piece(model, { Name = "Floor", Size = Vector3.new(7, 0.4, 6), CFrame = CFrame.new(0.5, 0.2, 1.5), Color = Color3.fromRGB(128, 84, 52), Material = Enum.Material.WoodPlanks })
	model.PrimaryPart = floor
	piece(model, { Name = "GatePillar", Size = Vector3.new(1.4, 7, 1.4), CFrame = CFrame.new(-1.5, 3.9, 0), Color = Color3.fromRGB(110, 116, 128), Material = Enum.Material.Metal })
	ThemeDecor.apply(model, "workshop")
	model:SetAttribute("PreviewYaw", 120) -- de côté : la couronne et les cadeaux se voient
	return model
end

-- Médaille (titres de saison)
local function medal(name: string, color: Color3): Model
	local model = newModel(name)
	for _, side in { -1, 1 } do
		piece(model, { Name = "Ribbon", Size = Vector3.new(0.7, 2, 0.15), CFrame = CFrame.new(side * 0.4, 3.2, 0.1) * CFrame.Angles(0, 0, math.rad(side * -18)), Color = color, Material = Enum.Material.Fabric })
	end
	piece(model, { Name = "Disc", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.35, 2.2, 2.2), CFrame = CFrame.new(0, 1.6, 0) * CFrame.Angles(0, math.rad(90), 0), Color = Color3.fromRGB(240, 190, 60), Material = Enum.Material.Metal })
	piece(model, { Name = "Inner", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 1.4, 1.4), CFrame = CFrame.new(0, 1.6, -0.03) * CFrame.Angles(0, math.rad(90), 0), Color = color })
	return model
end

local function cosmetic(id: string): Model?
	local info = Season.Cosmetics[id]
	if not info then
		return nil
	end
	local name = "cosmetic_" .. id
	if info.kind == "armorSkin" then
		return armorSkin(id)
	elseif info.kind == "jetpackSkin" then
		return jetpackSkin(id)
	elseif info.kind == "trail" then
		return snowflake(name)
	elseif info.kind == "title" then
		return medal(name, if info.color then rgb(info.color) else Color3.fromRGB(230, 80, 90))
	elseif info.kind == "theme" then
		return if info.theme == "workshop" then workshop(name) else snowyTree(name)
	end
	return nil
end

-- Construit le modèle d'aperçu d'une clé (nil si inconnue).
function PreviewModels.build(key: string): Model?
	if key == "credits" then
		return credits()
	elseif key == "boost" then
		return boost()
	elseif key == "stars" then
		return stars()
	end
	local packId = string.match(key, "^pack_(.+)$")
	if packId then
		return pack(packId)
	end
	local kindId = string.match(key, "^scientist_(.+)$")
	if kindId and Research.ScientistById[kindId] then
		return scientist(kindId)
	end
	local cosmeticId = string.match(key, "^cosmetic_(.+)$")
	if cosmeticId then
		return cosmetic(cosmeticId)
	end
	return nil
end

-- Toutes les clés utiles aux menus.
function PreviewModels.keys(): { string }
	local keys = { "credits", "boost", "stars" }
	for _, info in Research.Packs do
		table.insert(keys, "pack_" .. info.id)
	end
	for _, kind in Research.SeasonScientists do
		table.insert(keys, "scientist_" .. kind.id)
	end
	for id in Season.Cosmetics do
		table.insert(keys, "cosmetic_" .. id)
	end
	table.sort(keys)
	return keys
end

-- Construit tous les aperçus dans ReplicatedStorage.Previews (une seule fois).
function PreviewModels.publish(): Folder
	local existing = ReplicatedStorage:FindFirstChild(PreviewModels.FolderName)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = PreviewModels.FolderName
	for _, key in PreviewModels.keys() do
		local ok, model = pcall(PreviewModels.build, key)
		if ok and model then
			model.Name = key
			model.Parent = folder
		elseif not ok then
			warn("[PreviewModels] " .. key .. " : " .. tostring(model))
		end
	end
	folder.Parent = ReplicatedStorage
	return folder
end

return PreviewModels
