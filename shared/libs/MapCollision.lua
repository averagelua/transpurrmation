--- STI Map Collision Utils

local MapCollision = {}

local EPSILON = 0.001

-- Set object definitions
MapCollision.OBJECT_DEFINITIONS = {
	plank = { width = 88, height = 14, shape = "rectangle" },
	box = { width = 36, height = 36, shape = "rectangle" },
	wedge = { width = 48, height = 34, shape = "wedge" },
}

local function RotatePoint(X, Y, CenterX, CenterY, Rotation)
	local Angle = math.rad(Rotation or 0)
	local Cosine = math.cos(Angle)
	local Sine = math.sin(Angle)
	local DeltaX = X - CenterX
	local DeltaY = Y - CenterY

	return {
		x = CenterX + DeltaX * Cosine - DeltaY * Sine,
		y = CenterY + DeltaX * Sine + DeltaY * Cosine,
	}
end

local function AddBounds(Polygon)
	local MinX = math.huge
	local MinY = math.huge
	local MaxX = -math.huge
	local MaxY = -math.huge

	for _, Point in ipairs(Polygon) do
		MinX = math.min(MinX, Point.x)
		MinY = math.min(MinY, Point.y)
		MaxX = math.max(MaxX, Point.x)
		MaxY = math.max(MaxY, Point.y)
	end

	Polygon.bounds = {
		minX = MinX,
		minY = MinY,
		maxX = MaxX,
		maxY = MaxY,
	}
	return Polygon
end

local function RectanglePolygon(X, Y, Width, Height, Rotation, PivotX, PivotY)
	local Polygon = {
		{ x = X, y = Y },
		{ x = X + Width, y = Y },
		{ x = X + Width, y = Y + Height },
		{ x = X, y = Y + Height },
	}

	if Rotation and Rotation ~= 0 then
		for Index, Point in ipairs(Polygon) do
			Polygon[Index] =
				RotatePoint(Point.x, Point.y, PivotX or (X + Width / 2), PivotY or (Y + Height / 2), Rotation)
		end
	end

	return AddBounds(Polygon)
end

function MapCollision.makeObjectPolygon(ObjectType, X, Y, Rotation)
	local Definition = MapCollision.OBJECT_DEFINITIONS[ObjectType]
	if not Definition then
		return nil
	end

	local HalfWidth = Definition.width / 2
	local HalfHeight = Definition.height / 2
	local Polygon

	if Definition.shape == "wedge" then
		Polygon = {
			{ x = X - HalfWidth, y = Y + HalfHeight },
			{ x = X + HalfWidth, y = Y + HalfHeight },
			{ x = X + HalfWidth, y = Y - HalfHeight },
		}
	else
		Polygon = {
			{ x = X - HalfWidth, y = Y - HalfHeight },
			{ x = X + HalfWidth, y = Y - HalfHeight },
			{ x = X + HalfWidth, y = Y + HalfHeight },
			{ x = X - HalfWidth, y = Y + HalfHeight },
		}
	end

	Rotation = Rotation or 0
	if Rotation ~= 0 then
		for Index, Point in ipairs(Polygon) do
			Polygon[Index] = RotatePoint(Point.x, Point.y, X, Y, Rotation)
		end
	end

	return AddBounds(Polygon)
end

local function Cross(First, Second, Third)
	return (Second.x - First.x) * (Third.y - First.y) - (Second.y - First.y) * (Third.x - First.x)
end

local function SignedArea(Polygon)
	local Area = 0
	for Index = 1, #Polygon do
		local Current = Polygon[Index]
		local NextPoint = Polygon[Index % #Polygon + 1]
		Area = Area + Current.x * NextPoint.y - NextPoint.x * Current.y
	end
	return Area / 2
end

local function PointInTriangle(Point, First, Second, Third, Orientation)
	local CrossOne = Cross(First, Second, Point) * Orientation
	local CrossTwo = Cross(Second, Third, Point) * Orientation
	local CrossThree = Cross(Third, First, Point) * Orientation
	return CrossOne >= -EPSILON and CrossTwo >= -EPSILON and CrossThree >= -EPSILON
end

local function AddConvexHull(Terrain, Polygon)
	local Points = {}
	for _, Point in ipairs(Polygon) do
		table.insert(Points, { x = Point.x, y = Point.y })
	end
	table.sort(Points, function(First, Second)
		if First.x == Second.x then
			return First.y < Second.y
		end
		return First.x < Second.x
	end)

	local Lower = {}
	for _, Point in ipairs(Points) do
		while #Lower >= 2 and Cross(Lower[#Lower - 1], Lower[#Lower], Point) <= EPSILON do
			table.remove(Lower)
		end
		table.insert(Lower, Point)
	end

	local Upper = {}
	for Index = #Points, 1, -1 do
		local Point = Points[Index]
		while #Upper >= 2 and Cross(Upper[#Upper - 1], Upper[#Upper], Point) <= EPSILON do
			table.remove(Upper)
		end
		table.insert(Upper, Point)
	end

	table.remove(Lower)
	table.remove(Upper)
	for _, Point in ipairs(Upper) do
		table.insert(Lower, Point)
	end
	if #Lower >= 3 then
		table.insert(Terrain, AddBounds(Lower))
	end
end

local function AddPolygon(Terrain, Polygon)
	if type(Polygon) ~= "table" or #Polygon < 3 then
		return
	end

	local Orientation = SignedArea(Polygon) >= 0 and 1 or -1
	local IsConvex = true
	for Index = 1, #Polygon do
		local Previous = Polygon[(Index - 2) % #Polygon + 1]
		local Current = Polygon[Index]
		local NextPoint = Polygon[Index % #Polygon + 1]
		if Cross(Previous, Current, NextPoint) * Orientation < -EPSILON then
			IsConvex = false
			break
		end
	end

	if IsConvex then
		table.insert(Terrain, AddBounds(Polygon))
		return
	end

	-- STI triangulates concave Tiled polygons before creating Box2D fixtures.
	-- Ear clipping mirrors that behavior so the placement SAT test never treats
	-- a concave terrain polygon as though its empty notches were solid.
	local Indices = {}
	for Index = 1, #Polygon do
		Indices[Index] = Index
	end

	local TriangleCount = 0
	local Iterations = 0
	while #Indices > 3 and Iterations < #Polygon * #Polygon do
		Iterations = Iterations + 1
		local FoundEar = false

		for Index = 1, #Indices do
			local PreviousIndex = Indices[(Index - 2) % #Indices + 1]
			local CurrentIndex = Indices[Index]
			local NextIndex = Indices[Index % #Indices + 1]
			local Previous = Polygon[PreviousIndex]
			local Current = Polygon[CurrentIndex]
			local NextPoint = Polygon[NextIndex]

			if Cross(Previous, Current, NextPoint) * Orientation > EPSILON then
				local ContainsPoint = false
				for _, OtherIndex in ipairs(Indices) do
					if OtherIndex ~= PreviousIndex and OtherIndex ~= CurrentIndex and OtherIndex ~= NextIndex then
						if PointInTriangle(Polygon[OtherIndex], Previous, Current, NextPoint, Orientation) then
							ContainsPoint = true
							break
						end
					end
				end

				if not ContainsPoint then
					table.insert(Terrain, AddBounds({ Previous, Current, NextPoint }))
					table.remove(Indices, Index)
					TriangleCount = TriangleCount + 1
					FoundEar = true
					break
				end
			end
		end

		if not FoundEar then
			break
		end
	end

	if #Indices == 3 then
		table.insert(Terrain, AddBounds({ Polygon[Indices[1]], Polygon[Indices[2]], Polygon[Indices[3]] }))
	elseif #Indices > 3 or TriangleCount == 0 then
		-- Malformed/self-intersecting polygons should fail closed rather than
		-- permit a placement that might overlap their collision envelope.
		AddConvexHull(Terrain, Polygon)
	end
end

local function AddObjectTerrain(Terrain, Object)
	local X = (Object.x or 0)
	local Y = (Object.y or 0)
	local Width = Object.width or 0
	local Height = Object.height or 0
	local Rotation = Object.rotation or 0

	if Object.polygon and #Object.polygon >= 3 then
		local Polygon = {}
		for _, Vertex in ipairs(Object.polygon) do
			local Point = RotatePoint(X + Vertex.x, Y + Vertex.y, X, Y, Rotation)
			table.insert(Polygon, Point)
		end
		AddPolygon(Terrain, Polygon)
		return
	end

	if Object.polyline and #Object.polyline >= 2 then
		for Index = 1, #Object.polyline - 1 do
			local First = Object.polyline[Index]
			local Second = Object.polyline[Index + 1]
			local X1, Y1 = X + First.x, Y + First.y
			local X2, Y2 = X + Second.x, Y + Second.y
			local DeltaX, DeltaY = X2 - X1, Y2 - Y1
			local Length = math.sqrt(DeltaX * DeltaX + DeltaY * DeltaY)
			if Length > 0 then
				local OffsetX = -DeltaY / Length
				local OffsetY = DeltaX / Length
				local Thickness = 2
				AddPolygon(Terrain, {
					{ x = X1 + OffsetX * Thickness, y = Y1 + OffsetY * Thickness },
					{ x = X2 + OffsetX * Thickness, y = Y2 + OffsetY * Thickness },
					{ x = X2 - OffsetX * Thickness, y = Y2 - OffsetY * Thickness },
					{ x = X1 - OffsetX * Thickness, y = Y1 - OffsetY * Thickness },
				})
			end
		end
		return
	end

	if Width <= 0 or Height <= 0 then
		return
	end

	-- Tiled tile-objects are anchored at their bottom-left corner.
	if Object.gid then
		Y = Y - Height
	end

	AddPolygon(Terrain, RectanglePolygon(X, Y, Width, Height, Rotation, X, Y))
end

local function GetTileDefinitions(MapData)
	local Definitions = {}
	for _, Tileset in ipairs(MapData.tilesets or {}) do
		local FirstGid = Tileset.firstgid or 1
		for _, Tile in ipairs(Tileset.tiles or {}) do
			Definitions[FirstGid + (Tile.id or 0)] = {
				properties = Tile.properties or {},
				objectGroup = Tile.objectGroup,
				width = Tileset.tilewidth or MapData.tilewidth,
				height = Tileset.tileheight or MapData.tileheight,
			}
		end
	end
	return Definitions
end

local function ForEachTile(Data, Width, Callback)
	if type(Data) ~= "table" then
		return
	end

	if type(Data[1]) == "table" then
		for Row, Values in ipairs(Data) do
			for Column, Gid in ipairs(Values) do
				Callback(Column, Row, Gid)
			end
		end
	else
		for Index, Gid in ipairs(Data) do
			local Column = ((Index - 1) % Width) + 1
			local Row = math.floor((Index - 1) / Width) + 1
			Callback(Column, Row, Gid)
		end
	end
end

function MapCollision.buildTerrain(MapData)
	local Terrain = {}
	if type(MapData) ~= "table" then
		return Terrain
	end

	local TileWidth = MapData.tilewidth or 0
	local TileHeight = MapData.tileheight or 0
	local TileDefinitions = GetTileDefinitions(MapData)

	for _, Layer in ipairs(MapData.layers or {}) do
		local LayerProperties = Layer.properties or {}
		if Layer.type == "tilelayer" then
			local LayerWidth = Layer.width or MapData.width or 0
			local BaseX = (Layer.x or 0) * TileWidth + (Layer.offsetx or 0)
			local BaseY = (Layer.y or 0) * TileHeight + (Layer.offsety or 0)

			if LayerWidth > 0 then
				ForEachTile(Layer.data, LayerWidth, function(Column, Row, Gid)
					if type(Gid) ~= "number" or Gid == 0 then
						return
					end

					-- Tiled stores flip flags in the high three bits of a GID.
					local BaseGid = Gid % 268435456
					local TileDefinition = TileDefinitions[BaseGid]
					local TileProperties = TileDefinition and TileDefinition.properties or {}
					local TileX = BaseX + (Column - 1) * TileWidth
					local TileY = BaseY + (Row - 1) * TileHeight

					if LayerProperties.collidable == true or TileProperties.collidable == true then
						local Width = (TileDefinition and TileDefinition.width) or TileWidth
						local Height = (TileDefinition and TileDefinition.height) or TileHeight
						AddPolygon(Terrain, {
							{ x = TileX, y = TileY },
							{ x = TileX + Width, y = TileY },
							{ x = TileX + Width, y = TileY + Height },
							{ x = TileX, y = TileY + Height },
						})
					end

					-- STI also supports collision objects attached to individual tiles.
					local ObjectGroup = TileDefinition and TileDefinition.objectGroup
					for _, Object in ipairs(ObjectGroup and ObjectGroup.objects or {}) do
						if (Object.properties or {}).collidable == true then
							local TileObject = {}
							for Key, Value in pairs(Object) do
								TileObject[Key] = Value
							end
							TileObject.x = TileX + (Object.x or 0)
							TileObject.y = TileY + (Object.y or 0)
							TileObject.gid = nil
							AddObjectTerrain(Terrain, TileObject)
						end
					end
				end)
			end
		elseif Layer.type == "objectgroup" then
			for _, Object in ipairs(Layer.objects or {}) do
				if LayerProperties.collidable == true or (Object.properties or {}).collidable == true then
					local LayerObject = Object
					if (Layer.offsetx or 0) ~= 0 or (Layer.offsety or 0) ~= 0 then
						LayerObject = {}
						for Key, Value in pairs(Object) do
							LayerObject[Key] = Value
						end
						LayerObject.x = (Object.x or 0) + (Layer.offsetx or 0)
						LayerObject.y = (Object.y or 0) + (Layer.offsety or 0)
					end
					AddObjectTerrain(Terrain, LayerObject)
				end
			end
		elseif Layer.type == "imagelayer" and LayerProperties.collidable == true then
			local X = (Layer.x or 0) + (Layer.offsetx or 0)
			local Y = (Layer.y or 0) + (Layer.offsety or 0)
			AddPolygon(Terrain, {
				{ x = X, y = Y },
				{ x = X + (Layer.width or 0), y = Y },
				{ x = X + (Layer.width or 0), y = Y + (Layer.height or 0) },
				{ x = X, y = Y + (Layer.height or 0) },
			})
		end
	end

	return Terrain
end

local function ProjectPolygon(Polygon, AxisX, AxisY)
	local Minimum = math.huge
	local Maximum = -math.huge
	for _, Point in ipairs(Polygon) do
		local Projection = Point.x * AxisX + Point.y * AxisY
		Minimum = math.min(Minimum, Projection)
		Maximum = math.max(Maximum, Projection)
	end
	return Minimum, Maximum
end

local function HasSeparatingAxis(PolygonA, PolygonB, SourcePolygon)
	for Index = 1, #SourcePolygon do
		local Current = SourcePolygon[Index]
		local NextPoint = SourcePolygon[Index % #SourcePolygon + 1]
		local EdgeX = NextPoint.x - Current.x
		local EdgeY = NextPoint.y - Current.y
		local AxisX, AxisY = -EdgeY, EdgeX
		local Length = math.sqrt(AxisX * AxisX + AxisY * AxisY)

		if Length > EPSILON then
			AxisX, AxisY = AxisX / Length, AxisY / Length
			local MinA, MaxA = ProjectPolygon(PolygonA, AxisX, AxisY)
			local MinB, MaxB = ProjectPolygon(PolygonB, AxisX, AxisY)
			if MaxA <= MinB + EPSILON or MaxB <= MinA + EPSILON then
				return true
			end
		end
	end

	return false
end

function MapCollision.polygonsIntersect(PolygonA, PolygonB)
	if not PolygonA or not PolygonB or #PolygonA < 3 or #PolygonB < 3 then
		return false
	end

	local BoundsA = PolygonA.bounds or AddBounds(PolygonA).bounds
	local BoundsB = PolygonB.bounds or AddBounds(PolygonB).bounds
	if
		BoundsA.maxX <= BoundsB.minX + EPSILON
		or BoundsB.maxX <= BoundsA.minX + EPSILON
		or BoundsA.maxY <= BoundsB.minY + EPSILON
		or BoundsB.maxY <= BoundsA.minY + EPSILON
	then
		return false
	end

	return not HasSeparatingAxis(PolygonA, PolygonB, PolygonA) and not HasSeparatingAxis(PolygonA, PolygonB, PolygonB)
end

function MapCollision.canPlace(MapData, Terrain, ObjectType, X, Y, Rotation)
	if type(MapData) ~= "table" or type(X) ~= "number" or type(Y) ~= "number" or X ~= X or Y ~= Y then
		return false, "Invalid placement position."
	end

	local Polygon = MapCollision.makeObjectPolygon(ObjectType, X, Y, Rotation)
	if not Polygon then
		return false, "Unknown object type."
	end

	local MapWidth = (MapData.width or 0) * (MapData.tilewidth or 0)
	local MapHeight = (MapData.height or 0) * (MapData.tileheight or 0)
	local Bounds = Polygon.bounds
	if Bounds.minX < 0 or Bounds.minY < 0 or Bounds.maxX > MapWidth or Bounds.maxY > MapHeight then
		return false, "Place the object fully inside the map."
	end

	for _, TerrainPolygon in ipairs(Terrain or {}) do
		local TerrainBounds = TerrainPolygon.bounds
		if
			Bounds.maxX > TerrainBounds.minX + EPSILON
			and Bounds.minX < TerrainBounds.maxX - EPSILON
			and Bounds.maxY > TerrainBounds.minY + EPSILON
			and Bounds.minY < TerrainBounds.maxY - EPSILON
			and MapCollision.polygonsIntersect(Polygon, TerrainPolygon)
		then
			return false, "Objects cannot intersect terrain."
		end
	end

	return true
end

return MapCollision
