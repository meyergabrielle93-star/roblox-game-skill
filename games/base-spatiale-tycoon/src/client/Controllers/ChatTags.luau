--[[
	ChatTags — ajoute [VIP] et le titre du joueur (champions de l'Arène, parrainage) devant ses messages.
	(Fonctionne avec le chat moderne TextChatService, activé par défaut.)
]]

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local ChatTags = {}

function ChatTags.init()
	TextChatService.OnIncomingMessage = function(message: TextChatMessage)
		local properties = Instance.new("TextChatMessageProperties")
		local source = message.TextSource
		if source then
			local speaker = Players:GetPlayerByUserId(source.UserId)
			local prefix = message.PrefixText
			if speaker and speaker:GetAttribute("Pass_VIP") == true then
				prefix = '<font color="#FFC83C">[VIP]</font> ' .. prefix
			end
			-- titre (champions de l'Arène, parrainage)
			local title = speaker and speaker:GetAttribute("Title")
			if typeof(title) == "string" and title ~= "" then
				local color = speaker:GetAttribute("TitleColor")
				local hex = if typeof(color) == "Color3" then color:ToHex() else "FFC83C"
				prefix = '<font color="#' .. hex .. '">[' .. title .. "]</font> " .. prefix
			end
			if prefix ~= message.PrefixText then
				properties.PrefixText = prefix
			end
		end
		return properties
	end
end

return ChatTags
