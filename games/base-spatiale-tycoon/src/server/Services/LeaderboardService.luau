--[[
	LeaderboardService — classement mondial "Top constructeurs" (crédits gagnés au total).
	Affiché sur le grand panneau du hub. Mis à jour toutes les 2 minutes.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Format = require(Shared.Format)

local DataService = require(script.Parent.DataService)

local LeaderboardService = {}

local store: OrderedDataStore? = nil
local names: { [number]: string } = {}

local function nameFor(userId: number): string
	if names[userId] then
		return names[userId]
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.DisplayName
		return player.DisplayName
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	if ok and name then
		names[userId] = name
		return name
	end
	return "Joueur " .. userId
end

-- Envoie le score d'un joueur (appel bloquant : à lancer dans un task.spawn si besoin).
function LeaderboardService.submitValue(userId: number, value: number)
	if not store or value <= 0 then
		return
	end
	local ok, err = pcall(function()
		(store :: OrderedDataStore):SetAsync(tostring(userId), math.floor(value))
	end)
	if not ok then
		warn("[Leaderboard] Envoi impossible : " .. tostring(err))
	end
end

function LeaderboardService.scoreOf(player: Player): number
	local profile = DataService.getProfile(player)
	return if profile then profile.Data.stats.totalEarned else 0
end

local function render(entries: { { name: string, value: number } }?)
	local board = Workspace:FindFirstChild("World")
	board = board and board:FindFirstChild("Hub")
	board = board and board:FindFirstChild("LeaderboardBoard")
	local gui = board and board:FindFirstChildOfClass("SurfaceGui")
	local list = gui and gui:FindFirstChild("List")
	if not list then
		return
	end
	for i = 1, Config.LeaderboardSize do
		local row = list:FindFirstChild("Row" .. i)
		if row and row:IsA("TextLabel") then
			local entry = entries and entries[i]
			if entry then
				row.Text = string.format("%d. %s — %s", i, entry.name, Format.credits(entry.value))
			elseif i == 1 and entries == nil then
				row.Text = "Classement indisponible (Studio ?)"
			else
				row.Text = ""
			end
		end
	end
end

function LeaderboardService.refresh()
	if not store then
		render(nil)
		return
	end
	local ok, result = pcall(function()
		local pages = (store :: OrderedDataStore):GetSortedAsync(false, Config.LeaderboardSize)
		return pages:GetCurrentPage()
	end)
	if not ok then
		warn("[Leaderboard] Lecture impossible : " .. tostring(result))
		render(nil)
		return
	end
	local entries = {}
	for _, entry in result do
		table.insert(entries, { name = nameFor(tonumber(entry.key) or 0), value = entry.value })
	end
	render(entries)
end

function LeaderboardService.init()
	local ok, result = pcall(DataStoreService.GetOrderedDataStore, DataStoreService, Config.DataStores.leaderboard)
	if ok then
		store = result
	end
	task.spawn(function()
		task.wait(10)
		while true do
			for _, player in Players:GetPlayers() do
				LeaderboardService.submitValue(player.UserId, LeaderboardService.scoreOf(player))
			end
			LeaderboardService.refresh()
			task.wait(Config.LeaderboardRefresh)
		end
	end)
end

return LeaderboardService
