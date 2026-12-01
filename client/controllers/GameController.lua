local sock = require("shared.libs.sock")
local ScreenController = require("controllers.ScreenController")
local WorldController = require("controllers.WorldController")
local ChatBoxModule = require("client.ui-components.ChatBox")
local ShamanPanelModule = require("client.ui-components.ShamanPanel")

local GameController = {}

local SERVER_HOST = "localhost"
local SERVER_PORT = 22122
local POSITION_SEND_INTERVAL = 1 / 20
local SHAMAN_OBJECT_COOLDOWN = 2.5

local Client = nil
local IsConnected = false
local ShouldDestroyClient = false
local UsernameAccepted = false
local UsernameRequestInFlight = false
local PendingUsername = nil
local RoundTimer = nil
local LatestRoundTime = nil
local ChatBox = nil
local ShamanPanel = nil
local RecentMessages = {}
local PositionSendAccumulator = 0
local SelectedShamanObject = "plank"
local IsShuttingDown = false
local ShamanObjectRotation = 0
local ShamanCooldownRemaining = 0

local function DestroyNetworkClient(DisconnectFirst)
	local ClientToDestroy = Client
	Client = nil
	ShouldDestroyClient = false
	IsConnected = false

	if not ClientToDestroy then
		return
	end

	if DisconnectFirst then
		pcall(function()
			ClientToDestroy:disconnectNow()
		end)
	end

	if ClientToDestroy.host then
		pcall(function()
			ClientToDestroy.host:destroy()
		end)
	end
end

local function SetNameStatus(Message)
	local CurrentScreen = ScreenController.getCurrentScreen()
	if CurrentScreen and CurrentScreen.SetStatus then
		CurrentScreen:SetStatus(Message)
	end
end

local function CreateChatBox()
	if ChatBox then
		return
	end

	ChatBox = ScreenController.createComponent("ChatBox", GameController.sendChat)
	for _, Message in ipairs(RecentMessages) do
		ChatBox:AddMessage(Message)
	end

	WorldController.setInputBlockedCallback(function()
		return ChatBox ~= nil and ChatBox:IsInputFocused()
	end)
end

local function DestroyChatBox()
	if ChatBox then
		ChatBox:Destroy()
		ChatBox = nil
	end
	WorldController.setInputBlockedCallback(nil)
end

local function DestroyRoundTimer()
	if RoundTimer then
		RoundTimer:Destroy()
		RoundTimer = nil
	end
end

local function UpdateRoundTimer(TimeLeft)
	if type(TimeLeft) ~= "number" then
		return
	end

	LatestRoundTime = TimeLeft
	if UsernameAccepted then
		if not RoundTimer then
			RoundTimer = ScreenController.createComponent("RoundTimer")
		end
		RoundTimer:SetTime(TimeLeft)
	end
end

local function DestroyShamanPanel()
	if ShamanPanel then
		ShamanPanel:Destroy()
		ShamanPanel = nil
	end
	ShamanCooldownRemaining = 0
	WorldController.clearPlacementPreview()
end

local function CreateShamanPanel()
	DestroyShamanPanel()
	SelectedShamanObject = "plank"
	ShamanObjectRotation = 0
	ShamanCooldownRemaining = 0

	ShamanPanel = ScreenController.createComponent("ShamanPanel", function(ObjectType)
		GameController.selectShamanObject(ObjectType)
	end)
	ShamanPanel:SetCooldown(0, SHAMAN_OBJECT_COOLDOWN)
end

local function SendUsername()
	if not Client or not IsConnected or not PendingUsername or UsernameRequestInFlight then
		return
	end

	UsernameRequestInFlight = true
	Client:send("selectUsername", PendingUsername)
end

local function HandleUsernameResult(Data)
	UsernameRequestInFlight = false
	if type(Data) ~= "table" then
		return
	end

	if Data.ok then
		UsernameAccepted = true
		PendingUsername = nil
		ScreenController.hideScreen()
		CreateChatBox()
		-- if ChatBox and Data.message then
		-- 	ChatBox:SetSystemNotice(Data.message)
		-- end
		if LatestRoundTime ~= nil then
			UpdateRoundTimer(LatestRoundTime)
		end
	else
		SetNameStatus(Data.message or "That username could not be used.")
	end
end

function GameController.selectName(Name)
	if type(Name) ~= "string" then
		SetNameStatus("Enter a username.")
		return
	end

	Name = Name:gsub("^%s+", ""):gsub("%s+$", "")
	if #Name < 2 then
		SetNameStatus("Username must be at least 2 characters.")
		return
	end
	if #Name > 16 then
		SetNameStatus("Username must be 16 characters or fewer.")
		return
	end
	if not Name:match("^[%w_%- ]+$") or not Name:match("%w") then
		SetNameStatus("Use letters, numbers, spaces, _ or -.")
		return
	end

	PendingUsername = Name
	UsernameRequestInFlight = false

	if IsConnected then
		SendUsername()
	else
		SetNameStatus("Connecting to the server...")
	end
end

function GameController.sendChat(Message)
	if not Client or not IsConnected or not UsernameAccepted then
		return false
	end
	if not WorldController.currentCharacterController then
		return false
	end

	Client:send("sendMessage", Message)
	return true
end

function GameController.selectShamanObject(ObjectType)
	if ObjectType == "plank" or ObjectType == "box" or ObjectType == "wedge" then
		SelectedShamanObject = ObjectType
	end
end

function GameController.rotateShamanObject()
	ShamanObjectRotation = (ShamanObjectRotation + 90) % 360
end

function GameController.tryPlaceShamanObject(ScreenX, ScreenY)
	if not Client or not IsConnected or not WorldController.isShaman() then
		return
	end

	local WindowWidth = love.graphics.getWidth()
	local WindowHeight = love.graphics.getHeight()

	if ScreenX >= WindowWidth * 0.70 and ScreenY <= WindowHeight * 0.29 then
		return
	end
	if ScreenX <= WindowWidth * 0.36 and ScreenY <= WindowHeight * 0.33 then
		return
	end

	if ShamanCooldownRemaining > 0 then
		return
	end

	local Position = WorldController.screenToWorld(ScreenX, ScreenY)
	if not Position then
		return
	end

	local IsValid, PlacementError =
		WorldController.canPlaceShamanObject(Position.x, Position.y, SelectedShamanObject, ShamanObjectRotation)
	if not IsValid then
		return
	end

	Client:send("placeShamanObject", {
		type = SelectedShamanObject,
		x = Position.x,
		y = Position.y,
		rotation = ShamanObjectRotation,
	})
end

function GameController.focusChatInputOnEnter(Key)
	if ChatBox and not ChatBox:IsInputFocused() then
		ChatBox:FocusInput()
	end
end

function GameController.start()
	if Client then
		return
	end

	UsernameAccepted = false
	UsernameRequestInFlight = false
	PendingUsername = nil
	RecentMessages = {}
	LatestRoundTime = nil
	PositionSendAccumulator = 0
	ShamanCooldownRemaining = 0

	Client = sock.newClient(SERVER_HOST, SERVER_PORT)

	Client:on("connect", function(data)
		print("Client connected to the server.")
		IsConnected = true
		SendUsername()
	end)

	Client:on("disconnect", function(data)
		IsConnected = false
		if IsShuttingDown then
			return
		end

		ShouldDestroyClient = true
		WorldController.roundEnded()
		DestroyShamanPanel()
		DestroyChatBox()
		DestroyRoundTimer()
		LatestRoundTime = nil
		UsernameAccepted = false
		UsernameRequestInFlight = false
		PendingUsername = nil

		ScreenController.setScreen("MainMenu")
		SetNameStatus("Disconnected from the server. Press Play to reconnect.")
	end)

	Client:on("loadMap", function(MapData)
		WorldController.loadMap(MapData)
	end)

	Client:on("createSelf", function(CharacterData)
		if not RoundTimer then
			RoundTimer = ScreenController.createComponent("RoundTimer")
		end
		if LatestRoundTime ~= nil then
			RoundTimer:SetTime(LatestRoundTime)
		end
		WorldController.addCharacter(CharacterData, true)
		if CharacterData.isShaman then
			CreateShamanPanel()
		else
			DestroyShamanPanel()
		end
	end)

	Client:on("createCharacter", function(CharacterData)
		WorldController.addCharacter(CharacterData, false)
	end)

	Client:on("roundTimer", function(TimeLeft)
		UpdateRoundTimer(TimeLeft)
	end)

	Client:on("updatePosition", function(Data)
		if type(Data) == "table" then
			WorldController.updateCharacterPosition(Data.id, Data.position)
		end
	end)

	Client:on("setHasFish", function(CharacterId)
		WorldController.setHasFish(CharacterId)
	end)

	Client:on("destroyCharacter", function(CharacterId)
		local CurrentCharacter = WorldController.currentCharacterController
		local IsLocalCharacter = CurrentCharacter
			and CurrentCharacter.CharacterData
			and CurrentCharacter.CharacterData.id == CharacterId
		WorldController.destroyCharacter(CharacterId)
		if IsLocalCharacter then
			DestroyShamanPanel()
		end
	end)

	Client:on("playerDied", function()
		if ChatBox then
			ChatBox:AddMessage({
				isSystem = true,
				content = "You died! No fish for you!",
			})
		end
	end)

	Client:on("createMessage", function(Data)
		if type(Data) == "table" then
			table.insert(RecentMessages, Data)
			while #RecentMessages > 8 do
				table.remove(RecentMessages, 1)
			end

			if ChatBox then
				ChatBox:AddMessage(Data)
			end
			WorldController.addMessage(Data)
		end
	end)

	Client:on("createShamanObject", function(Data)
		WorldController.createShamanObject(Data)
	end)

	Client:on("shamanObjectResult", function(Data)
		if ShamanPanel and type(Data) == "table" then
			if Data.ok then
				ShamanCooldownRemaining = tonumber(Data.cooldown) or SHAMAN_OBJECT_COOLDOWN
			elseif Data.cooldownRemaining then
				ShamanCooldownRemaining = math.max(ShamanCooldownRemaining, tonumber(Data.cooldownRemaining) or 0)
			end
			ShamanPanel:SetCooldown(ShamanCooldownRemaining, SHAMAN_OBJECT_COOLDOWN)
		end
	end)

	Client:on("usernameResult", HandleUsernameResult)

	Client:on("roundEnded", function()
		LatestRoundTime = 0
		WorldController.roundEnded()
		DestroyShamanPanel()
		if RoundTimer then
			RoundTimer:SetTime(0)
		end
	end)

	ShouldDestroyClient = false
	IsShuttingDown = false
	Client:connect()
	ScreenController.setScreen("SelectName")
end

function GameController.update(dt)
	if ChatBox then
		ChatBox:Update(dt)
	end

	if ShamanPanel then
		ShamanCooldownRemaining = math.max(0, ShamanCooldownRemaining - dt)
		ShamanPanel:SetCooldown(ShamanCooldownRemaining, SHAMAN_OBJECT_COOLDOWN)
	end

	if WorldController.isShaman() then
		local MouseX, MouseY = love.mouse.getPosition()
		local Position = WorldController.screenToWorld(MouseX, MouseY)
		if Position then
			WorldController.setPlacementPreview(Position.x, Position.y, SelectedShamanObject, ShamanObjectRotation)
		end
	else
		WorldController.clearPlacementPreview()
	end

	if Client then
		local CurrentClient = Client
		CurrentClient:update()

		if ShouldDestroyClient and Client == CurrentClient then
			DestroyNetworkClient(false)
			return
		end

		if IsConnected and WorldController.currentCharacterController then
			PositionSendAccumulator = PositionSendAccumulator + dt
			while PositionSendAccumulator >= POSITION_SEND_INTERVAL do
				local Position = WorldController.currentCharacterController.CharacterData.position
				Client:send("updatePosition", {
					x = Position.x,
					y = Position.y,
				})
				PositionSendAccumulator = PositionSendAccumulator - POSITION_SEND_INTERVAL
			end
		end
	end
end

function GameController.disconnect()
	IsShuttingDown = true
	DestroyNetworkClient(true)
	UsernameAccepted = false
	UsernameRequestInFlight = false
	PendingUsername = nil
	LatestRoundTime = nil
	WorldController.roundEnded()
	DestroyShamanPanel()
	DestroyChatBox()
	DestroyRoundTimer()
end

return GameController
