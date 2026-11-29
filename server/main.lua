--[[
-- Server design --

Need to store:
RoundTime = How much round time is left
CurrentMapData = Data for the current map of the round
- StartLocation = The current map's start location (x,y)
- FishLocation = The current map's fish location (x,y)
ShamanObjects = The current round's shaman objects
ClientCharacterNames = Client -> string dict
  - Saves the selected name of a client
ClientCharacterData = Client -> CharacterData dict
  - CharacterData includes: name, isShaman, hasFish, position (x,y)

Game loop:
While there are no players, wait
Select a map at random
Find the location of the starting point and the fish from map data
Instruct clients to create the map
For each currently playing player (players that selected their name), create a server character for them
- Of all the players, randomly select 1 to be the shaman, this reflects in their data
- Inform that player of their character so that they can create the client version
- Inform all players of the other players so that they can create visuals for them as well
  - When informing a client of a character thats not theirs, the name must be sent as well
Start round timer countdown
Every time round timer decrements by 1, update clients with new round timer information to visually display
When roud timer reaches 0, roud ends (go to round end proceedure)

When receiving a packet requesting a movement, update the position of that player's character and replicate it to other clients
When a new player connects
- Send them the current map to load it
- Send them all the players and begin replicating to them as well
- Do not give them their own character yet
When a player selects their name
- Save their name in a map client -> name on the server
When a player disconnects or dies
- Send to all players to destroy that player's character
- Remove them from the characters
- If the current characters (alive) are 0, end the round (go to round end proceedure)

-- TODO:

When receiving a shaman command to place an object
- Check that the client actually owns the shaman
- register the placed object in a list on the server
- Inform all clients of the placed object for them to create
When a player reports having touched the fish
- Check their distance to the fish, if its less than a reasonable threshold, give them the fish
- toggle the 'hasFish' property in their CharacterData
- replicate this change to all clients (including this player) to visually add a fish to their back
When a player reports having touched the home
- Check their distance to home, if it is not within a reasonable threshold, return
- Check if they have fish, if they dont, return
- Destroy their character
- Send a chat message announcing that '[their-selected-username] just collected the fish!' with a special server color

Types of Shaman objects:
Plank
Box
Wedge

---

When receiving a packet to send a chat message
- Perform filtering on the message content
- Forward the name of the client and the message content to the other players to be visually displayed

When the round ends:
Inform clients of "round end" (this will cause them to delete all characters, objects, and map)
Clear the current server shaman objects and character list
Begin the gameloop cycle again

]]

local sock = require("shared.libs.sock")
local tableutil = require("shared.libs.tableutil")
local MapCollision = require("shared.libs.MapCollision")

local MAPS_DIRECTORY = "maps"
local ROUND_LENGTH = 120 -- 2 minutes
local INTERACT_DISTANCE = 48 -- Minimum distance to be considered "touching" (mainly for goal and spawn)
local MAX_CHAT_LENGTH = 180 -- Maximum chat message length
local MAX_USERNAME_LENGTH = 16 -- Max username length
local MIN_USERNAME_LENGTH = 2 -- Min username length
local MAX_SHAMAN_OBJECTS = 30 -- Max placed shaman objects per round
local SHAMAN_OBJECT_COOLDOWN = 2.5 -- Shaman object place cooldown

-- Position validation parameters
local MAX_POSITION_SPEED = 500
local POSITION_ALLOWANCE = 80

local Server = nil

local RoundTime = 0
local LastReplicatedRoundTime = nil
local RoundIsOngoing = false
local CurrentMapData = nil
local CurrentSpawnLocation = nil
local CurrentGoalLocation = nil
local ShamanObjects = {}
local ClientCharacterNames = {}
local ClientCharacterData = {}

local CurrentTerrainPolygons = {}
local LastPositionUpdate = {}
local LastObjectPlacement = {}
local NextCharacterId = 0
local NextShamanObjectId = 0
local NextRoundAttemptAt = 0

local function GetTime()
	if love.timer and love.timer.getTime then
		return love.timer.getTime()
	end
	return os.clock()
end

local function IsFiniteNumber(Value)
	return type(Value) == "number" and Value == Value and Value ~= math.huge and Value ~= -math.huge
end

local function CalculateDistanceSquared(Position1, Position2)
	local DeltaX = Position2.x - Position1.x
	local DeltaY = Position2.y - Position1.y
	return DeltaX * DeltaX + DeltaY * DeltaY
end

-- Informs Client to create CurrentMapData locally
local function SendMaptoClient(Client)
	if CurrentMapData then
		Client:send("loadMap", CurrentMapData)
	end
end

local function SendSystemMessage(Message)
	Server:sendToAll("createMessage", {
		id = 0,
		name = "Server",
		content = Message,
		isSystem = true,
	})
end

local function DestroyCharacter(Client, SkipSendToTarget)
	local CharacterData = ClientCharacterData[Client]
	if not CharacterData then
		return
	end

	if SkipSendToTarget then
		Server:sendToAllBut(Client, "destroyCharacter", CharacterData.id)
	else
		Server:sendToAll("destroyCharacter", CharacterData.id)
	end

	ClientCharacterData[Client] = nil
	LastPositionUpdate[Client] = nil
end

local function EndRound()
	if not RoundIsOngoing then
		return
	end

	Server:sendToAll("roundEnded")

	RoundIsOngoing = false
	RoundTime = 0
	LastReplicatedRoundTime = nil

	CurrentMapData = nil
	CurrentTerrainPolygons = {}
	CurrentSpawnLocation = nil
	CurrentGoalLocation = nil
	ClientCharacterData = {}
	LastPositionUpdate = {}
	LastObjectPlacement = {}
	ShamanObjects = {}

	NextRoundAttemptAt = GetTime() + 3
end

local function GrantFish(Client)
	local CharacterData = ClientCharacterData[Client]
	if not CharacterData or CharacterData.hasFish then
		return
	end

	CharacterData.hasFish = true
	Server:sendToAll("setHasFish", CharacterData.id)
end

local function CompleteLevel(Client)
	local CharacterData = ClientCharacterData[Client]
	if not CharacterData or not CharacterData.hasFish then
		return
	end

	SendSystemMessage(CharacterData.name .. " brought the fish home!")
	DestroyCharacter(Client)
end

local function CanCompleteLevel(Client)
	local CharacterData = ClientCharacterData[Client]
	return CharacterData ~= nil and CharacterData.hasFish == true
end

local function UpdatePosition(Client, Position)
	local CharacterData = ClientCharacterData[Client]
	if
		not CharacterData
		or type(Position) ~= "table"
		or not IsFiniteNumber(Position.x)
		or not IsFiniteNumber(Position.y)
		or not CurrentMapData
	then
		return
	end

	local MapWidth = CurrentMapData.width * CurrentMapData.tilewidth
	local MapHeight = CurrentMapData.height * CurrentMapData.tileheight

	if Position.x < -100 or Position.x > MapWidth + 100 or Position.y < -200 then
		return
	end

	local Now = GetTime()
	local PreviousPosition = CharacterData.position
	local PreviousUpdate = LastPositionUpdate[Client] or Now
	local Elapsed = math.max(Now - PreviousUpdate, 0.01)
	local MaximumDistance = MAX_POSITION_SPEED * Elapsed + POSITION_ALLOWANCE

	if CalculateDistanceSquared(PreviousPosition, Position) > MaximumDistance * MaximumDistance then
		return
	end

	local NewPosition = { x = Position.x, y = Position.y }
	CharacterData.position = NewPosition
	LastPositionUpdate[Client] = Now

	if NewPosition.y >= MapHeight + 160 then
		Client:send("playerDied")
		DestroyCharacter(Client)
		return
	end

	if
		CurrentGoalLocation
		and not CharacterData.hasFish
		and CalculateDistanceSquared(NewPosition, CurrentGoalLocation) <= INTERACT_DISTANCE * INTERACT_DISTANCE
	then
		GrantFish(Client)
	end

	if
		CurrentSpawnLocation
		and CanCompleteLevel(Client)
		and CalculateDistanceSquared(NewPosition, CurrentSpawnLocation) <= INTERACT_DISTANCE * INTERACT_DISTANCE
	then
		CompleteLevel(Client)
		return
	end

	Server:sendToAllBut(Client, "updatePosition", {
		id = CharacterData.id,
		position = NewPosition,
	})
end

local function ValidateUsername(Username)
	if type(Username) ~= "string" then
		return nil, "Enter a username."
	end

	Username = Username:gsub("^%s+", ""):gsub("%s+$", "")
	if #Username < MIN_USERNAME_LENGTH then
		return nil, "Username must be at least " .. MIN_USERNAME_LENGTH .. " characters."
	end
	if #Username > MAX_USERNAME_LENGTH then
		return nil, "Username must be " .. MAX_USERNAME_LENGTH .. " characters or fewer."
	end
	if not Username:match("^[%w_%- ]+$") then
		return nil, "Use only letters, numbers, spaces, _ or -."
	end
	if not Username:match("%w") then
		return nil, "Username must contain a letter or number."
	end

	return Username
end

local function SelectUsername(Client, Username)
	if ClientCharacterNames[Client] ~= nil then
		Client:send("usernameResult", {
			ok = false,
			message = "You have already selected a username.",
		})
		return
	end

	local ValidUsername, ErrorMessage = ValidateUsername(Username)
	if not ValidUsername then
		Client:send("usernameResult", {
			ok = false,
			message = ErrorMessage,
		})
		return
	end

	local LowercaseUsername = ValidUsername:lower()
	for _, ExistingUsername in pairs(ClientCharacterNames) do
		if ExistingUsername:lower() == LowercaseUsername then
			Client:send("usernameResult", {
				ok = false,
				message = "That username is already taken.",
			})
			return
		end
	end

	ClientCharacterNames[Client] = ValidUsername
	Client:send("usernameResult", {
		ok = true,
		name = ValidUsername,
		message = RoundIsOngoing and "Username accepted. You'll join when the next round begins."
			or "Username accepted. Waiting for the next round...",
	})
end

local function FilterMessage(Message)
	if type(Message) ~= "string" then
		return nil
	end

	-- TODO: Add text filter
	Message = Message:sub(1, MAX_CHAT_LENGTH)

	if Message == "" then
		return nil
	end

	return Message
end

local function SendMessage(Client, Message)
	local CharacterData = ClientCharacterData[Client]
	local FilteredMessage = FilterMessage(Message)
	if not CharacterData or not FilteredMessage then
		return
	end

	Server:sendToAll("createMessage", {
		id = CharacterData.id,
		name = CharacterData.name,
		content = FilteredMessage,
		isSystem = false,
	})
end

local function PlaceShamanObject(Client, Data)
	local CharacterData = ClientCharacterData[Client]
	if not CharacterData or not CharacterData.isShaman then
		Client:send("shamanObjectResult", {
			ok = false,
			message = "Only the shaman can place objects.",
		})
		return
	end

	if type(Data) ~= "table" then
		return
	end

	local ObjectType = Data.type
	local X = Data.x
	local Y = Data.y
	local Rotation = Data.rotation or 0

	if
		(ObjectType ~= "plank" and ObjectType ~= "box" and ObjectType ~= "wedge")
		or not IsFiniteNumber(X)
		or not IsFiniteNumber(Y)
		or not IsFiniteNumber(Rotation)
		or not CurrentMapData
	then
		return
	end

	Rotation = (math.floor((Rotation % 360) / 90 + 0.5) * 90) % 360

	local IsValidPlacement, PlacementError =
		MapCollision.canPlace(CurrentMapData, CurrentTerrainPolygons, ObjectType, X, Y, Rotation)
	if not IsValidPlacement then
		Client:send("shamanObjectResult", {
			ok = false,
			message = PlacementError or "That placement is not valid.",
		})
		return
	end

	local Now = GetTime()
	local LastPlacement = LastObjectPlacement[Client]
	if LastPlacement and Now - LastPlacement < SHAMAN_OBJECT_COOLDOWN then
		local Remaining = SHAMAN_OBJECT_COOLDOWN - (Now - LastPlacement)
		Client:send("shamanObjectResult", {
			ok = false,
			cooldownRemaining = Remaining,
			message = ("Cooldown: %.2fs"):format(Remaining),
		})
		return
	end

	local ObjectCount = 0
	for _ in pairs(ShamanObjects) do
		ObjectCount = ObjectCount + 1
	end
	if ObjectCount >= MAX_SHAMAN_OBJECTS then
		Client:send("shamanObjectResult", {
			ok = false,
			message = "The shaman object limit has been reached.",
		})
		return
	end

	LastObjectPlacement[Client] = Now

	local NewObject = {
		id = NextShamanObjectId,
		type = ObjectType,
		x = X,
		y = Y,
		rotation = Rotation,
	}
	NextShamanObjectId = NextShamanObjectId + 1

	ShamanObjects[NewObject.id] = NewObject
	Server:sendToAll("createShamanObject", NewObject)
	Client:send("shamanObjectResult", {
		ok = true,
		cooldown = SHAMAN_OBJECT_COOLDOWN,
		message = "Object placed.",
	})
end

local function FindMapLocations(MapData)
	local SpawnLocation = nil
	local GoalLocation = nil

	for _, Layer in ipairs(MapData.layers or {}) do
		if Layer.type == "objectgroup" and Layer.name == "items" then
			for _, Object in ipairs(Layer.objects or {}) do
				local Properties = Object.properties or {}
				if Properties.spawn or Properties.goal then
					local ObjectWidth = Object.width or 0
					local ObjectHeight = Object.height or 0
					local CenterY = Object.y + ObjectHeight / 2

					-- Tiled tile-objects (gid) are anchored at their bottom-left;
					-- rectangle/ellipse objects are anchored at their top-left.
					if Object.gid then
						CenterY = Object.y - ObjectHeight / 2
					end

					local Position = {
						x = Object.x + ObjectWidth / 2,
						y = CenterY,
					}
					if Properties.spawn then
						SpawnLocation = Position
					elseif Properties.goal then
						GoalLocation = Position
					end
				end
			end
		end
	end

	return SpawnLocation, GoalLocation
end

local function StartRound()
	local AvailableMaps = {}
	for _, FileName in ipairs(love.filesystem.getDirectoryItems(MAPS_DIRECTORY)) do
		if FileName:match("%.lua$") then
			table.insert(AvailableMaps, (FileName:gsub("%.lua$", "")))
		end
	end

	if #AvailableMaps == 0 then
		print("No maps were found in " .. MAPS_DIRECTORY .. ".")
		NextRoundAttemptAt = GetTime() + 3
		return false
	end

	local SelectedMap = AvailableMaps[math.random(1, #AvailableMaps)]
	local Success, MapData = pcall(require, MAPS_DIRECTORY .. "." .. SelectedMap)
	if not Success or type(MapData) ~= "table" then
		print(("Unable to load map %s: %s"):format(SelectedMap, tostring(MapData)))
		NextRoundAttemptAt = GetTime() + 3
		return false
	end

	local SpawnLocation, GoalLocation = FindMapLocations(MapData)
	if not SpawnLocation or not GoalLocation then
		print(("Map %s must contain spawn and goal objects in its 'items' layer."):format(SelectedMap))
		NextRoundAttemptAt = GetTime() + 3
		return false
	end

	CurrentMapData = MapData
	CurrentTerrainPolygons = MapCollision.buildTerrain(MapData)
	CurrentSpawnLocation = SpawnLocation
	CurrentGoalLocation = GoalLocation
	ShamanObjects = {}
	LastPositionUpdate = {}
	LastObjectPlacement = {}

	Server:sendToAll("loadMap", CurrentMapData)

	local SelectedShaman = tableutil.RandomKey(ClientCharacterNames)
	if not SelectedShaman then
		CurrentMapData = nil
		CurrentTerrainPolygons = {}
		CurrentSpawnLocation = nil
		CurrentGoalLocation = nil
		return false
	end

	for Client, Username in pairs(ClientCharacterNames) do
		local NewCharacterData = {
			id = NextCharacterId,
			name = Username,
			isShaman = Client == SelectedShaman,
			hasFish = false,
			position = { x = SpawnLocation.x, y = SpawnLocation.y },
		}
		NextCharacterId = NextCharacterId + 1

		ClientCharacterData[Client] = NewCharacterData
		LastPositionUpdate[Client] = GetTime()

		Client:send("createSelf", NewCharacterData)
		Server:sendToAllBut(Client, "createCharacter", NewCharacterData)
	end

	RoundIsOngoing = true
	RoundTime = ROUND_LENGTH
	LastReplicatedRoundTime = nil
	NextRoundAttemptAt = 0

	return true
end

function love.load()
	math.randomseed(os.time())

	Server = sock.newServer("*", 22122)

	Server:on("connect", function(data, Client)
		print(Client, "connected")

		if CurrentMapData then
			SendMaptoClient(Client)
			Client:send("roundTimer", math.ceil(RoundTime))

			for _, CharacterData in pairs(ClientCharacterData) do
				Client:send("createCharacter", CharacterData)
			end

			for _, ObjectData in pairs(ShamanObjects) do
				Client:send("createShamanObject", ObjectData)
			end
		end
	end)

	Server:on("disconnect", function(data, Client)
		print(Client, "disconnected")
		DestroyCharacter(Client, true)
		ClientCharacterNames[Client] = nil
		LastObjectPlacement[Client] = nil
	end)

	Server:on("updatePosition", function(data, Client)
		UpdatePosition(Client, data)
	end)

	Server:on("selectUsername", function(data, Client)
		SelectUsername(Client, data)
	end)

	Server:on("sendMessage", function(data, Client)
		SendMessage(Client, data)
	end)

	Server:on("placeShamanObject", function(data, Client)
		PlaceShamanObject(Client, data)
	end)
end

function love.update(deltaTime)
	Server:update()

	if RoundIsOngoing then
		RoundTime = math.max(0, RoundTime - deltaTime)
		local RoundTimeCeil = math.ceil(RoundTime)

		if RoundTimeCeil ~= LastReplicatedRoundTime then
			LastReplicatedRoundTime = RoundTimeCeil
			Server:sendToAll("roundTimer", LastReplicatedRoundTime)
		end

		if RoundTimeCeil <= 0 or next(ClientCharacterData) == nil then
			EndRound()
		end
	elseif next(ClientCharacterNames) ~= nil and GetTime() >= NextRoundAttemptAt then
		StartRound()
	end
end

function love.quit()
	if Server then
		Server:destroy()
		Server = nil
	end
end
