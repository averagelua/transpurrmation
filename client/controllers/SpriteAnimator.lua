-- Sprite animation support

local SpriteAnimator = {}
SpriteAnimator.__index = SpriteAnimator

local FRAME_SCALE = 3
local DEFAULT_FRAME_WIDTH = 13
local DEFAULT_FRAME_HEIGHT = 11

local ANIMATION_DEFINITIONS = {
	idle = {
		path = "assets/sprites/animations/cat-idle.png",
		frameWidth = DEFAULT_FRAME_WIDTH,
		frameHeight = DEFAULT_FRAME_HEIGHT,
		frameCount = 1,
		frameDuration = 0.20,
	},
	walk = {
		path = "assets/sprites/animations/cat-walk.png",
		frameWidth = DEFAULT_FRAME_WIDTH,
		frameHeight = DEFAULT_FRAME_HEIGHT,
		frameCount = 6,
		frameDuration = 0.10,
	},
	jump = {
		path = "assets/sprites/animations/cat-jump.png",
		frameWidth = DEFAULT_FRAME_WIDTH,
		frameHeight = DEFAULT_FRAME_HEIGHT,
		frameCount = 1,
		frameDuration = 0.15,
	},
	carryIdle = {
		path = "assets/sprites/animations/cat-carry-idle.png",
		frameWidth = DEFAULT_FRAME_WIDTH,
		frameHeight = DEFAULT_FRAME_HEIGHT,
		frameCount = 1,
		frameDuration = 0.20,
	},
	carryWalk = {
		path = "assets/sprites/animations/cat-carry-walk.png",
		frameWidth = DEFAULT_FRAME_WIDTH,
		frameHeight = DEFAULT_FRAME_HEIGHT,
		frameCount = 6,
		frameDuration = 0.10,
	},
}

local AssetCache = {}

local function LoadAnimation(Name, Definition, FallbackImage)
	if AssetCache[Name] then
		return AssetCache[Name]
	end

	local Image = FallbackImage
	local IsFallback = true
	if love.filesystem.getInfo(Definition.path) then
		local Success, LoadedImage = pcall(love.graphics.newImage, Definition.path)
		if Success and LoadedImage then
			Image = LoadedImage
			IsFallback = false
		end
	end

	Image:setFilter("nearest", "nearest")

	local FrameWidth = IsFallback and Image:getWidth() or math.min(Definition.frameWidth, Image:getWidth())
	local FrameHeight = IsFallback and Image:getHeight() or math.min(Definition.frameHeight, Image:getHeight())
	local FrameCount = IsFallback and 1
		or math.max(
			1,
			math.min(
				Definition.frameCount or math.floor(Image:getWidth() / FrameWidth),
				math.floor(Image:getWidth() / FrameWidth)
			)
		)

	local Animation = {
		image = Image,
		frameWidth = FrameWidth,
		frameHeight = FrameHeight,
		frameCount = FrameCount,
		frameDuration = Definition.frameDuration or 0.15,
		quads = {},
	}

	for Index = 0, FrameCount - 1 do
		Animation.quads[Index + 1] =
			love.graphics.newQuad(Index * FrameWidth, 0, FrameWidth, FrameHeight, Image:getDimensions())
	end

	AssetCache[Name] = Animation
	return Animation
end

function SpriteAnimator.new(FallbackImage)
	local self = setmetatable({}, SpriteAnimator)

	self.animations = {}
	for Name, Definition in pairs(ANIMATION_DEFINITIONS) do
		self.animations[Name] = LoadAnimation(Name, Definition, FallbackImage)
	end

	self.animations.fallback = {
		image = FallbackImage,
		frameWidth = FallbackImage:getWidth(),
		frameHeight = FallbackImage:getHeight(),
		frameCount = 1,
		frameDuration = 1,
		quads = {
			love.graphics.newQuad(
				0,
				0,
				FallbackImage:getWidth(),
				FallbackImage:getHeight(),
				FallbackImage:getDimensions()
			),
		},
	}

	self.state = "idle"
	self.elapsed = 0
	self.frameIndex = 1
	self.current = self.animations.idle
	self.scale = FRAME_SCALE

	return self
end

function SpriteAnimator:SetState(IsMoving, IsJumping, HasFish)
	local State
	if IsJumping then
		State = "jump"
	elseif IsMoving then
		State = HasFish and "carryWalk" or "walk"
	else
		State = HasFish and "carryIdle" or "idle"
	end

	if not self.animations[State] then
		State = "idle"
	end

	if State ~= self.state then
		self.state = State
		self.current = self.animations[State]
		self.elapsed = 0
		self.frameIndex = 1
	end
end

function SpriteAnimator:Update(dt)
	local Animation = self.current or self.animations.fallback
	if not Animation or Animation.frameCount <= 1 then
		self.frameIndex = 1
		return
	end

	self.elapsed = self.elapsed + dt
	while self.elapsed >= Animation.frameDuration do
		self.elapsed = self.elapsed - Animation.frameDuration
		self.frameIndex = self.frameIndex + 1
		if self.frameIndex > Animation.frameCount then
			self.frameIndex = 1
		end
	end
end

function SpriteAnimator:GetDimensions()
	local Animation = self.current or self.animations.fallback
	return Animation.frameWidth * self.scale, Animation.frameHeight * self.scale
end

function SpriteAnimator:Draw(X, Y, Facing)
	local Animation = self.current or self.animations.fallback
	local Quad = Animation.quads[self.frameIndex] or Animation.quads[1]
	if Facing and Facing < 0 then
		love.graphics.draw(Animation.image, Quad, X + Animation.frameWidth * self.scale, Y, 0, -self.scale, self.scale)
	else
		love.graphics.draw(Animation.image, Quad, X, Y, 0, self.scale, self.scale)
	end
end

return SpriteAnimator
