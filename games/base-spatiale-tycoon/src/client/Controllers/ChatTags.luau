--[[
	ChatTags — ajoute [VIP] devant les messages des joueurs qui ont le pass VIP.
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
			if speaker and speaker:GetAttribute("Pass_VIP") == true then
				properties.PrefixText = '<font color="#FFC83C">[VIP]</font> ' .. message.PrefixText
			end
		end
		return properties
	end
end

return ChatTags
