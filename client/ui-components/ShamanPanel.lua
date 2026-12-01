local FlexLove = require("libs.FlexLove")
local Color = FlexLove.Color

local COOLDOWN_BAR_COLOR = Color.fromHex("#03bafc")

local ShamanPanel = {}
ShamanPanel.__index = ShamanPanel

function ShamanPanel.new(OnSelectObject)
	local self = setmetatable({}, ShamanPanel)

	self.container = FlexLove.new({
		x = "72%",
		y = "1%",
		z = 1100,
		width = "25%",
		height = "25%",
		positioning = "flex",
		flexDirection = "vertical",
		justifyContent = "center",
		alignItems = "center",
		gap = 2,
		padding = { top = 4, right = 6, bottom = 4, left = 6 },
		backgroundColor = Color.new(0.06, 0.07, 0.10, 0.78),
		borderColor = Color.new(1, 0.82, 0.35, 0.9),
		borderWidth = 2,
	})

	self.hintText = FlexLove.new({
		text = "Press 'r' to rotate object",
		x = "72%",
		y = "27%",
		width = "25%",
		textAlign = "center-center",
		textSize = 15,
	})

	FlexLove.new({
		parent = self.container,
		text = "Shaman Objects",
		textAlign = "center",
		textSize = 16,
		width = "100%",
		height = "18%",
		textColor = Color.new(1, 1, 1),
	})

	self.cooldownContainer = FlexLove.new({
		parent = self.container,
		width = "100%",
		height = "15%",
		backgroundColor = Color.new(0, 0, 0),
		positioning = "flex",
		flexDirection = "horizontal",
		alignItems = "center",
	})

	self.cooldownBar = FlexLove.new({
		parent = self.cooldownContainer,
		backgroundColor = COOLDOWN_BAR_COLOR,
		height = "100%",
		width = "100%",
	})

	self.objectButtons = {}
	self.objectRow = FlexLove.new({
		parent = self.container,
		width = "100%",
		height = "26%",
		positioning = "flex",
		flexDirection = "horizontal",
		justifyContent = "space-evenly",
		alignItems = "center",
		gap = 4,
	})

	local function AddRowButton(ObjectType, Label)
		local Button = FlexLove.new({
			parent = self.objectRow,
			text = Label,
			textAlign = "center-center",
			textSize = 15,
			width = "31%",
			height = "90%",
			backgroundColor = Color.new(0.24, 0.27, 0.34, 1),
			textColor = Color.new(1, 1, 1, 1),
			onEvent = function(Element, Event)
				if Event.type == "click" then
					OnSelectObject(ObjectType)
					self:SetSelected(ObjectType)
				end
			end,
		})
		self.objectButtons[ObjectType] = Button
	end

	AddRowButton("plank", "Plank")
	AddRowButton("box", "Box")
	AddRowButton("wedge", "Wedge")

	self:SetSelected("plank")
	return self
end

function ShamanPanel:SetSelected(ObjectType)
	for Type, Button in pairs(self.objectButtons) do
		if Type == ObjectType then
			Button.backgroundColor = Color.new(0.58, 0.39, 0.18, 1)
		else
			Button.backgroundColor = Color.new(0.24, 0.27, 0.34, 1)
		end
	end
end

function ShamanPanel:SetCooldown(Remaining, TotalCooldownTime)
	if Remaining > 0 then
		if self.cooldownBar then
			self.cooldownBar:destroy()
		end
		self.cooldownBar = FlexLove.new({
			parent = self.cooldownContainer,
			backgroundColor = COOLDOWN_BAR_COLOR,
			height = "100%",
			width = tostring((TotalCooldownTime - Remaining) / TotalCooldownTime * 100) .. "%",
		})
	end
end

function ShamanPanel:Destroy()
	if self.container then
		self.container:destroy()
		self.container = nil
	end
	if self.hintText then
		self.hintText:destroy()
		self.hintText = nil
	end
	self.objectButtons = {}
	self.objectRow = nil
	self.rotateButton = nil
	self.cooldownContainer = nil
	self.cooldownBar = nil
end

return ShamanPanel
