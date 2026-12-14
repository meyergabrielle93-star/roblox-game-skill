--[[
	GearModels — modèles 3D de l'équipement porté (voir GearService) :
	  - armor(character, armor) : plastron, dos, bande et cœur lumineux, épaulières ;
	  - jetpack(character) : cadre, deux réservoirs, tuyères avec flammes (éteintes par défaut).
	Pièces sans collision, sans masse, soudées au torse (R15 : UpperTorso, R6 : Torso) et aux bras.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Gear = require(Shared.Gear)

local GearModels = {}

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function part(parent: Instance, name: string, size: Vector3, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = material
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Pose `p` sur `anchor` (décalage local) et la soude.
local function attach(p: BasePart, anchor: BasePart, offset: CFrame)
	p.CFrame = anchor.CFrame * offset
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = anchor
	weld.Part1 = p
	weld.Parent = p
end

local function torsoOf(character: Model): BasePart?
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	return if torso and torso:IsA("BasePart") then torso else nil
end

local function armPart(character: Model, side: string): BasePart?
	local arm = character:FindFirstChild(side .. "UpperArm") or character:FindFirstChild(side .. " Arm")
	return if arm and arm:IsA("BasePart") then arm else nil
end

function GearModels.armor(character: Model, armor: Gear.Armor): Model?
	local torso = torsoOf(character)
	if not torso then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "Armor"
	model:SetAttribute("ArmorId", armor.id)
	local color, trim = rgb(armor.color), rgb(armor.trim)
	local w, h = torso.Size.X, torso.Size.Y
	local chest = part(model, "Chest", Vector3.new(w + 0.2, h * 0.8, 0.3), color, Enum.Material.Metal)
	attach(chest, torso, CFrame.new(0, h * 0.06, -torso.Size.Z / 2 - 0.1))
	local back = part(model, "Back", Vector3.new(w + 0.2, h * 0.8, 0.25), color, Enum.Material.Metal)
	attach(back, torso, CFrame.new(0, h * 0.06, torso.Size.Z / 2 + 0.08))
	local stripe = part(model, "Stripe", Vector3.new(w * 0.5, 0.18, 0.08), trim, Enum.Material.Neon)
	attach(stripe, chest, CFrame.new(0, h * 0.12, -0.17))
	local core = part(model, "Core", Vector3.new(0.35, 0.35, 0.1), trim, Enum.Material.Neon)
	attach(core, chest, CFrame.new(0, -h * 0.12, -0.17))
	for _, side in { "Left", "Right" } do
		local arm = armPart(character, side)
		if arm then
			local pad = part(model, side .. "Pad", Vector3.new(arm.Size.X + 0.35, 0.45, arm.Size.Z + 0.35), color, Enum.Material.Metal)
			attach(pad, arm, CFrame.new(0, arm.Size.Y / 2 - 0.1, 0))
			local edge = part(model, side .. "PadTrim", Vector3.new(arm.Size.X + 0.4, 0.1, arm.Size.Z + 0.4), trim, Enum.Material.Neon)
			attach(edge, pad, CFrame.new(0, -0.22, 0))
		end
	end
	model.PrimaryPart = chest
	model.Parent = character
	return model
end

function GearModels.jetpack(character: Model): Model?
	local torso = torsoOf(character)
	if not torso then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "Jetpack"
	local z = torso.Size.Z / 2 + 0.55
	local frame = part(model, "Frame", Vector3.new(1.4, 1.5, 0.35), Color3.fromRGB(60, 64, 76), Enum.Material.Metal)
	attach(frame, torso, CFrame.new(0, 0.1, z - 0.15))
	for index, x in { -0.45, 0.45 } do
		local tank = part(model, "Tank", Vector3.new(1.7, 0.62, 0.62), Color3.fromRGB(205, 210, 220), Enum.Material.Metal)
		tank.Shape = Enum.PartType.Cylinder
		attach(tank, torso, CFrame.new(x, 0.1, z + 0.2) * CFrame.Angles(0, 0, math.rad(90)))
		local nozzle = part(model, "Nozzle", Vector3.new(0.4, 0.35, 0.4), Color3.fromRGB(40, 42, 50), Enum.Material.Metal)
		attach(nozzle, torso, CFrame.new(x, -0.85, z + 0.2))
		local light = part(model, "Light", Vector3.new(0.15, 0.15, 0.06), Color3.fromRGB(90, 220, 255), Enum.Material.Neon)
		attach(light, tank, CFrame.new(0.3, 0, 0.31))
		-- flammes, allumées seulement pendant la poussée
		local exhaust = Instance.new("Attachment")
		exhaust.Name = "Exhaust" .. index
		exhaust.Position = Vector3.new(0, -0.25, 0)
		exhaust.Orientation = Vector3.new(180, 0, 0)
		exhaust.Parent = nozzle
		local flame = Instance.new("ParticleEmitter")
		flame.Name = "Flame"
		flame.Enabled = false
		flame.Rate = 60
		flame.Lifetime = NumberRange.new(0.15, 0.3)
		flame.Speed = NumberRange.new(14, 18)
		flame.SpreadAngle = Vector2.new(8, 8)
		flame.LightEmission = 1
		flame.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0.05) })
		flame.Color = ColorSequence.new(Color3.fromRGB(120, 220, 255), Color3.fromRGB(255, 140, 50))
		flame.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
		flame.Parent = exhaust
	end
	model.PrimaryPart = frame
	model.Parent = character
	return model
end

return GearModels
