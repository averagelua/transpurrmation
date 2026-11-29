local FlexLove = require("libs.FlexLove")
local Color = FlexLove.Color

local ChatBox = {}
ChatBox.__index = ChatBox

function ChatBox.new(OnSend)
	local self = setmetatable({}, ChatBox)

	self.OnSend = OnSend
	self.messages = {}

	self.container = FlexLove.new({
		x = "1%",
		y = "1%",
		z = 1050,
		width = "34%",
		height = "29%",
		positioning = "flex",
		flexDirection = "vertical",
		justifyContent = "space-between",
		alignItems = "stretch",
		gap = 3,
		padding = { top = 7, right = 7, bottom = 7, left = 7 },
		backgroundColor = Color.new(0.06, 0.07, 0.10, 0.78),
	})

	self.historyElement = FlexLove.new({
		parent = self.container,
		text = "",
		textSize = 13,
		width = "100%",
		height = "58%",
		textWrap = "char",
		textColor = Color.new(1, 1, 1, 1),
	})

	self.input = FlexLove.new({
		parent = self.container,
		editable = true,
		text = "",
		placeholder = "Press Enter to send a message...",
		textSize = 13,
		width = "100%",
		height = "21%",
		padding = { top = 4, right = 6, bottom = 4, left = 6 },
		backgroundColor = Color.new(0.93, 0.94, 0.97, 1),
		textColor = Color.new(0.08, 0.09, 0.12, 1),
		onEnter = function()
			self:Submit()
		end,
	})

	return self
end

function ChatBox:RefreshHistory()
	local Lines = {}
	for _, Message in ipairs(self.messages) do
		table.insert(Lines, ("[%s] %s"):format(Message.name, Message.content))
	end
	if self.historyElement then
		self.historyElement.text = table.concat(Lines, "\n")
	end
end

function ChatBox:Update()
	local Now = love.timer.getTime()
	local HistoryChanged = false

	for Index = #self.messages, 1, -1 do
		local Message = self.messages[Index]
		if Message.isSystem and Message.expires and Message.expires <= Now then
			table.remove(self.messages, Index)
			HistoryChanged = true
		end
	end

	if HistoryChanged then
		self:RefreshHistory()
	end
end

function ChatBox:FocusInput()
	if self.input then
		self.input:focus()
	end
end

function ChatBox:Submit()
	if not self.input then
		return
	end

	local Message = (self.input.text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if Message == "" then
		return
	end

	local Sent = true
	if self.OnSend then
		Sent = self.OnSend(Message) ~= false
	end
	if not Sent then
		return
	end
	self.input:setText("")
	FlexLove.clearFocus()
end

function ChatBox:AddMessage(Data)
	if type(Data) ~= "table" then
		return
	end

	local Name = Data.isSystem and "Server" or (Data.name or "Player")
	local Content = tostring(Data.content or "")
	if Content == "" then
		return
	end

	local IsSystem = Data.isSystem == true
	table.insert(self.messages, {
		name = Name,
		content = Content,
		isSystem = IsSystem,
	})

	while #self.messages > 8 do
		table.remove(self.messages, 1)
	end

	self:RefreshHistory()
end

function ChatBox:IsInputFocused()
	return self.input ~= nil and self.input:isFocused()
end

function ChatBox:Destroy()
	FlexLove.clearFocus()
	if self.container then
		self.container:destroy()
		self.container = nil
	end
	self.historyElement = nil
	self.input = nil
	self.messages = {}
	self.OnSend = nil
end

return ChatBox
