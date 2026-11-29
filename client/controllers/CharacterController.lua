local CharacterController = {}
CharacterController.__index = CharacterController

local MOVE_SPEED = 180
local JUMP_SPEED = 380
local JUMP_BUFFER_TIME = 0.12
local COYOTE_TIME = 0.10
local SPRITE_SCALE = 3
local FIXED_CHARACTER_WIDTH = 28
local FIXED_CHARACTER_HEIGHT = 30

function CharacterController.new(CharacterData, CurrentWorld, InputBlockedCallback)
	local self = setmetatable({}, CharacterController)

	self.CharacterData = CharacterData
	self.CurrentWorld = CurrentWorld
	self.InputBlockedCallback = InputBlockedCallback
	self.groundContacts = {}
	self.groundContactCount = 0
	self.jumpBuffer = 0
	self.coyoteTimer = 0
	self.jumpWasDown = false
	self.facing = 1
	self.destroyed = false

	local image = CharacterData.image
	local imageWidth = image and image:getWidth() or 13
	local imageHeight = image and image:getHeight() or 11

	self.spriteWidth = imageWidth * SPRITE_SCALE
	self.spriteHeight = imageHeight * SPRITE_SCALE

	self.body = love.physics.newBody(CurrentWorld, CharacterData.position.x, CharacterData.position.y, "dynamic")
	self.body:setFixedRotation(true)
	self.body:setSleepingAllowed(false)
	self.body:setBullet(true)

	self.shape = love.physics.newRectangleShape(FIXED_CHARACTER_WIDTH, FIXED_CHARACTER_HEIGHT)
	self.fixture = love.physics.newFixture(self.body, self.shape, 1)
	self.fixture:setRestitution(0)
	self.fixture:setFriction(0)
	self.fixture:setUserData({
		type = "playerBody",
		controller = self,
	})

	self.footShape = love.physics.newRectangleShape(0, FIXED_CHARACTER_HEIGHT / 2 + 2, FIXED_CHARACTER_WIDTH * 0.65, 4)
	self.footFixture = love.physics.newFixture(self.body, self.footShape, 0)
	self.footFixture:setSensor(true)
	self.footFixture:setFriction(0)
	self.footFixture:setUserData({
		type = "playerFoot",
		controller = self,
	})

	self.lastVelocityX = 0
	self.lastVelocityY = 0
	self.isGrounded = false
	self.isMoving = false
	self.isJumping = false

	return self
end

function CharacterController:SetGroundContact(Contact, IsTouching)
	if self.destroyed then
		return
	end

	if IsTouching then
		self.groundContacts[Contact] = true
	else
		self.groundContacts[Contact] = nil
	end

	local Count = 0
	for _ in pairs(self.groundContacts) do
		Count = Count + 1
	end
	self.groundContactCount = Count
end

function CharacterController:Update(dt)
	if self.destroyed or not self.body then
		return
	end

	local inputBlocked = self.InputBlockedCallback and self.InputBlockedCallback() or false
	local moveDirection = 0
	local jumpDown = false

	if not inputBlocked then
		if love.keyboard.isDown("right", "d") then
			moveDirection = moveDirection + 1
		end
		if love.keyboard.isDown("left", "a") then
			moveDirection = moveDirection - 1
		end
		jumpDown = love.keyboard.isDown("up", "w", "space")
	end

	if moveDirection ~= 0 then
		self.facing = moveDirection > 0 and 1 or -1
	end

	if jumpDown and not self.jumpWasDown then
		self.jumpBuffer = JUMP_BUFFER_TIME
	end
	self.jumpWasDown = jumpDown

	local vx, vy = self.body:getLinearVelocity()
	local targetVelocityX = moveDirection * MOVE_SPEED

	self.body:setLinearVelocity(targetVelocityX, vy)
	if self.groundContactCount > 0 and vy >= -20 then
		self.isGrounded = true
		self.coyoteTimer = COYOTE_TIME
	else
		self.isGrounded = false
		self.coyoteTimer = math.max(0, self.coyoteTimer - dt)
	end

	self.jumpBuffer = math.max(0, self.jumpBuffer - dt)
	if self.jumpBuffer > 0 and (self.isGrounded or self.coyoteTimer > 0) then
		self.body:setLinearVelocity(targetVelocityX, -JUMP_SPEED)
		self.jumpBuffer = 0
		self.coyoteTimer = 0
		self.isGrounded = false
	end

	local currentVx, currentVy = self.body:getLinearVelocity()
	self.isMoving = math.abs(currentVx) > 8
	self.isJumping = not self.isGrounded and currentVy < -20
	self.lastVelocityX = currentVx
	self.lastVelocityY = currentVy
end

function CharacterController:SyncPosition()
	if self.destroyed or not self.body then
		return
	end

	self.CharacterData.position.x, self.CharacterData.position.y = self.body:getPosition()
	self.CharacterData.velocity = {
		x = self.lastVelocityX,
		y = self.lastVelocityY,
	}
	self.CharacterData.isMoving = self.isMoving
	self.CharacterData.isJumping = self.isJumping
	self.CharacterData.facing = self.facing
	self.CharacterData.isGrounded = self.isGrounded
end

function CharacterController:Destroy()
	if self.destroyed then
		return
	end
	self.destroyed = true

	if self.body then
		self.body:destroy()
		self.body = nil
	end

	self.CurrentWorld = nil
	self.CharacterData = nil
	self.InputBlockedCallback = nil
	self.groundContacts = {}
	self.shape = nil
	self.fixture = nil
	self.footShape = nil
	self.footFixture = nil
end

return CharacterController
