local GameController = require("controllers.GameController")
local FlexLove = require("libs.FlexLove")
local Color = FlexLove.Color

local SelectName = {}
SelectName.__index = SelectName

function SelectName.new()
	local self = setmetatable({}, SelectName)

	self.window = FlexLove.new({
		x = "0%",
		y = "0%",
		z = 1000,
		width = "100%",
		height = "100%",
		scaleCorners = 3,
		positioning = "flex",
		flexDirection = "vertical",
		justifyContent = "center",
		alignItems = "center",
		gap = 10,
	})

	self.panel = FlexLove.new({
		parent = self.window,
		width = "48%",
		height = "42%",
		positioning = "flex",
		flexDirection = "vertical",
		justifyContent = "center",
		alignItems = "center",
		gap = 9,
		padding = { top = 18, right = 20, bottom = 18, left = 20 },
		backgroundColor = Color.new(0.20, 0.21, 0.24, 0.94),
		borderColor = Color.new(0.62, 0.64, 0.68, 0.95),
		borderWidth = 2,
	})

	-- Header
	FlexLove.new({
		parent = self.panel,
		text = "Select your name:",
		textAlign = "center",
		textSize = 35,
		width = "100%",
		textColor = Color.new(1, 1, 1, 1),
		margin = { bottom = 10 },
	})

	-- Name input
	local NameInput = FlexLove.new({
		editable = true,
		parent = self.panel,
		text = "",
		textAlign = "center-left",
		textSize = "md",
		width = "30%",
		backgroundColor = Color.new(1, 1, 1, 1),
		textColor = Color.new(0, 0, 0, 1),
		onEnter = SubmitName,
	})

	self.status = FlexLove.new({
		parent = self.panel,
		text = "Choose a unique username.",
		textAlign = "center",
		textSize = 15,
		width = "100%",
		textColor = Color.new(1, 0.86, 0.52, 1),
	})

	function SubmitName()
		GameController.selectName(NameInput.text)
	end

	-- Submit button
	FlexLove.new({
		parent = self.panel,
		text = "Submit",
		textAlign = "center",
		backgroundColor = Color.new(1, 1, 1, 1),
		textColor = Color.new(0, 0, 0, 1),
		width = "30%",
		height = "12%",
		textSize = 15,
		onEvent = function(element, event)
			if event.type == "click" then
				SubmitName()
			end
		end,
	})

	return self
end

function SelectName:SetStatus(Message)
	if self.status then
		self.status.text = Message or ""
	end
end

function SelectName:destroy()
	FlexLove.clearFocus()
	if self.window then
		self.window:destroy()
		self.window = nil
	end
	self.panel = nil
	self.input = nil
	self.status = nil
end

return SelectName
