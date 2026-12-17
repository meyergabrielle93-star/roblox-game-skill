--[[
	CinemaFx — effets « cinéma » partagés par les cinématiques (lancement et saison).

	  - étalonnage des couleurs par plan (ColorCorrection locale, ajoutée par-dessus celle de la carte) ;
	  - flou de profondeur sur le sujet filmé (DepthOfField) et halo lumineux renforcé (Bloom) ;
	  - secousses de caméra (tremblé « caméra à l'épaule » + chocs : explosion, impact) ;
	  - particules (poussière, étincelles, fumée, feu, pièces d'or, poussière d'étoiles) ;
	  - vignette sombre et reflet qui balaie les titres.

	Tout est local au joueur et retiré à la fin. Les fonctions de calcul sont pures (testées hors Roblox).
]]

local CinemaFx = {}

export type Look = {
	tint: Color3,
	contrast: number,
	saturation: number,
	brightness: number,
	bloom: number, -- intensité du halo (0 = halo normal de la carte)
	blur: number, -- 0 = pas de flou de profondeur, 1 = arrière-plan bien flou
	focus: number?, -- distance du sujet (studs)
}

export type Fx = {
	grade: ColorCorrectionEffect,
	focus: DepthOfFieldEffect,
	bloom: BloomEffect?,
	bloomBase: { Intensity: number, Size: number, Threshold: number }?,
	mapFocus: DepthOfFieldEffect?, -- flou de la carte, coupé pendant la cinématique
}

-- ===== Étalonnage =====

CinemaFx.Neutral = {
	tint = Color3.new(1, 1, 1),
	contrast = 0,
	saturation = 0,
	brightness = 0,
	bloom = 0,
	blur = 0,
} :: Look

function CinemaFx.look(props: { [string]: any }): Look
	local look = table.clone(CinemaFx.Neutral) :: any
	for key, value in props do
		look[key] = value
	end
	return look :: Look
end

local function lerp(a: number, b: number, k: number): number
	return a + (b - a) * k
end

function CinemaFx.blend(a: Look, b: Look, k: number): Look
	k = math.clamp(k, 0, 1)
	return {
		tint = a.tint:Lerp(b.tint, k),
		contrast = lerp(a.contrast, b.contrast, k),
		saturation = lerp(a.saturation, b.saturation, k),
		brightness = lerp(a.brightness, b.brightness, k),
		bloom = lerp(a.bloom, b.bloom, k),
		blur = lerp(a.blur, b.blur, k),
		focus = if a.focus and b.focus then lerp(a.focus, b.focus, k) else (b.focus or a.focus),
	}
end

-- Ajoute les effets dans Lighting (le halo de la carte est renforcé, puis remis comme avant).
function CinemaFx.start(lighting: Instance): Fx
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Name = "CinemaGrade"
	grade.Parent = lighting
	local focus = Instance.new("DepthOfFieldEffect")
	focus.Name = "CinemaFocus"
	focus.Enabled = false
	focus.NearIntensity = 0
	focus.Parent = lighting
	local bloom = lighting:FindFirstChildOfClass("BloomEffect")
	local fx: Fx = { grade = grade, focus = focus, bloom = bloom }
	-- un seul flou de profondeur à la fois : celui de la carte attend la fin de la cinématique
	local mapFocus = lighting:FindFirstChild("MapFocus")
	if mapFocus and mapFocus:IsA("DepthOfFieldEffect") and mapFocus.Enabled then
		mapFocus.Enabled = false
		fx.mapFocus = mapFocus
	end
	if bloom then
		fx.bloomBase = { Intensity = bloom.Intensity, Size = bloom.Size, Threshold = bloom.Threshold }
	end
	return fx
end

function CinemaFx.apply(fx: Fx, look: Look)
	fx.grade.TintColor = look.tint
	fx.grade.Contrast = look.contrast
	fx.grade.Saturation = look.saturation
	fx.grade.Brightness = look.brightness
	local blur = math.clamp(look.blur, 0, 1)
	fx.focus.Enabled = blur > 0.01 and look.focus ~= nil
	if look.focus then
		fx.focus.FocusDistance = look.focus
		fx.focus.InFocusRadius = math.clamp(look.focus * 0.35, 8, 60)
	end
	fx.focus.FarIntensity = 0.45 * blur
	local base = fx.bloomBase
	if fx.bloom and base then
		fx.bloom.Intensity = base.Intensity + look.bloom * 0.6
		fx.bloom.Size = base.Size + look.bloom * 14
		fx.bloom.Threshold = math.max(0.75, base.Threshold - look.bloom * 0.12)
	end
end

function CinemaFx.stop(fx: Fx)
	fx.grade:Destroy()
	fx.focus:Destroy()
	if fx.mapFocus then
		fx.mapFocus.Enabled = true
	end
	local base = fx.bloomBase
	if fx.bloom and base then
		fx.bloom.Intensity = base.Intensity
		fx.bloom.Size = base.Size
		fx.bloom.Threshold = base.Threshold
	end
end

-- ===== Caméra =====

-- Petite rotation de caméra (tremblé à l'épaule + chocs). amplitude en degrés.
function CinemaFx.shake(t: number, amplitude: number): CFrame
	if amplitude <= 0 then
		return CFrame.identity
	end
	local a = math.rad(amplitude)
	local x = math.noise(t * 1.7, 3.1, 0.5) + 0.5 * math.noise(t * 9, 7.3, 1.5) * math.min(1, amplitude)
	local y = math.noise(t * 1.3, 11.7, 2.5) + 0.5 * math.noise(t * 8, 1.9, 3.5) * math.min(1, amplitude)
	local z = math.noise(t * 0.9, 5.5, 4.5)
	return CFrame.Angles(x * a, y * a, z * a * 0.5)
end

-- Choc qui retombe : 1 au moment `at`, 0 après `length` secondes.
function CinemaFx.kick(t: number, at: number, length: number): number
	local k = (t - at) / length
	if k < 0 or k > 1 then
		return 0
	end
	return (1 - k) ^ 2
end

-- ===== Particules =====

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local FIRE = "rbxasset://textures/particles/fire_main.dds"

local function sequence(values: { number }): NumberSequence
	local points = {}
	for index, value in values do
		table.insert(points, NumberSequenceKeypoint.new((index - 1) / (#values - 1), value))
	end
	return NumberSequence.new(points)
end

local PRESETS: { [string]: { [string]: any } } = {
	dust = {
		Texture = SMOKE,
		Color = ColorSequence.new(Color3.fromRGB(214, 170, 132), Color3.fromRGB(150, 116, 96)),
		Lifetime = NumberRange.new(0.8, 1.6),
		Speed = NumberRange.new(8, 18),
		SpreadAngle = Vector2.new(80, 10),
		Size = sequence({ 1.5, 4, 6 }),
		Transparency = sequence({ 0.35, 0.6, 1 }),
		Drag = 4,
		Acceleration = Vector3.new(0, 2, 0),
		RotSpeed = NumberRange.new(-40, 40),
		LightInfluence = 1,
	},
	sparkle = {
		Texture = SPARKLE,
		Color = ColorSequence.new(Color3.fromRGB(255, 236, 170)),
		Lifetime = NumberRange.new(0.5, 1),
		Speed = NumberRange.new(6, 16),
		SpreadAngle = Vector2.new(70, 70),
		Size = sequence({ 0.9, 0.5, 0 }),
		Transparency = sequence({ 0, 0.2, 1 }),
		Drag = 3,
		Acceleration = Vector3.new(0, -12, 0),
		LightEmission = 1,
		LightInfluence = 0,
	},
	sparks = {
		Texture = SPARKLE,
		Color = ColorSequence.new(Color3.fromRGB(255, 220, 160), Color3.fromRGB(255, 120, 60)),
		Lifetime = NumberRange.new(0.2, 0.45),
		Speed = NumberRange.new(14, 30),
		SpreadAngle = Vector2.new(180, 180),
		Size = sequence({ 0.6, 0.3, 0 }),
		Transparency = sequence({ 0, 0.3, 1 }),
		Drag = 6,
		LightEmission = 1,
		LightInfluence = 0,
	},
	smoke = {
		Texture = SMOKE,
		Color = ColorSequence.new(Color3.fromRGB(90, 84, 88), Color3.fromRGB(40, 38, 44)),
		Lifetime = NumberRange.new(1.4, 2.4),
		Speed = NumberRange.new(4, 10),
		SpreadAngle = Vector2.new(60, 60),
		Size = sequence({ 3, 7, 10 }),
		Transparency = sequence({ 0.2, 0.5, 1 }),
		Drag = 2,
		Acceleration = Vector3.new(0, 5, 0),
		RotSpeed = NumberRange.new(-30, 30),
		LightInfluence = 1,
	},
	fire = {
		Texture = FIRE,
		Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), Color3.fromRGB(255, 90, 40)),
		Lifetime = NumberRange.new(0.25, 0.55),
		Speed = NumberRange.new(12, 24),
		SpreadAngle = Vector2.new(180, 180),
		Size = sequence({ 2.5, 5, 1 }),
		Transparency = sequence({ 0, 0.3, 1 }),
		Drag = 6,
		LightEmission = 0.9,
		LightInfluence = 0,
	},
	coins = {
		Texture = SPARKLE,
		Color = ColorSequence.new(Color3.fromRGB(255, 210, 80)),
		Lifetime = NumberRange.new(0.8, 1.3),
		Speed = NumberRange.new(12, 22),
		SpreadAngle = Vector2.new(50, 50),
		Size = sequence({ 1.1, 0.9, 0.4 }),
		Transparency = sequence({ 0, 0, 1 }),
		Acceleration = Vector3.new(0, -40, 0),
		RotSpeed = NumberRange.new(-200, 200),
		LightEmission = 0.6,
		LightInfluence = 0.3,
	},
	trail = {
		Texture = SPARKLE,
		Color = ColorSequence.new(Color3.fromRGB(255, 214, 110)),
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(0.5, 2),
		SpreadAngle = Vector2.new(180, 180),
		Size = sequence({ 0.5, 0.35, 0 }),
		Transparency = sequence({ 0, 0.3, 1 }),
		Rate = 40,
		LightEmission = 1,
		LightInfluence = 0,
	},
	stardust = {
		Texture = SPARKLE,
		Color = ColorSequence.new(Color3.fromRGB(255, 240, 190), Color3.fromRGB(170, 220, 255)),
		Lifetime = NumberRange.new(1.2, 2.2),
		Speed = NumberRange.new(1, 4),
		SpreadAngle = Vector2.new(180, 180),
		Size = sequence({ 1.6, 1, 0 }),
		Transparency = sequence({ 0, 0.25, 1 }),
		Rate = 70,
		Acceleration = Vector3.new(0, -3, 0),
		LightEmission = 1,
		LightInfluence = 0,
	},
}

-- Émetteur réglé selon un modèle ; éteint (pour les bouffées) sauf ceux qui ont un débit (Rate).
function CinemaFx.emitter(parent: Instance, preset: string): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Fx_" .. preset
	local props = PRESETS[preset]
	assert(props, "effet inconnu : " .. preset)
	for key, value in props do
		(emitter :: any)[key] = value
	end
	emitter.Enabled = false
	emitter.Parent = parent
	return emitter
end

-- Bouffée de particules (sans effet hors de Roblox).
function CinemaFx.emit(emitter: ParticleEmitter?, count: number)
	if emitter then
		pcall(function()
			emitter:Emit(count)
		end)
	end
end

-- Support invisible pour poser des particules n'importe où.
function CinemaFx.holder(parent: Instance, name: string): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = Vector3.new(1, 1, 1)
	p.Transparency = 1
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = CFrame.new(0, -500, 0)
	p.Parent = parent
	return p
end

-- ===== Interface =====

-- Vignette : les bords de l'écran assombris en dégradé.
function CinemaFx.vignette(parent: Instance, zIndex: number, strength: number?): Frame
	local frame = Instance.new("Frame")
	frame.Name = "Vignette"
	frame.BackgroundTransparency = 1
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = zIndex
	local edge = 1 - (strength or 0.55)
	for _, info in {
		{ size = UDim2.fromScale(1, 0.3), position = UDim2.fromScale(0, 0), rotation = 90 },
		{ size = UDim2.fromScale(1, 0.3), position = UDim2.fromScale(0, 0.7), rotation = -90 },
		{ size = UDim2.fromScale(0.22, 1), position = UDim2.fromScale(0, 0), rotation = 0 },
		{ size = UDim2.fromScale(0.22, 1), position = UDim2.fromScale(0.78, 0), rotation = 180 },
	} do
		local side = Instance.new("Frame")
		side.Name = "Edge"
		side.BackgroundColor3 = Color3.new(0, 0, 0)
		side.BorderSizePixel = 0
		side.Size = info.size
		side.Position = info.position
		side.ZIndex = zIndex
		local gradient = Instance.new("UIGradient")
		gradient.Rotation = info.rotation
		gradient.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, edge), NumberSequenceKeypoint.new(1, 1) })
		gradient.Parent = side
		side.Parent = frame
	end
	frame.Parent = parent
	return frame
end

-- Reflet lumineux qui traverse un titre : une copie blanche du texte, visible seulement dans une
-- bande étroite qui glisse de gauche à droite (CinemaFx.sweep, k de 0 à 1).
function CinemaFx.shine(label: TextLabel): UIGradient
	local copy = label:Clone()
	for _, child in copy:GetChildren() do
		if not child:IsA("UITextSizeConstraint") then
			child:Destroy()
		end
	end
	copy.Name = "ShineText"
	copy.AnchorPoint = Vector2.zero
	copy.Position = UDim2.fromScale(0, 0)
	copy.Size = UDim2.fromScale(1, 1)
	copy.Rotation = 0
	copy.BackgroundTransparency = 1
	copy.TextColor3 = Color3.new(1, 1, 1)
	copy.TextTransparency = 0
	copy.ZIndex = label.ZIndex + 1
	copy.Visible = false
	local gradient = Instance.new("UIGradient")
	gradient.Name = "Shine"
	gradient.Rotation = 20
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.44, 1),
		NumberSequenceKeypoint.new(0.5, 0.15),
		NumberSequenceKeypoint.new(0.56, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Offset = Vector2.new(-1, 0)
	gradient.Parent = copy
	copy.Parent = label
	return gradient
end

-- k : 0 -> 1, le reflet passe de gauche à droite (en dehors : caché).
function CinemaFx.sweep(gradient: UIGradient, k: number)
	gradient.Offset = Vector2.new(-1 + 2 * math.clamp(k, 0, 1), 0)
	local copy = gradient.Parent
	if copy and copy:IsA("GuiObject") then
		copy.Visible = k > 0 and k < 1
	end
end

-- Échelle « pop » d'un titre qui arrive (léger dépassement puis stabilisation).
function CinemaFx.pop(k: number): number
	if k <= 0 then
		return 0.85
	elseif k >= 1 then
		return 1
	end
	return 0.85 + 0.15 * (1 - (1 - k) ^ 3) + math.sin(k * math.pi) * 0.06
end

return CinemaFx
