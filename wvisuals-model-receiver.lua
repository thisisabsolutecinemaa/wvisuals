-- wvisuals v1 | Local GLB Receiver | Mobile Edition
-- Arceus X Neo / Roblox client. Reads a local GLB file and attempts runtime mesh creation.
-- Supports GLB 2.0, embedded BIN, triangle primitives, POSITION float32, optional indices.
-- Deliberate mobile limits: 8,000 triangles total by default. Materials, textures, skins,
-- morph targets, sparse accessors, external buffers and node transforms are not imported.

local Players = game:GetService("Players")
local AssetService = game:GetService("AssetService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")

local MAX_TRIANGLES = 8000
local TARGET_HEIGHT = 5
local GUI_NAME = "WVisualsGLBReceiver"

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local old = playerGui:FindFirstChild(GUI_NAME)
if old then old:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = GUI_NAME
gui.ResetOnSpawn = false
pcall(function() gui.Parent = game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = playerGui end

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(330, 230)
frame.Position = UDim2.new(0.5, -165, 0.5, -115)
frame.BackgroundColor3 = Color3.fromRGB(14, 15, 19)
frame.BorderSizePixel = 0
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -20, 0, 30)
title.Position = UDim2.fromOffset(10, 8)
title.BackgroundTransparency = 1
title.Font = Enum.Font.GothamBold
title.TextSize = 16
title.TextColor3 = Color3.fromRGB(245,245,250)
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "wvisuals • GLB Receiver"
title.Parent = frame

local pathBox = Instance.new("TextBox")
pathBox.Size = UDim2.new(1, -20, 0, 36)
pathBox.Position = UDim2.fromOffset(10, 48)
pathBox.BackgroundColor3 = Color3.fromRGB(29,30,37)
pathBox.TextColor3 = Color3.fromRGB(240,240,245)
pathBox.PlaceholderColor3 = Color3.fromRGB(145,148,160)
pathBox.PlaceholderText = "Путь к файлу, например csgo_awp.glb"
pathBox.Text = "worker-in-hazmat-suit.glb"
pathBox.ClearTextOnFocus = false
pathBox.Font = Enum.Font.Gotham
pathBox.TextSize = 12
pathBox.Parent = frame
Instance.new("UICorner", pathBox).CornerRadius = UDim.new(0, 8)

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -20, 0, 58)
status.Position = UDim2.fromOffset(10, 91)
status.BackgroundTransparency = 1
status.Font = Enum.Font.Gotham
status.TextSize = 11
status.TextWrapped = true
status.TextYAlignment = Enum.TextYAlignment.Top
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextColor3 = Color3.fromRGB(180,185,198)
status.Text = "Файл должен лежать в файловой системе executor. Сначала запусти wvisuals-glb-loader.lua."
status.Parent = frame

local importButton = Instance.new("TextButton")
importButton.Size = UDim2.new(1, -20, 0, 38)
importButton.Position = UDim2.fromOffset(10, 158)
importButton.BackgroundColor3 = Color3.fromRGB(90, 75, 220)
importButton.TextColor3 = Color3.new(1,1,1)
importButton.Font = Enum.Font.GothamBold
importButton.TextSize = 13
importButton.Text = "IMPORT GLB TO WORKSPACE"
importButton.Parent = frame
Instance.new("UICorner", importButton).CornerRadius = UDim.new(0, 8)

local closeButton = Instance.new("TextButton")
closeButton.Size = UDim2.fromOffset(26, 26)
closeButton.Position = UDim2.new(1, -34, 0, 8)
closeButton.BackgroundColor3 = Color3.fromRGB(42,43,52)
closeButton.TextColor3 = Color3.new(1,1,1)
closeButton.Text = "×"
closeButton.Font = Enum.Font.GothamBold
closeButton.TextSize = 18
closeButton.Parent = frame
Instance.new("UICorner", closeButton).CornerRadius = UDim.new(0, 7)
closeButton.MouseButton1Click:Connect(function() gui:Destroy() end)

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

            local remaining = MAX_TRIANGLES - totalTriangles
            if remaining <= 0 then break end
            local takeTriangles = math.min(triangleCount, remaining)
            local meshData = AssetService:CreateEditableMesh()
            if not meshData then error("Roblox отказал в EditableMesh: лимит памяти или API недоступен.") end

            local vertexIds = {}
            local primitiveMin = Vector3.new(math.huge,math.huge,math.huge)
            local primitiveMax = Vector3.new(-math.huge,-math.huge,-math.huge)
            for tri = 0, takeTriangles - 1 do
                local ids = {}
                for corner = 0, 2 do
                    local sourceIndex = indexAccessor and getIndex(doc, bin, indexAccessor, tri * 3 + corner) or (tri * 3 + corner)
                    local p = accessorPosition(doc, bin, posIndex, sourceIndex)
                    primitiveMin = Vector3.new(math.min(primitiveMin.X,p.X),math.min(primitiveMin.Y,p.Y),math.min(primitiveMin.Z,p.Z))
                    primitiveMax = Vector3.new(math.max(primitiveMax.X,p.X),math.max(primitiveMax.Y,p.Y),math.max(primitiveMax.Z,p.Z))
                    ids[corner + 1] = meshData:AddVertex(p)
                    vertexIds[#vertexIds + 1] = ids[corner + 1]
                end
                -- Z is flipped for GLTF-to-Roblox handedness, so reverse triangle winding.
                meshData:AddTriangle(ids[1], ids[3], ids[2])
            end

            local extent = primitiveMax - primitiveMin
            local largest = math.max(extent.X, extent.Y, extent.Z)
            local scale = largest > 0 and (TARGET_HEIGHT / largest) or 1
            local center = (primitiveMin + primitiveMax) * 0.5
            -- Normalize and center this primitive to a mobile-friendly size.
            for _, vertexId in ipairs(vertexIds) do
                meshData:SetPosition(vertexId, (meshData:GetPosition(vertexId) - center) * scale)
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
            totalTriangles += takeTriangles
            totalParts += 1
            minV = Vector3.new(math.min(minV.X,primitiveMin.X),math.min(minV.Y,primitiveMin.Y),math.min(minV.Z,primitiveMin.Z))
            maxV = Vector3.new(math.max(maxV.X,primitiveMax.X),math.max(maxV.Y,primitiveMax.Y),math.max(maxV.Z,primitiveMax.Z))
            if totalTriangles >= MAX_TRIANGLES then break end
        end
        if totalTriangles >= MAX_TRIANGLES then break end
    end

    if totalParts == 0 then model:Destroy(); error("Не найдено подходящей треугольной геометрии.") end
    return model, totalTriangles, totalParts
end

importButton.MouseButton1Click:Connect(function()
    importButton.Active = false
    importButton.Text = "IMPORTING..."
    status.TextColor3 = Color3.fromRGB(235,195,110)
    status.Text = "Чтение GLB и создание геометрии..."
    task.spawn(function()
        local ok, result, triangles, parts = pcall(importFile, pathBox.Text)
        if ok then
            status.TextColor3 = Color3.fromRGB(120,220,150)
            status.Text = "Готово: " .. tostring(triangles) .. " треугольников, " .. tostring(parts) .. " MeshPart. Если модель не видна — проверь поддержку EditableMesh executor'ом."
            importButton.Text = "IMPORTED"
        else
            status.TextColor3 = Color3.fromRGB(240,125,125)
            status.Text = "Ошибка: " .. tostring(result)
            importButton.Text = "RETRY IMPORT"
        end
        importButton.Active = true
    end)
end)

print("[wvisuals] GLB Receiver Mobile Edition loaded.")
