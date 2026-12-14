--[[
	ReportStore — enregistrement des rapports de bugs et suggestions (DataStore).

	Tous les rapports sont dans une seule clé (« inbox »), du plus ancien au plus récent ;
	au-delà de Reports.maxStored, les plus anciens sont effacés.

	Lire les rapports dans Roblox Studio (jeu publié, « Enable Studio Access to API Services » activé),
	dans la barre de commande (Affichage > Barre de commande) :
	    require(game.ServerScriptService.Server.Services.ReportStore).print()
	ou seulement les 10 derniers :
	    require(game.ServerScriptService.Server.Services.ReportStore).print(10)
]]

local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Reports = require(Shared.Reports)

local ReportStore = {}

local KEY = "inbox"
local store: DataStore? = nil

local function getStore(): DataStore
	if not store then
		store = DataStoreService:GetDataStore(Config.DataStores.reports)
	end
	return store :: DataStore
end

local function asList(value: unknown): { Reports.Report }
	return if type(value) == "table" then value :: { Reports.Report } else {}
end

-- Ajoute un rapport. Renvoie true si l'enregistrement a réussi.
function ReportStore.add(report: Reports.Report): boolean
	local ok, err = pcall(function()
		getStore():UpdateAsync(KEY, function(current)
			local list = asList(current)
			table.insert(list, report)
			while #list > Reports.maxStored do
				table.remove(list, 1)
			end
			return list
		end)
	end)
	if not ok then
		warn("[Rapports] enregistrement impossible : " .. tostring(err))
	end
	return ok
end

-- Rapports enregistrés, du plus récent au plus ancien (nil si la lecture a échoué).
function ReportStore.list(): { Reports.Report }?
	local ok, value = pcall(function()
		return getStore():GetAsync(KEY)
	end)
	if not ok then
		warn("[Rapports] lecture impossible : " .. tostring(value))
		return nil
	end
	local list = asList(value)
	local newest = {}
	for index = #list, 1, -1 do
		table.insert(newest, list[index])
	end
	return newest
end

-- Supprime un rapport (traité). Renvoie true si l'opération a réussi.
function ReportStore.remove(id: string): boolean
	local ok, err = pcall(function()
		getStore():UpdateAsync(KEY, function(current)
			local list = asList(current)
			for index = #list, 1, -1 do
				if list[index].id == id then
					table.remove(list, index)
				end
			end
			return list
		end)
	end)
	if not ok then
		warn("[Rapports] suppression impossible : " .. tostring(err))
	end
	return ok
end

-- Affiche les rapports (texte complet) dans la fenêtre Sortie de Studio.
function ReportStore.print(count: number?)
	local list = ReportStore.list()
	if not list then
		print("Rapports illisibles : active « Enable Studio Access to API Services » (Paramètres du jeu > Sécurité).")
		return
	end
	print(string.format("%d rapport(s), du plus récent au plus ancien :", #list))
	for index, report in list do
		if count and index > count then
			break
		end
		print(Reports.summary(report))
	end
end

return ReportStore
