--[[
	DayNight — cycle jour/nuit de la planète.

	Le temps vient de l'horloge du serveur : tous les joueurs voient la même heure, sans aucun
	échange réseau. Une journée complète dure DAY + NIGHT minutes :
	  - le jour : de 6 h (lever) à 18 h 30 (coucher), ciel pâle et brumeux, horizon poussiéreux ;
	  - l'aube et le crépuscule : lumière dorée rasante, rayons du soleil, longues ombres ;
	  - la nuit : de 18 h 30 à 6 h, ciel étoilé ; les lampes, câbles et hublots éclairent la base.

	Chaque « ambiance » (aube, jour, crépuscule, nuit) donne les réglages de la lumière ;
	entre deux ambiances, les valeurs se fondent doucement.
	Le contrôleur client (DayNightController) applique ces valeurs à Lighting.
]]

local DayNight = {}

DayNight.Enabled = true
DayNight.DayMinutes = 20 -- lever -> coucher
DayNight.NightMinutes = 10 -- coucher -> lever
DayNight.SunriseHour = 6
DayNight.SunsetHour = 18.5

export type Preset = {
	ambient: Color3,
	outdoorAmbient: Color3,
	brightness: number,
	exposure: number,
	atmosphereColor: Color3,
	atmosphereDecay: Color3,
	density: number,
	haze: number,
	glare: number,
	cloudColor: Color3,
	cloudCover: number,
	tint: Color3,
	saturation: number,
	contrast: number,
	rays: number, -- rayons du soleil (0 = aucun) : forts quand le soleil est bas
	far: number, -- flou des lointains (0..1) : profondeur de l'image, comme un objectif de film
	night: number, -- 0 = plein jour, 1 = pleine nuit (lampes allumées)
}

--[[
	Rendu « film » : ombres plus sombres que la lumière (la lumière ambiante est basse, le ciel
	éclaire et se reflète sur les matières), couleurs un peu désaturées et contrastées, chaleur
	de l'heure dorée à l'aube et au crépuscule, nuit bleutée mais lisible.
]]
DayNight.Presets = {
	night = {
		ambient = Color3.fromRGB(46, 52, 84),
		outdoorAmbient = Color3.fromRGB(78, 88, 136),
		brightness = 1.2,
		exposure = 0.3,
		atmosphereColor = Color3.fromRGB(80, 88, 160),
		atmosphereDecay = Color3.fromRGB(32, 28, 84),
		density = 0.32,
		haze = 1.2,
		glare = 0,
		cloudColor = Color3.fromRGB(58, 64, 108),
		cloudCover = 0.35,
		tint = Color3.fromRGB(214, 224, 255),
		saturation = -0.12,
		contrast = 0.16,
		rays = 0,
		far = 0.1,
		night = 1,
	},
	dawn = {
		ambient = Color3.fromRGB(92, 78, 96),
		outdoorAmbient = Color3.fromRGB(150, 118, 128),
		brightness = 2.4,
		exposure = 0.12,
		atmosphereColor = Color3.fromRGB(255, 170, 150),
		atmosphereDecay = Color3.fromRGB(116, 74, 136),
		density = 0.34,
		haze = 2.1,
		glare = 0.7,
		cloudColor = Color3.fromRGB(255, 186, 176),
		cloudCover = 0.42,
		tint = Color3.fromRGB(255, 232, 214),
		saturation = -0.02,
		contrast = 0.16,
		rays = 0.1,
		far = 0.16,
		night = 0.35,
	},
	day = {
		ambient = Color3.fromRGB(88, 86, 94),
		outdoorAmbient = Color3.fromRGB(122, 118, 128),
		brightness = 3.1,
		exposure = 0,
		-- ciel pâle et brumeux, horizon poussiéreux : plus réaliste qu'un bleu franc
		atmosphereColor = Color3.fromRGB(206, 212, 222),
		atmosphereDecay = Color3.fromRGB(170, 136, 116),
		density = 0.32,
		haze = 2.1,
		glare = 0.35,
		cloudColor = Color3.fromRGB(236, 232, 228),
		cloudCover = 0.46,
		tint = Color3.fromRGB(255, 245, 232),
		saturation = -0.08,
		contrast = 0.15,
		rays = 0.035,
		far = 0.14,
		night = 0,
	},
	dusk = {
		ambient = Color3.fromRGB(96, 78, 92),
		outdoorAmbient = Color3.fromRGB(156, 120, 124),
		brightness = 2.6,
		exposure = 0.15,
		atmosphereColor = Color3.fromRGB(255, 160, 104),
		atmosphereDecay = Color3.fromRGB(110, 64, 116),
		density = 0.36,
		haze = 2.4,
		glare = 0.85,
		cloudColor = Color3.fromRGB(255, 164, 132),
		cloudCover = 0.42,
		tint = Color3.fromRGB(255, 230, 204),
		saturation = -0.02,
		contrast = 0.18,
		rays = 0.11,
		far = 0.18,
		night = 0.45,
	},
} :: { [string]: Preset }

-- Heures (0..24) des ambiances ; entre deux, mélange. La liste fait le tour du cadran.
DayNight.Keys = {
	{ hour = 0, preset = "night" },
	{ hour = 5.0, preset = "night" },
	{ hour = 6.3, preset = "dawn" },
	{ hour = 8.2, preset = "day" },
	{ hour = 16.4, preset = "day" },
	{ hour = 18.3, preset = "dusk" },
	{ hour = 19.8, preset = "night" },
	{ hour = 24, preset = "night" },
}

function DayNight.cycleSeconds(): number
	return (DayNight.DayMinutes + DayNight.NightMinutes) * 60
end

-- Heure de la journée (0..24) à un instant donné de l'horloge du serveur (secondes).
function DayNight.clockAt(serverTime: number): number
	local length = DayNight.cycleSeconds()
	local phase = (serverTime % length) / length
	local dayShare = DayNight.DayMinutes / (DayNight.DayMinutes + DayNight.NightMinutes)
	local rise, set = DayNight.SunriseHour, DayNight.SunsetHour
	local hour
	if phase < dayShare then
		hour = rise + (set - rise) * (phase / dayShare)
	else
		hour = set + (24 - set + rise) * ((phase - dayShare) / (1 - dayShare))
	end
	return hour % 24
end

local function lerpPreset(a: Preset, b: Preset, k: number): Preset
	local out = {}
	for key, value in a do
		local other = (b :: any)[key]
		if typeof(value) == "Color3" then
			out[key] = value:Lerp(other, k)
		else
			out[key] = value + (other - value) * k
		end
	end
	return out :: any
end

-- Réglages de lumière pour une heure donnée (mélange doux entre ambiances voisines).
function DayNight.presetAt(hour: number): Preset
	local h = hour % 24
	local keys = DayNight.Keys
	for i = 1, #keys - 1 do
		local a, b = keys[i], keys[i + 1]
		if h >= a.hour and h <= b.hour then
			local span = b.hour - a.hour
			local k = if span > 0 then (h - a.hour) / span else 0
			k = k * k * (3 - 2 * k) -- transition douce
			return lerpPreset(DayNight.Presets[a.preset], DayNight.Presets[b.preset], k)
		end
	end
	return DayNight.Presets.night
end

-- Vrai pendant la nuit (lampes allumées).
function DayNight.isNight(hour: number): boolean
	return DayNight.presetAt(hour).night >= 0.5
end

return DayNight
