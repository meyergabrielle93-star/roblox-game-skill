--[[
	Reports — rapports de bugs et suggestions envoyés par les joueurs (règles communes).

	Le joueur écrit son message dans le menu 📝 Signaler ; le serveur le vérifie, y joint le contexte
	(pseudo, base, version du jeu, appareil) et l'enregistre dans une DataStore.
	Le créateur du jeu (et les identifiants de `Config.AdminUserIds`) les lit :
	  - en jeu : section « Rapports reçus » du même menu ;
	  - dans Studio : barre de commande, voir ReportStore.print (README).
]]

local Reports = {}

Reports.minLength = 10 -- caractères minimum (évite les messages vides ou « bug »)
Reports.maxLength = 500 -- caractères maximum
Reports.cooldown = 60 -- secondes entre deux envois d'un même joueur
Reports.perSession = 5 -- envois maximum par joueur et par partie
Reports.maxStored = 300 -- rapports gardés (les plus anciens sont effacés au-delà)
Reports.adminPageSize = 40 -- rapports affichés dans le menu du créateur

Reports.Kinds = {
	{ id = "bug", label = "🐞 Bug", placeholder = "Que s'est-il passé ? Où étais-tu, que faisais-tu ? Qu'aurait-il dû se passer ?" },
	{ id = "idea", label = "💡 Suggestion", placeholder = "Ton idée ou ta recommandation pour améliorer le jeu…" },
}
Reports.KindById = {} :: { [string]: { id: string, label: string, placeholder: string } }
for _, kind in Reports.Kinds do
	Reports.KindById[kind.id] = kind
end

Reports.Devices = { pc = "Ordinateur", mobile = "Mobile", console = "Console", vr = "VR" }

export type Report = {
	id: string,
	kind: string,
	text: string, -- texte brut (lu dans Studio)
	filtered: string?, -- texte filtré par Roblox (affiché en jeu)
	userId: number,
	name: string,
	time: number,
	placeVersion: number,
	device: string,
	plotId: number?,
	rebirths: number?,
	server: string?,
}

local function utf8Length(text: string): number
	return utf8.len(text) or #text
end

-- Coupe un texte à `count` caractères (sans casser un caractère accentué ou un emoji).
local function utf8Cut(text: string, count: number): string
	if utf8Length(text) <= count then
		return text
	end
	local stop = utf8.offset(text, count + 1)
	return if stop then string.sub(text, 1, stop - 1) else text
end

-- Nettoie le texte d'un joueur : caractères de contrôle retirés, espaces et sauts de ligne resserrés,
-- longueur bornée. Renvoie nil si le texte n'est pas valide (pas une chaîne, UTF-8 invalide, trop court).
function Reports.sanitize(text: unknown): string?
	if type(text) ~= "string" or #text > Reports.maxLength * 8 or utf8.len(text) == nil then
		return nil
	end
	local clean = string.gsub(text, "\r\n?", "\n")
	clean = string.gsub(clean, "\t", " ")
	clean = string.gsub(clean, "[%z\1-\9\11-\31\127]", "")
	clean = string.gsub(clean, " +", " ")
	clean = string.gsub(clean, " *\n *", "\n")
	clean = string.gsub(clean, "\n\n\n+", "\n\n")
	clean = string.match(clean, "^%s*(.-)%s*$") or ""
	clean = utf8Cut(clean, Reports.maxLength)
	if utf8Length(clean) < Reports.minLength then
		return nil
	end
	return clean
end

function Reports.length(text: string): number
	return utf8Length(text)
end

function Reports.validKind(kind: unknown): boolean
	return type(kind) == "string" and Reports.KindById[kind] ~= nil
end

function Reports.validDevice(device: unknown): string
	return if type(device) == "string" and Reports.Devices[device] then device else "pc"
end

-- Date lisible (UTC) : « 14/12 18:05 ».
function Reports.dateText(time: number): string
	return os.date("!%d/%m %H:%M", time) :: string
end

-- Résumé d'une ligne (Studio, sortie console).
function Reports.summary(report: Report): string
	local kind = Reports.KindById[report.kind]
	return string.format(
		"[%s UTC] %s · %s (id %d) · v%d · %s%s : %s",
		Reports.dateText(report.time),
		if kind then kind.label else report.kind,
		report.name,
		report.userId,
		report.placeVersion,
		Reports.Devices[report.device] or report.device,
		if report.plotId then " · base " .. report.plotId else "",
		report.text
	)
end

return Reports
