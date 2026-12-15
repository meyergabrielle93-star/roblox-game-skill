--[[
	Actors — personnages des cinématiques : astronautes en blocs, aux couleurs de leur équipe.

	Tout est ancré et posé à la main à chaque image (marche, visée, chute), sans physique ni
	animation à charger : le rendu est le même chez tout le monde et se teste hors de Roblox.
	Repère : l'avant d'un personnage est -Z (comme LookVector), son centre est le milieu du torse,
	3 studs au-dessus du sol.
]]

local Actors = {}

export type Actor = {
	model: Model,
	parts: { [string]: BasePart },
	team: Color3,
	highlight: Highlight,
}

export type Pose = {
	root: CFrame, -- centre du torse
	phase: number?, -- cycle de marche (radians)
	swing: number?, -- amplitude de la marche (0 = immobile, 1 = course)
	aim: boolean?, -- bras tendus, arme en avant
	gun: boolean?, -- arme visible (oui par défaut)
	loot: boolean?, -- sac de butin sur le dos
	fall: number?, -- 0 debout -> 1 à terre (sur le dos)
	flash: number?, -- 0 -> 1 : touché (éclair blanc)
}

Actors.Height = 3 -- hauteur du centre du torse au-dessus du sol

local SUIT = Color3.fromRGB(232, 234, 240)
local DARK = Color3.fromRGB(58, 62, 74)
local VISOR = Color3.fromRGB(28, 34, 56)
local GOLD = Color3.fromRGB(255, 196, 72)

local function piece(model: Model, name: string, size: Vector3, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = model
	return p
end

function Actors.new(parent: Instance, team: Color3, name: string): Actor
	local model = Instance.new("Model")
	model.Name = name
	local parts: { [string]: BasePart } = {}
	parts.Torso = piece(model, "Torso", Vector3.new(2, 2, 1), SUIT, Enum.Material.Fabric)
	parts.Chest = piece(model, "Chest", Vector3.new(2.1, 1.1, 1.1), team, Enum.Material.Metal)
	parts.Belt = piece(model, "Belt", Vector3.new(2.1, 0.3, 1.1), DARK, Enum.Material.Metal)
	parts.Helmet = piece(model, "Helmet", Vector3.new(1.8, 1.8, 1.8), SUIT, nil, Enum.PartType.Ball)
	parts.VisorRim = piece(model, "VisorRim", Vector3.new(1.45, 0.95, 0.45), DARK, Enum.Material.Metal)
	parts.Visor = piece(model, "Visor", Vector3.new(1.3, 0.8, 0.5), VISOR, Enum.Material.Glass)
	parts.Visor.Reflectance = 0.35
	parts.Antenna = piece(model, "Antenna", Vector3.new(0.12, 1, 0.12), DARK, Enum.Material.Metal)
	parts.AntennaTip = piece(model, "AntennaTip", Vector3.new(0.32, 0.32, 0.32), team, Enum.Material.Neon, Enum.PartType.Ball)
	parts.Pack = piece(model, "Pack", Vector3.new(1.6, 1.7, 0.7), DARK, Enum.Material.Metal)
	parts.PackLight = piece(model, "PackLight", Vector3.new(0.9, 0.2, 0.1), team, Enum.Material.Neon)
	for _, side in { "Left", "Right" } do
		parts[side .. "Arm"] = piece(model, side .. "Arm", Vector3.new(1, 2, 1), SUIT, Enum.Material.Fabric)
		parts[side .. "Shoulder"] = piece(model, side .. "Shoulder", Vector3.new(1.25, 0.5, 1.25), team, Enum.Material.Metal)
		parts[side .. "Glove"] = piece(model, side .. "Glove", Vector3.new(1.08, 0.5, 1.08), team)
		parts[side .. "Leg"] = piece(model, side .. "Leg", Vector3.new(1, 2, 1), SUIT, Enum.Material.Fabric)
		parts[side .. "Knee"] = piece(model, side .. "Knee", Vector3.new(0.85, 0.6, 0.16), DARK, Enum.Material.Metal)
		parts[side .. "Boot"] = piece(model, side .. "Boot", Vector3.new(1.08, 0.6, 1.2), DARK)
	end
	parts.Gun = piece(model, "Gun", Vector3.new(0.4, 0.55, 1.9), DARK, Enum.Material.Metal)
	parts.Muzzle = piece(model, "Muzzle", Vector3.new(0.32, 0.32, 0.3), team, Enum.Material.Neon)
	parts.Loot = piece(model, "Loot", Vector3.new(1.9, 1.9, 1.9), GOLD, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
	parts.Loot.Transparency = 1
	local highlight = Instance.new("Highlight")
	highlight.Name = "Hit"
	highlight.FillColor = Color3.new(1, 1, 1)
	highlight.OutlineTransparency = 1
	highlight.FillTransparency = 1
	highlight.Enabled = false
	highlight.Parent = model
	model.PrimaryPart = parts.Torso
	model.Parent = parent
	return { model = model, parts = parts, team = team, highlight = highlight }
end

-- Place toutes les pièces du personnage pour la pose donnée.
function Actors.pose(actor: Actor, pose: Pose)
	local p = actor.parts
	local root = pose.root
	local fall = math.clamp(pose.fall or 0, 0, 1)
	if fall > 0 then
		-- bascule en arrière autour des pieds
		local feet = root * CFrame.new(0, -Actors.Height, 0)
		root = feet * CFrame.Angles(fall * 1.45, 0, 0) * CFrame.new(0, Actors.Height, 0)
	end
	local swing = (pose.swing or 0) * (1 - fall)
	local s = math.sin(pose.phase or 0) * swing

	p.Torso.CFrame = root
	p.Chest.CFrame = root * CFrame.new(0, 0.35, 0)
	p.Belt.CFrame = root * CFrame.new(0, -0.8, 0)
	p.Helmet.CFrame = root * CFrame.new(0, 1.75, 0)
	p.Visor.CFrame = root * CFrame.new(0, 1.8, -0.72)
	p.VisorRim.CFrame = root * CFrame.new(0, 1.8, -0.66)
	p.Antenna.CFrame = root * CFrame.new(0.55, 2.85, 0.2)
	p.AntennaTip.CFrame = root * CFrame.new(0.55, 3.4, 0.2)
	p.Pack.CFrame = root * CFrame.new(0, 0.1, 0.85)
	p.PackLight.CFrame = root * CFrame.new(0, 0.55, 1.22)
	p.Loot.CFrame = root * CFrame.new(0, 0.5, 1.6)
	p.Loot.Transparency = if pose.loot then 0 else 1

	local aim = pose.aim == true and fall < 0.5
	local rightArm = if aim then math.pi / 2 else -s * 0.8
	local leftArm = if aim then math.pi / 2 - 0.25 else s * 0.8
	local function arm(side: number, angle: number, inward: number): CFrame
		return root * CFrame.new(side * 1.5, 0.5, 0) * CFrame.Angles(angle, 0, inward) * CFrame.new(0, -0.5, 0)
	end
	local rightCF = arm(1, rightArm, 0)
	local leftCF = arm(-1, leftArm, if aim then -0.35 else 0)
	p.RightArm.CFrame = rightCF
	p.LeftArm.CFrame = leftCF
	p.RightGlove.CFrame = rightCF * CFrame.new(0, -0.8, 0)
	p.LeftGlove.CFrame = leftCF * CFrame.new(0, -0.8, 0)
	p.RightShoulder.CFrame = rightCF * CFrame.new(0, 0.78, 0)
	p.LeftShoulder.CFrame = leftCF * CFrame.new(0, 0.78, 0)
	local function leg(side: number, angle: number): CFrame
		return root * CFrame.new(side * 0.5, -1, 0) * CFrame.Angles(angle, 0, 0) * CFrame.new(0, -1, 0)
	end
	local rightLeg = leg(1, s * 0.9)
	local leftLeg = leg(-1, -s * 0.9)
	p.RightLeg.CFrame = rightLeg
	p.LeftLeg.CFrame = leftLeg
	p.RightBoot.CFrame = rightLeg * CFrame.new(0, -0.75, -0.08)
	p.LeftBoot.CFrame = leftLeg * CFrame.new(0, -0.75, -0.08)
	p.RightKnee.CFrame = rightLeg * CFrame.new(0, -0.05, -0.55)
	p.LeftKnee.CFrame = leftLeg * CFrame.new(0, -0.05, -0.55)

	-- arme dans la main droite, dans l'axe du bras
	local gun = rightCF * CFrame.new(0, -1.15, 0) * CFrame.Angles(-math.pi / 2, 0, 0) * CFrame.new(0, 0, -0.55)
	p.Gun.CFrame = gun
	p.Muzzle.CFrame = gun * CFrame.new(0, 0, -1.05)
	local showGun = pose.gun ~= false
	p.Gun.Transparency = if showGun then 0 else 1
	p.Muzzle.Transparency = if showGun then 0 else 1

	local flash = math.clamp(pose.flash or 0, 0, 1)
	actor.highlight.Enabled = flash > 0
	actor.highlight.FillTransparency = 1 - flash * 0.85
end

-- Range le personnage hors champ (sous la carte).
local HIDDEN = CFrame.new(0, -500, 0)
function Actors.hide(actor: Actor)
	for _, part in actor.parts do
		part.CFrame = HIDDEN
	end
	actor.highlight.Enabled = false
end

-- Bout du canon (d'où partent les tirs).
function Actors.muzzle(actor: Actor): Vector3
	return actor.parts.Muzzle.CFrame.Position
end

-- Repère d'un personnage debout en (x, z) sur un sol à la hauteur groundY, tourné vers lookAt.
function Actors.rootAt(position: Vector3, lookAt: Vector3, bob: number?): CFrame
	local flat = Vector3.new(lookAt.X, position.Y, lookAt.Z)
	if (flat - position).Magnitude < 1e-3 then
		flat = position + Vector3.new(0, 0, -1)
	end
	return CFrame.lookAt(position, flat) + Vector3.new(0, bob or 0, 0)
end

return Actors
