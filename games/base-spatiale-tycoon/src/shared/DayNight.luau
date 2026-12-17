--[[
	DayNight — cycle jour/nuit de la planète.

	Le temps vient de l'horloge du serveur : tous les joueurs voient la même heure, sans aucun
	échange réseau. Une journée complète dure DAY + NIGHT minutes :
	  - le jour : de 6 h (lever) à 18 h 30 (coucher), ciel pâle et brumeux, horizon poussiéreux ;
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
	night: number, -- 0 = plein jour, 1 = pleine nuit (lampes allumées)
}

DayNight.Presets = {
	night = {
		ambient = Color3.fromRGB(78, 82, 122),
		outdoorAmbient = Color3.fromRGB(104, 110, 168),
		brightness = 1.4,
		exposure = 0.25,
		atmosphereColor = Color3.fromRGB(92, 96, 178),
		atmosphereDecay = Color3.fromRGB(40, 32, 96),
		density = 0.3,
		haze = 1.0,
		glare = 0,
		cloudColor = Color3.fromRGB(70, 74, 120),
		cloudCover = 0.35,
		tint = Color3.fromRGB(222, 228, 255),
		saturation = -0.05,
		contrast = 0.1,
		night = 1,
	},
	dawn = {
		ambient = Color3.fromRGB(112, 96, 118),
		outdoorAmbient = Color3.fromRGB(170, 140, 160),
		brightness = 2.2,
		exposure = 0.15,
		atmosphereColor = Color3.fromRGB(255, 176, 170),
		atmosphereDecay = Color3.fromRGB(122, 84, 146),
		density = 0.32,
		haze = 1.5,
		glare = 0.4,
		cloudColor = Color3.fromRGB(255, 196, 200),
		cloudCover = 0.42,
		tint = Color3.fromRGB(255, 238, 236),
		saturation = 0.04,
		contrast = 0.1,
		night = 0.35,
	},
	day = {
		ambient = Color3.fromRGB(112, 108, 118),
		outdoorAmbient = Color3.fromRGB(150, 146, 156),
		brightness = 2.9,
		exposure = 0.05,
		-- ciel pâle et brumeux, horizon poussiéreux : plus réaliste qu'un bleu franc
		atmosphereColor = Color3.fromRGB(206, 214, 226),
		atmosphereDecay = Color3.fromRGB(168, 138, 122),
		density = 0.3,
		haze = 1.9,
		glare = 0.3,
		cloudColor = Color3.fromRGB(238, 236, 236),
		cloudCover = 0.46,
		tint = Color3.fromRGB(255, 247, 238),
		saturation = -0.02,
		contrast = 0.1,
		night = 0,
	},
	dusk = {
		ambient = Color3.fromRGB(112, 100, 122),
		outdoorAmbient = Color3.fromRGB(176, 150, 160),
		brightness = 2.6,
		exposure = 0.2,
		atmosphereColor = Color3.fromRGB(255, 172, 122),
		atmosphereDecay = Color3.fromRGB(112, 70, 122),
		density = 0.34,
		haze = 1.6,
		glare = 0.55,
		cloudColor = Color3.fromRGB(255, 176, 150),
		cloudCover = 0.42,
		tint = Color3.fromRGB(255, 240, 228),
		saturation = 0.02,
		contrast = 0.12,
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
