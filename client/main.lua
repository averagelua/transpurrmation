local FlexLove = require("libs.FlexLove")
local ScreenController = require("controllers.ScreenController")
local GameController = require("controllers.GameController")
local WorldController = require("controllers.WorldController")

function love.load()
	FlexLove.init()
	love.keyboard.setKeyRepeat(true) -- needed for text editing (arrows, backspace, etc.)
	love.window.setMode(960, 640)

	ScreenController.init()
	ScreenController.setScreen("MainMenu")
end

function love.update(dt)
	FlexLove.update(dt)
	GameController.update(dt)
	WorldController.update(dt)
end

function love.draw()
	WorldController.draw()
	FlexLove.draw()
end

function love.mousepressed(x, y, button)
	if button == 1 then
		GameController.tryPlaceShamanObject(x, y)
	end
end

function love.quit()
	GameController.disconnect()
end

function love.resize()
	FlexLove.resize()
end
function love.textinput(text)
	FlexLove.textinput(text)
end
function love.keypressed(key, sc, rep)
	if key == "return" then
		GameController.focusChatInputOnEnter()
	elseif key == "r" then
		if not WorldController.inputBlockedCallback or not WorldController.inputBlockedCallback() then
			GameController.rotateShamanObject()
		end
	end
	FlexLove.keypressed(key, sc, rep)
end
function love.wheelmoved(dx, dy)
	FlexLove.wheelmoved(dx, dy)
end
function love.touchpressed(id, x, y, dx, dy, p)
	FlexLove.touchpressed(id, x, y, dx, dy, p)
end
function love.touchmoved(id, x, y, dx, dy, p)
	FlexLove.touchmoved(id, x, y, dx, dy, p)
end
function love.touchreleased(id, x, y, dx, dy, p)
	FlexLove.touchreleased(id, x, y, dx, dy, p)
end
