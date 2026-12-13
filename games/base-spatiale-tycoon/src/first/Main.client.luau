--[[
	Premier script lancé chez le joueur (ReplicatedFirst) : remplace l'écran de chargement
	de Roblox par celui du jeu.
]]

local ReplicatedFirst = game:GetService("ReplicatedFirst")

ReplicatedFirst:RemoveDefaultLoadingScreen()
require(script.Parent:WaitForChild("LoadingScreen")).run()
