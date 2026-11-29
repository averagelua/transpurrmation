local sti = require("shared.libs.sti.init")
local CharacterController = require("controllers.CharacterController")
local SpriteAnimator = require("controllers.SpriteAnimator")
local MapCollision = require("shared.libs.MapCollision")

local WorldController = {
	currentCharacterController = nil,
	inputBlockedCallback = nil,
}

local currentMap = nil
local currentMapData = nil
local currentWorld = nil
local terrainPolygons = {}
local placementPreview = nil
local characterSprites = {}
local shamanObjects = {}
local catImage = nil
local fishImage = nil
local fishImageChecked = false
local physicsAccumulator = 0

local PHYSICS_STEP = 1 / 60
local SPRITE_SCALE = 3

local SHAMAN_OBJECT_DEFINITIONS = MapCollision.OBJECT_DEFINITIONS

local function CopyPosition(Position)
	return {
		x = Position.x,
		y = Position.y,
	}
end

local function GetFootController(Fixture)
	local Data = Fixture and Fixture:getUserData()
	if type(Data) == "table" and Data.type == "playerFoot" then
		return Data.controller
	end
	return nil
end

local function BeginContact(FixtureA, FixtureB, Contact)
	local Controller = GetFootController(FixtureA)
	local OtherFixture = FixtureB

	if not Controller then
		Controller = GetFootController(FixtureB)
		OtherFixture = FixtureA
	end

	if Controller and OtherFixture and not OtherFixture:isSensor() then
		Controller:SetGroundContact(Contact, true)
	end
end

local function EndContact(FixtureA, FixtureB, Contact)
	local Controller = GetFootController(FixtureA)
	if not Controller then
		Controller = GetFootController(FixtureB)
	end

	if Controller then
		Controller:SetGroundContact(Contact, false)
	end
end

local function LoadFishImage()
	if fishImageChecked then
		return fishImage
	end
	fishImageChecked = true

	if love.filesystem.getInfo("assets/sprites/fish.png") then
		local Success, Image = pcall(love.graphics.newImage, "assets/sprites/fish.png")
		if Success then
			fishImage = Image
			fishImage:setFilter("nearest", "nearest")
		end
	end

	return fishImage
end

local function DrawFishIndicator(X, Y)
	local Image = LoadFishImage()
	if Image then
		local Scale = math.min(2, 22 / math.max(Image:getWidth(), Image:getHeight()))
		love.graphics.setColor(1, 1, 1, 1)
		love.graphics.draw(Image, X - Image:getWidth() * Scale / 2, Y, 0, Scale, Scale)
	end
end

local function DrawShamanObject(Object)
	local Definition = SHAMAN_OBJECT_DEFINITIONS[Object.data.type]
	if not Definition or not Object.body or not Object.shape then
		return
	end

	local Points = { Object.body:getWorldPoints(Object.shape:getPoints()) }
	love.graphics.setColor(0.72, 0.47, 0.25, 1)
	love.graphics.polygon("fill", Points)
	love.graphics.setColor(0.22, 0.15, 0.10, 1)
	love.graphics.setLineWidth(2)
	love.graphics.polygon("line", Points)
	love.graphics.setLineWidth(1)
end

local function DrawCharacter(Sprite)
	local CharacterData = Sprite.CharacterData
	local Position = Sprite.renderPosition or CharacterData.position
	local Animator = Sprite.animator
	if not Position or not Animator then
		return
	end

	local SpriteWidth, SpriteHeight = Animator:GetDimensions()
	local X = math.floor(Position.x - SpriteWidth / 2)
	local Y = math.floor(Position.y - SpriteHeight / 2)

	if CharacterData.isShaman then
		love.graphics.setColor(1, 0.82, 0.34, 0.75)
		love.graphics.setLineWidth(2)
		love.graphics.ellipse("line", Position.x, Position.y + 12, 25, 9)
		love.graphics.setLineWidth(1)
	end

	love.graphics.setColor(1, 1, 1, 1)
	Animator:Draw(X, Y, CharacterData.facing or 1)

	if CharacterData.hasFish then
		DrawFishIndicator(Position.x, Y - 16)
	end

	love.graphics.setColor(0, 0, 0, 0.75)
	love.graphics.print(CharacterData.name or "Player", X + 1, Y - 18 + 1)
	if CharacterData.isShaman then
		love.graphics.setColor(1, 0.86, 0.48, 1)
	else
		love.graphics.setColor(1, 1, 1, 1)
	end
	love.graphics.print(CharacterData.name or "Player", X, Y - 18)

	local Message = Sprite.messages and Sprite.messages[#Sprite.messages]
	if Message and Message.expires > love.timer.getTime() then
		local MessageContent = Message.content
		if #MessageContent > 48 then
			MessageContent = MessageContent:sub(1, 45) .. "..."
		end
		local Font = love.graphics.getFont()
		local TextWidth = Font:getWidth(MessageContent)
		local BoxWidth = math.min(260, TextWidth + 16)
		local BoxX = Position.x - BoxWidth / 2
		local BoxY = Y - 46
		love.graphics.setColor(0.08, 0.08, 0.10, 0.88)
		love.graphics.rectangle("fill", BoxX, BoxY, BoxWidth, 24, 5, 5)
		love.graphics.setColor(1, 1, 1, 1)
		love.graphics.printf(MessageContent, BoxX + 8, BoxY + 5, BoxWidth - 16, "center")
	end
end

local function DrawPlacementPreview()
	if not placementPreview then
		return
	end

	local Polygon = MapCollision.makeObjectPolygon(
		placementPreview.type,
		placementPreview.x,
		placementPreview.y,
		placementPreview.rotation
	)
	if not Polygon then
		return
	end

	local Points = {}
	for _, Point in ipairs(Polygon) do
		table.insert(Points, Point.x)
		table.insert(Points, Point.y)
	end

	if placementPreview.valid then
		love.graphics.setColor(0.32, 0.92, 0.48, 0.34)
	else
		love.graphics.setColor(1, 0.28, 0.24, 0.34)
	end
	love.graphics.polygon("fill", Points)

	if placementPreview.valid then
		love.graphics.setColor(0.40, 1, 0.55, 0.95)
	else
		love.graphics.setColor(1, 0.35, 0.30, 0.95)
	end
	love.graphics.setLineWidth(2)
	love.graphics.polygon("line", Points)
	love.graphics.setLineWidth(1)
end

local function CreateSpriteLayer()
	currentMap:addCustomLayer("Sprite Layer", 4)
	local SpriteLayer = currentMap.layers["Sprite Layer"]
	SpriteLayer.sprites = {}

	function SpriteLayer:draw()
		for _, Object in pairs(shamanObjects) do
			DrawShamanObject(Object)
		end

		DrawPlacementPreview()

		for _, Sprite in pairs(self.sprites) do
			DrawCharacter(Sprite)
		end
	end
end

local function DestroyShamanObjects()
	for Id, Object in pairs(shamanObjects) do
		if Object.body then
			Object.body:destroy()
		end
		shamanObjects[Id] = nil
	end
end

function WorldController.setInputBlockedCallback(Callback)
	WorldController.inputBlockedCallback = Callback
end

function WorldController.destroySelfCharacter()
	if WorldController.currentCharacterController then
		WorldController.currentCharacterController:Destroy()
		WorldController.currentCharacterController = nil
	end
end

function WorldController.destroyMap()
	WorldController.destroySelfCharacter()
	DestroyShamanObjects()

	characterSprites = {}
	if currentMap and currentMap.layers["Sprite Layer"] then
		currentMap.layers["Sprite Layer"].sprites = {}
	end

	if currentWorld then
		currentWorld:destroy()
		currentWorld = nil
	end

	currentMap = nil
	currentMapData = nil
	terrainPolygons = {}
	placementPreview = nil
	physicsAccumulator = 0
end

function WorldController.addCharacter(CharacterData, IsSelf)
	if not currentMap or type(CharacterData) ~= "table" or CharacterData.id == nil then
		return false
	end

	if characterSprites[CharacterData.id] then
		WorldController.destroyCharacter(CharacterData.id)
	end

	if not catImage then
		catImage = love.graphics.newImage("assets/sprites/cat.png")
		catImage:setFilter("nearest", "nearest")
	end

	CharacterData.position = CharacterData.position or { x = 0, y = 0 }
	CharacterData.image = catImage

	local Sprite = {
		CharacterData = CharacterData,
		animator = SpriteAnimator.new(catImage),
		renderPosition = CopyPosition(CharacterData.position),
		targetPosition = CopyPosition(CharacterData.position),
		messages = {},
		r = 0,
		isLocal = IsSelf == true,
	}

	characterSprites[CharacterData.id] = Sprite
	currentMap.layers["Sprite Layer"].sprites[CharacterData.id] = Sprite

	if IsSelf then
		WorldController.currentCharacterController =
			CharacterController.new(CharacterData, currentWorld, WorldController.inputBlockedCallback)
	end

	return true
end

function WorldController.destroyCharacter(CharacterId)
	local Sprite = characterSprites[CharacterId]
	if not Sprite then
		return
	end

	if
		WorldController.currentCharacterController
		and WorldController.currentCharacterController.CharacterData
		and WorldController.currentCharacterController.CharacterData.id == CharacterId
	then
		WorldController.destroySelfCharacter()
	end

	if currentMap and currentMap.layers["Sprite Layer"] then
		currentMap.layers["Sprite Layer"].sprites[CharacterId] = nil
	end
	characterSprites[CharacterId] = nil
end

function WorldController.setHasFish(CharacterId)
	local Sprite = characterSprites[CharacterId]
	if not Sprite then
		return
	end

	Sprite.CharacterData.hasFish = true
end

function WorldController.updateCharacterPosition(CharacterId, NewPosition)
	local Sprite = characterSprites[CharacterId]
	if not Sprite or Sprite.isLocal or type(NewPosition) ~= "table" then
		return
	end
	if type(NewPosition.x) ~= "number" or type(NewPosition.y) ~= "number" then
		return
	end

	Sprite.CharacterData.position = CopyPosition(NewPosition)
	Sprite.targetPosition = CopyPosition(NewPosition)
end

function WorldController.addMessage(Data)
	if type(Data) ~= "table" or type(Data.content) ~= "string" then
		return
	end

	local Sprite = characterSprites[Data.id]
	if not Sprite then
		return
	end

	Sprite.messages = Sprite.messages or {}
	table.insert(Sprite.messages, {
		content = Data.content,
		expires = love.timer.getTime() + 4,
	})
	while #Sprite.messages > 2 do
		table.remove(Sprite.messages, 1)
	end
end

function WorldController.createShamanObject(Data)
	if not currentWorld or type(Data) ~= "table" or Data.id == nil then
		return false
	end
	if shamanObjects[Data.id] then
		return true
	end

	local Definition = SHAMAN_OBJECT_DEFINITIONS[Data.type]
	if not Definition then
		return false
	end

	local Body = love.physics.newBody(currentWorld, Data.x, Data.y, "static")
	Body:setAngle(math.rad(Data.rotation or 0))

	local Shape
	if Definition.shape == "wedge" then
		local HalfWidth = Definition.width / 2
		local HalfHeight = Definition.height / 2
		Shape = love.physics.newPolygonShape(-HalfWidth, HalfHeight, HalfWidth, HalfHeight, HalfWidth, -HalfHeight)
	else
		Shape = love.physics.newRectangleShape(Definition.width, Definition.height)
	end

	local Fixture = love.physics.newFixture(Body, Shape, 1)
	Fixture:setFriction(0.8)
	Fixture:setRestitution(0)

	shamanObjects[Data.id] = {
		data = Data,
		body = Body,
		shape = Shape,
		fixture = Fixture,
	}
	return true
end

function WorldController.isShaman()
	local Controller = WorldController.currentCharacterController
	return Controller ~= nil and Controller.CharacterData ~= nil and Controller.CharacterData.isShaman == true
end

function WorldController.screenToWorld(X, Y)
	if not currentMap then
		return nil
	end

	return {
		x = X,
		y = Y,
	}
end

function WorldController.canPlaceShamanObject(X, Y, ObjectType, Rotation)
	return MapCollision.canPlace(currentMapData, terrainPolygons, ObjectType, X, Y, Rotation)
end

function WorldController.setPlacementPreview(X, Y, ObjectType, Rotation)
	if not currentMapData or not WorldController.isShaman() then
		placementPreview = nil
		return false
	end

	local IsValid, Message = WorldController.canPlaceShamanObject(X, Y, ObjectType, Rotation)
	placementPreview = {
		x = X,
		y = Y,
		type = ObjectType,
		rotation = Rotation or 0,
		valid = IsValid,
		message = Message,
	}
	return IsValid, Message
end

function WorldController.clearPlacementPreview()
	placementPreview = nil
end

function WorldController.roundEnded()
	WorldController.destroyMap()
end

function WorldController.update(dt)
	if currentMap then
		currentMap:update(dt)
	end

	if currentWorld then
		if WorldController.currentCharacterController then
			WorldController.currentCharacterController:Update(dt)
		end

		physicsAccumulator = physicsAccumulator + math.min(dt, 0.1)
		while physicsAccumulator >= PHYSICS_STEP do
			currentWorld:update(PHYSICS_STEP)
			physicsAccumulator = physicsAccumulator - PHYSICS_STEP
		end

		if WorldController.currentCharacterController then
			WorldController.currentCharacterController:SyncPosition()
		end
	end

	for Id, Sprite in pairs(characterSprites) do
		if Sprite.isLocal then
			Sprite.renderPosition = CopyPosition(Sprite.CharacterData.position)
		else
			local Target = Sprite.targetPosition or Sprite.CharacterData.position
			local Render = Sprite.renderPosition or CopyPosition(Target)
			local DeltaX = Target.x - Render.x
			local DeltaY = Target.y - Render.y

			if DeltaX * DeltaX + DeltaY * DeltaY > 250 * 250 then
				Render.x = Target.x
				Render.y = Target.y
			else
				local Blend = 1 - math.exp(-12 * dt)
				Render.x = Render.x + DeltaX * Blend
				Render.y = Render.y + DeltaY * Blend
			end

			Sprite.renderPosition = Render
			Sprite.CharacterData.isMoving = math.abs(DeltaX) > 1
			Sprite.CharacterData.isJumping = DeltaY < -2
			if math.abs(DeltaX) > 1 then
				Sprite.CharacterData.facing = DeltaX > 0 and 1 or -1
			end
		end

		Sprite.animator:SetState(
			Sprite.CharacterData.isMoving == true,
			Sprite.CharacterData.isJumping == true,
			Sprite.CharacterData.hasFish == true
		)
		Sprite.animator:Update(dt)

		if Sprite.messages then
			local Now = love.timer.getTime()
			for Index = #Sprite.messages, 1, -1 do
				if Sprite.messages[Index].expires <= Now then
					table.remove(Sprite.messages, Index)
				end
			end
		end
	end
end

function WorldController.draw()
	if currentMap then
		love.graphics.setColor(1, 1, 1, 1)
		currentMap:draw()
	end
end

function WorldController.loadMap(MapData)
	WorldController.destroyMap()

	currentMapData = MapData
	terrainPolygons = MapCollision.buildTerrain(MapData)
	currentMap = sti(MapData, { "box2d" })

	local WindowWidth = love.graphics.getWidth()
	local WindowHeight = love.graphics.getHeight()
	currentMap:resize(WindowWidth, WindowHeight)

	currentWorld = love.physics.newWorld(0, 900)
	currentWorld:setCallbacks(BeginContact, EndContact, nil, nil)
	currentMap:box2d_init(currentWorld)

	CreateSpriteLayer()
	physicsAccumulator = 0
end

return WorldController
