local FlexLove = require("libs.FlexLove")
local Color = FlexLove.Color

local RoundTimer = {}
RoundTimer.__index = RoundTimer

function RoundTimer.new()
	local self = setmetatable({}, RoundTimer)

	self.container = FlexLove.new({
		x = "37%",
		y = "1%",
		z = 1000,
		width = "26%",
		height = "8%",
		scaleCorners = 3,
		text = "Round time: 02:00",
		textColor = Color.new(0, 0, 0, 1),
		textSize = 27,
		textAlign = "center",
		backgroundColor = Color.new(1, 1, 1, 0.78),
	})

	return self
end

function RoundTimer:SetTime(Time)
	Time = math.max(0, math.floor(Time or 0))
	self.container.text = ("Round Time Left: %02d:%02d"):format(math.floor(Time / 60), Time % 60)
end

function RoundTimer:Destroy()
	if self.container then
		self.container:destroy()
		self.container = nil
	end
end

return RoundTimer
