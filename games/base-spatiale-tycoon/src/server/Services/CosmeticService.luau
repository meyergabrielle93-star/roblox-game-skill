--[[
	CosmeticService — objets décoratifs du joueur.

	Traînée cosmique (offerte par le Pack de départ) : affichée derrière le joueur s'il la possède
	(attribut Cosmetic_Trail) et ne l'a pas désactivée dans les Réglages (Setting_trail).
]]

local CosmeticService = {}

-- Traînée cosmique (pack de départ) : affichée si le joueur la possède et ne l'a pas désactivée.
function CosmeticService.apply(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then
		return
	end
	local wanted = player:GetAttribute("Cosmetic_Trail") == true and player:GetAttribute("Setting_trail") ~= false
	local existing = root:FindFirstChild("CosmicTrail")
	if not wanted then
		if existing then
			existing:Destroy()
		end
		for _, name in { "CosmicTrailTop", "CosmicTrailBottom" } do
			local attachment = root:FindFirstChild(name)
			if attachment then
				attachment:Destroy()
			end
		end
		return
	end
	if existing then
		return
	end
	local top = Instance.new("Attachment")
	top.Name = "CosmicTrailTop"
	top.Position = Vector3.new(0, 0.9, 0)
	top.Parent = root
	local bottom = Instance.new("Attachment")
	bottom.Name = "CosmicTrailBottom"
	bottom.Position = Vector3.new(0, -0.9, 0)
	bottom.Parent = root
	local trail = Instance.new("Trail")
	trail.Name = "CosmicTrail"
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = 0.6
	trail.LightEmission = 1
	trail.FaceCamera = true
	trail.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 220, 255)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(170, 90, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 80, 200)),
	})
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.Parent = root
end

return CosmeticService
