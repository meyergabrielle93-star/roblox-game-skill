--[[
	DayNight — cycle jour/nuit de la planète.

	Le temps vient de l'horloge du serveur : tous les joueurs voient la même heure, sans aucun
	échange réseau. Une journée complète dure DAY + NIGHT minutes :
	  - le jour : de 6 h (lever) à 18 h 30 (coucher), ciel caramel poussiéreux, comme sur Mars ;
	  - l'aube et le crépuscule : lumière rasante, halo bleuté autour du soleil, longues ombres ;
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
	Style réaliste, ciel de Mars : le jour, un ciel caramel poussiéreux (la poussière en
	suspension diffuse la lumière) ; au coucher et au lever, un halo bleuté autour du soleil,
	comme sur les photos des rovers ; la nuit, un ciel noir et étoilé, lumière froide et faible.
	Lumière ambiante basse (ombres profondes), couleurs un peu désaturées et contrastées.
]]
DayNight.Presets = {
	night = {
		ambient = Color3.fromRGB(40, 42, 54),
		outdoorAmbient = Color3.fromRGB(66, 70, 92),
		brightness = 1.1,
		exposure = 0.35,
		atmosphereColor = Color3.fromRGB(62, 64, 88),
		atmosphereDecay = Color3.fromRGB(28, 24, 38),
		density = 0.3,
		haze = 1.0,
		glare = 0,
		cloudColor = Color3.fromRGB(46, 44, 54),
		cloudCover = 0.18,
		tint = Color3.fromRGB(214, 222, 246),
		saturation = -0.18,
		contrast = 0.16,
		rays = 0,
		far = 0.1,
		night = 1,
	},
	dawn = {
		ambient = Color3.fromRGB(78, 72, 78),
		outdoorAmbient = Color3.fromRGB(122, 112, 118),
		brightness = 2.3,
		exposure = 0.15,
		-- halo bleuté autour du soleil bas, reste du ciel brun-gris
		atmosphereColor = Color3.fromRGB(150, 172, 206),
		atmosphereDecay = Color3.fromRGB(112, 82, 70),
		density = 0.38,
		haze = 2.3,
		glare = 0.8,
		cloudColor = Color3.fromRGB(176, 162, 160),
		cloudCover = 0.2,
		tint = Color3.fromRGB(244, 238, 240),
		saturation = -0.08,
		contrast = 0.17,
		rays = 0.1,
		far = 0.16,
		night = 0.35,
	},
	day = {
		ambient = Color3.fromRGB(90, 80, 74),
		outdoorAmbient = Color3.fromRGB(128, 112, 100),
		brightness = 3,
		exposure = 0,
		-- ciel caramel poussiéreux, horizon brun
		atmosphereColor = Color3.fromRGB(210, 170, 132),
		atmosphereDecay = Color3.fromRGB(156, 108, 80),
		density = 0.38,
		haze = 2.6,
		glare = 0.25,
		cloudColor = Color3.fromRGB(216, 188, 160),
		cloudCover = 0.22,
		tint = Color3.fromRGB(255, 242, 228),
		saturation = -0.1,
		contrast = 0.15,
		rays = 0.035,
		far = 0.14,
		night = 0,
	},
	dusk = {
		ambient = Color3.fromRGB(76, 68, 76),
		outdoorAmbient = Color3.fromRGB(116, 104, 114),
		brightness = 2.5,
		exposure = 0.18,
		-- coucher de soleil martien : halo bleu autour du soleil, ciel brun sombre ailleurs
		atmosphereColor = Color3.fromRGB(140, 166, 208),
		atmosphereDecay = Color3.fromRGB(96, 64, 56),
		density = 0.4,
		haze = 2.4,
		glare = 0.9,
		cloudColor = Color3.fromRGB(150, 140, 150),
		cloudCover = 0.2,
		tint = Color3.fromRGB(240, 236, 242),
		saturation = -0.06,
		contrast = 0.18,
		rays = 0.12,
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
