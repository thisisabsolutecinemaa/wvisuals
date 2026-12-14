-- wvisuals v1 | GLB Receiver API | loaded by the main menu
-- Returns an API table; does not create a second GUI.
local Players = game:GetService("Players")
local AssetService = game:GetService("AssetService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local MAX_TOTAL_TRIANGLES = 50000
local MAX_TRIANGLES_PER_MESH = 20000
local TARGET_HEIGHT = 5
local player = Players.LocalPlayer

local function readU32(b, p) return buffer.readu32(b, p) end
local function readU16(b, p) return buffer.readu16(b, p) end
local function readU8(b, p) return buffer.readu8(b, p) end
local function readF32(b, p) return buffer.readf32(b, p) end

local function parseGLB(bytes)
    if type(bytes) ~= "string" or #bytes < 20 then error("Файл слишком маленький или не прочитан.") end
    if bytes:sub(1,4) ~= "glTF" then error("Нет GLB-сигнатуры glTF.") end
    local raw = buffer.fromstring(bytes)
    if readU32(raw, 4) ~= 2 then error("Поддерживается только GLB 2.0.") end
    local declaredLength = readU32(raw, 8)
    if declaredLength > #bytes or declaredLength < 20 then error("Повреждён заголовок GLB.") end

    local cursor, jsonText, binData = 12, nil, nil
    while cursor + 8 <= declaredLength do
        local chunkLength = readU32(raw, cursor)
        local chunkType = readU32(raw, cursor + 4)
        local dataStart = cursor + 8
        local dataEnd = dataStart + chunkLength
        if dataEnd > declaredLength then error("Повреждён GLB chunk.") end
        local chunk = bytes:sub(dataStart + 1, dataEnd)
        if chunkType == 0x4E4F534A then
            jsonText = chunk:gsub("%z+$", "")
        elseif chunkType == 0x004E4942 then
            binData = buffer.fromstring(chunk)
        end
        cursor = dataEnd
    end
    if not jsonText or not binData then error("В GLB отсутствует JSON или BIN chunk.") end
    local doc = HttpService:JSONDecode(jsonText)
    return doc, binData
end

local function componentReader(bin, componentType, offset)
    if componentType == 5121 then return readU8(bin, offset), 1 end
    if componentType == 5123 then return readU16(bin, offset), 2 end
    if componentType == 5125 then return readU32(bin, offset), 4 end
    error("Неподдерживаемый тип индексов: " .. tostring(componentType))
end

local function accessorPosition(doc, bin, accessorIndex, vertexIndex)
    local a = doc.accessors and doc.accessors[accessorIndex + 1]
    if not a or a.type ~= "VEC3" or a.componentType ~= 5126 then
        error("POSITION должен быть VEC3 float32.")
    end
    if a.sparse then error("Sparse accessors пока не поддерживаются.") end
    local view = doc.bufferViews and doc.bufferViews[(a.bufferView or -1) + 1]
    if not view then error("Не найден bufferView POSITION.") end
    local stride = view.byteStride or 12
    local offset = (view.byteOffset or 0) + (a.byteOffset or 0) + vertexIndex * stride
    local x, y, z = readF32(bin, offset), readF32(bin, offset + 4), readF32(bin, offset + 8)
    return Vector3.new(x, y, -z)
end

local function getIndex(doc, bin, accessorIndex, itemIndex)
    local a = doc.accessors and doc.accessors[accessorIndex + 1]
    if not a or a.sparse then error("Индексы отсутствуют или используют sparse accessor.") end
    local view = doc.bufferViews and doc.bufferViews[(a.bufferView or -1) + 1]
    if not view then error("Не найден bufferView индексов.") end
    local _, bytesPerIndex = componentReader(bin, a.componentType, 0)
    local offset = (view.byteOffset or 0) + (a.byteOffset or 0) + itemIndex * bytesPerIndex
    local value = componentReader(bin, a.componentType, offset)
    return value
end

local function importFile(path)
    if type(readfile) ~= "function" then error("Executor не поддерживает readfile().") end
    local bytes = readfile(path)
    local doc, bin = parseGLB(bytes)
    if not doc.meshes then error("В GLB не найдены meshes.") end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local targetCFrame = root and (root.CFrame * CFrame.new(0, 0, -7)) or CFrame.new(0, 5, 0)
    local model = Instance.new("Model")
    model.Name = "wvisuals_GLB_" .. path:gsub("[^%w_%-]", "_")
    model.Parent = Workspace

    local totalTriangles, totalParts = 0, 0
    local minV, maxV = Vector3.new(math.huge,math.huge,math.huge), Vector3.new(-math.huge,-math.huge,-math.huge)

    for _, mesh in ipairs(doc.meshes) do
        for _, primitive in ipairs(mesh.primitives or {}) do
            if primitive.mode ~= nil and primitive.mode ~= 4 then
                error("Найден не-треугольный primitive. Поддерживается mode=4.")
            end
            local posIndex = primitive.attributes and primitive.attributes.POSITION
            if posIndex == nil then error("У primitive отсутствует POSITION.") end
            local posAccessor = doc.accessors[posIndex + 1]
            local vertexCount = posAccessor.count
            local indexAccessor = primitive.indices
            local indexCount = indexAccessor and doc.accessors[indexAccessor + 1].count or vertexCount
            local triangleCount = math.floor(indexCount / 3)
            if triangleCount <= 0 then continue end

            local material = primitive.material ~= nil and doc.materials and doc.materials[primitive.material + 1] or nil
            local pbr = material and material.pbrMetallicRoughness
            local factor = pbr and pbr.baseColorFactor or {1,1,1,1}
            local tint = Color3.new(
                math.clamp(tonumber(factor[1]) or 1, 0, 1),
                math.clamp(tonumber(factor[2]) or 1, 0, 1),
                math.clamp(tonumber(factor[3]) or 1, 0, 1)
            )
            local alpha = math.clamp(tonumber(factor[4]) or 1, 0, 1)
            local hasImageTexture = pbr and pbr.baseColorTexture ~= nil

            local remaining = MAX_TOTAL_TRIANGLES - totalTriangles
            if remaining <= 0 then break end
            local takeTriangles = math.min(triangleCount, remaining)

            -- Compute one shared bounding box so split chunks keep identical scale and alignment.
            local primitiveMin = Vector3.new(math.huge,math.huge,math.huge)
            local primitiveMax = Vector3.new(-math.huge,-math.huge,-math.huge)
            for tri = 0, takeTriangles - 1 do
                for corner = 0, 2 do
                    local sourceIndex = indexAccessor and getIndex(doc, bin, indexAccessor, tri * 3 + corner) or (tri * 3 + corner)
                    local p = accessorPosition(doc, bin, posIndex, sourceIndex)
                    primitiveMin = Vector3.new(math.min(primitiveMin.X,p.X),math.min(primitiveMin.Y,p.Y),math.min(primitiveMin.Z,p.Z))
                    primitiveMax = Vector3.new(math.max(primitiveMax.X,p.X),math.max(primitiveMax.Y,p.Y),math.max(primitiveMax.Z,p.Z))
                end
            end
            local extent = primitiveMax - primitiveMin
            local largest = math.max(extent.X, extent.Y, extent.Z)
            local scale = largest > 0 and (TARGET_HEIGHT / largest) or 1
            local center = (primitiveMin + primitiveMax) * 0.5

            -- EditableMesh has a per-mesh triangle ceiling; split large primitives into chunks.
            local chunkStart = 0
            while chunkStart < takeTriangles do
                local chunkTriangles = math.min(MAX_TRIANGLES_PER_MESH, takeTriangles - chunkStart)
                local meshData = AssetService:CreateEditableMesh()
                if not meshData then
                    error("Roblox отказал в EditableMesh: лимит памяти/API. Уже создано треугольников: " .. tostring(totalTriangles))
                end
                for tri = chunkStart, chunkStart + chunkTriangles - 1 do
                    local ids = {}
                    for corner = 0, 2 do
                        local sourceIndex = indexAccessor and getIndex(doc, bin, indexAccessor, tri * 3 + corner) or (tri * 3 + corner)
                        local p = (accessorPosition(doc, bin, posIndex, sourceIndex) - center) * scale
                        ids[corner + 1] = meshData:AddVertex(p)
                    end
                    local faceId = meshData:AddTriangle(ids[1], ids[3], ids[2])
                    -- Preserve glTF material baseColorFactor as real vertex colors.
                    local colorId = meshData:AddColor(tint, alpha)
                    meshData:SetFaceColors(faceId, {colorId, colorId, colorId})
                end

                local meshPart = AssetService:CreateMeshPartAsync(Content.fromObject(meshData), {
                    CollisionFidelity = Enum.CollisionFidelity.Box,
                    RenderFidelity = Enum.RenderFidelity.Performance
                })
                meshPart.Name = "GLB_Mesh_" .. tostring(totalParts + 1)
                meshPart.Anchored = true
                meshPart.CanCollide = false
                meshPart.CFrame = targetCFrame
                meshPart.Parent = model
                totalTriangles += chunkTriangles
                totalParts += 1
                chunkStart += chunkTriangles
            end
            minV = Vector3.new(math.min(minV.X,primitiveMin.X),math.min(minV.Y,primitiveMin.Y),math.min(minV.Z,primitiveMin.Z))
            maxV = Vector3.new(math.max(maxV.X,primitiveMax.X),math.max(maxV.Y,primitiveMax.Y),math.max(maxV.Z,primitiveMax.Z))
            if totalTriangles >= MAX_TOTAL_TRIANGLES then break end
        end
        if totalTriangles >= MAX_TOTAL_TRIANGLES then break end
    end

    if totalParts == 0 then model:Destroy(); error("Не найдено подходящей треугольной геометрии.") end
    return model, totalTriangles, totalParts
end

local API = {}
function API.Import(path)
    local model, triangles, parts = importFile(path)
    return true, model, triangles, parts
end
function API.GetLimits()
    return { totalTriangles = MAX_TOTAL_TRIANGLES, trianglesPerMesh = MAX_TRIANGLES_PER_MESH }
end
function API.CanImport()
    return type(readfile) == "function"
        and type(buffer) == "table"
        and type(AssetService.CreateEditableMesh) == "function"
        and type(AssetService.CreateMeshPartAsync) == "function"
        and type(Content) == "table"
        and type(Content.fromObject) == "function"
end
return API
