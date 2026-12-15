-- wvisuals v1 | GLB Receiver API | loaded by the main menu
-- Returns an API table; does not create a second GUI.
local Players = game:GetService("Players")
local AssetService = game:GetService("AssetService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local MAX_TOTAL_TRIANGLES = 300000
local MAX_TRIANGLES_PER_MESH = 20000
local COLOR_PALETTE_SIZE = 1024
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


-- glTF node transforms: mesh vertices are local to their node. Apply the active
-- scene hierarchy before calculating bounds or creating EditableMesh geometry.
local function matIdentity()
    return {1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1}
end
local function matMul(a,b)
    local o = {}
    for r=0,3 do
        for c=0,3 do
            local v = 0
            for k=0,3 do v += a[r*4+k+1] * b[k*4+c+1] end
            o[r*4+c+1] = v
        end
    end
    return o
end
local function nodeMatrix(node)
    if node.matrix then
        local m = {}
        for r=0,3 do for c=0,3 do m[r*4+c+1] = node.matrix[c*4+r+1] end end
        return m
    end
    local t, q, sc = node.translation or {0,0,0}, node.rotation or {0,0,0,1}, node.scale or {1,1,1}
    local x,y,z,w = q[1],q[2],q[3],q[4]
    local xx,yy,zz = x*x,y*y,z*z
    local xy,xz,yz,wx,wy,wz = x*y,x*z,y*z,w*x,w*y,w*z
    return {
        (1-2*(yy+zz))*sc[1], (2*(xy-wz))*sc[2], (2*(xz+wy))*sc[3], t[1],
        (2*(xy+wz))*sc[1], (1-2*(xx+zz))*sc[2], (2*(yz-wx))*sc[3], t[2],
        (2*(xz-wy))*sc[1], (2*(yz+wx))*sc[2], (1-2*(xx+yy))*sc[3], t[3],
        0,0,0,1
    }
end
local function transformPosition(doc, bin, accessorIndex, vertexIndex, matrix)
    local a = doc.accessors[accessorIndex + 1]
    local view = doc.bufferViews[(a.bufferView or -1) + 1]
    local offset = (view.byteOffset or 0) + (a.byteOffset or 0) + vertexIndex * (view.byteStride or 12)
    local x,y,z = readF32(bin,offset), readF32(bin,offset+4), readF32(bin,offset+8)
    local m = matrix
    return Vector3.new(
        m[1]*x + m[2]*y + m[3]*z + m[4],
        m[5]*x + m[6]*y + m[7]*z + m[8],
        -(m[9]*x + m[10]*y + m[11]*z + m[12])
    )
end
local function collectMeshInstances(doc)
    local result, nodes = {}, doc.nodes or {}
    local scenes = doc.scenes or {}
    if #nodes == 0 or #scenes == 0 then
        for i, mesh in ipairs(doc.meshes or {}) do
            table.insert(result, {meshIndex=i, matrix=matIdentity()})
        end
        return result
    end
    local scene = scenes[(doc.scene or 0) + 1] or scenes[1]
    local function visit(nodeIndex, parentMatrix, depth)
        if depth > 128 then error("Слишком глубокая иерархия glTF nodes.") end
        local node = nodes[nodeIndex + 1]
        if not node then return end
        local world = matMul(parentMatrix, nodeMatrix(node))
        if node.mesh ~= nil then table.insert(result, {meshIndex=node.mesh+1, matrix=world}) end
        for _, child in ipairs(node.children or {}) do visit(child, world, depth+1) end
    end
    for _, rootNode in ipairs(scene.nodes or {}) do visit(rootNode, matIdentity(), 0) end
    if #result == 0 then
        for i, mesh in ipairs(doc.meshes or {}) do
            table.insert(result, {meshIndex=i, matrix=matIdentity()})
        end
    end
    return result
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

-- glTF COLOR_0 supports VEC3/VEC4 with float or normalized unsigned integers.
local function accessorUV(doc, bin, accessorIndex, vertexIndex, textureTransform)
    local a = doc.accessors and doc.accessors[accessorIndex + 1]
    if not a or a.type ~= "VEC2" then error("TEXCOORD должен быть VEC2.") end
    if a.sparse then error("Sparse TEXCOORD accessors пока не поддерживаются.") end
    local view = doc.bufferViews and doc.bufferViews[(a.bufferView or -1) + 1]
    if not view then error("Не найден bufferView TEXCOORD.") end
    local componentSize = ({[5121]=1,[5123]=2,[5126]=4})[a.componentType]
    if not componentSize then error("Неподдерживаемый тип TEXCOORD.") end
    local stride = view.byteStride or (componentSize * 2)
    local base = (view.byteOffset or 0) + (a.byteOffset or 0) + vertexIndex * stride
    local u, v
    if a.componentType == 5126 then
        u, v = readF32(bin, base), readF32(bin, base + 4)
    elseif a.componentType == 5121 then
        u, v = readU8(bin, base), readU8(bin, base + 1)
        if a.normalized then u, v = u / 255, v / 255 end
    else
        u, v = readU16(bin, base), readU16(bin, base + 2)
        if a.normalized then u, v = u / 65535, v / 65535 end
    end
    local transform = textureTransform or {}
    local scale, offset = transform.scale or {1,1}, transform.offset or {0,0}
    local su, sv = u * (scale[1] or 1), v * (scale[2] or 1)
    local angle = tonumber(transform.rotation) or 0
    local c, sn = math.cos(angle), math.sin(angle)
    local ru, rv = su*c - sv*sn, su*sn + sv*c
    -- glTF TEXCOORD values are passed through unchanged in orientation.
    -- Roblox EditableMesh UVs use the same normalized corner coordinates here;
    -- flipping V moves atlas islands (faces/eyes/clothing) to unrelated regions.
    return Vector2.new(ru + (offset[1] or 0), rv + (offset[2] or 0))
end

local function getEmbeddedTexture(doc, bytes, primitive)
    local material = primitive.material ~= nil and doc.materials and doc.materials[primitive.material + 1] or nil
    local pbr = material and material.pbrMetallicRoughness
    local textureInfo = pbr and pbr.baseColorTexture
    if not textureInfo then return nil end
    local texture = doc.textures and doc.textures[(textureInfo.index or -1) + 1]
    local image = texture and doc.images and doc.images[(texture.source or -1) + 1]
    if not image then return nil end
    if image.bufferView ~= nil then
        local view = doc.bufferViews and doc.bufferViews[image.bufferView + 1]
        if not view then return nil end
        local first = (view.byteOffset or 0) + 1
        local last = first + view.byteLength - 1
        local ext = (image.mimeType == "image/jpeg" or image.mimeType == "image/jpg") and "jpg" or "png"
        return bytes:sub(first, last), ext, textureInfo.texCoord or 0
    end
    return nil
end

local function quantizeColor(color, alpha, paletteSize)
    -- Reserve four alpha buckets so RGB+alpha combinations never exceed the selected palette.
    local levels = math.max(2, math.floor((paletteSize / 4) ^ (1/3)))
    local function q(v)
        local n = math.floor(math.clamp(v, 0, 1) * (levels - 1) + 0.5)
        return n / (levels - 1), n
    end
    local r, ri = q(color.R)
    local g, gi = q(color.G)
    local b, bi = q(color.B)
    local ai = math.floor(math.clamp(alpha, 0, 1) * 3 + 0.5)
    return Color3.new(r,g,b), ai / 3, tostring(ri)..":"..tostring(gi)..":"..tostring(bi)..":"..tostring(ai)
end

local function accessorColor(doc, bin, accessorIndex, vertexIndex)
    local a = doc.accessors and doc.accessors[accessorIndex + 1]
    if not a or (a.type ~= "VEC3" and a.type ~= "VEC4") then
        error("COLOR_0 должен быть VEC3 или VEC4.")
    end
    if a.sparse then error("Sparse COLOR_0 accessors пока не поддерживаются.") end
    local view = doc.bufferViews and doc.bufferViews[(a.bufferView or -1) + 1]
    if not view then error("Не найден bufferView COLOR_0.") end
    local componentSize = ({[5121]=1,[5123]=2,[5126]=4})[a.componentType]
    if not componentSize then error("Неподдерживаемый тип COLOR_0: " .. tostring(a.componentType)) end
    local componentCount = a.type == "VEC4" and 4 or 3
    local stride = view.byteStride or (componentSize * componentCount)
    local base = (view.byteOffset or 0) + (a.byteOffset or 0) + vertexIndex * stride
    local values = {}
    for i = 0, componentCount - 1 do
        local offset = base + i * componentSize
        local value
        if a.componentType == 5121 then value = readU8(bin, offset)
        elseif a.componentType == 5123 then value = readU16(bin, offset)
        else value = readF32(bin, offset) end
        if a.normalized and a.componentType == 5121 then value = value / 255
        elseif a.normalized and a.componentType == 5123 then value = value / 65535 end
        values[i + 1] = math.clamp(value, 0, 1)
    end
    return values
end


local function decodeImageDataUri(uri)
    local mime, encoded = uri:match("^data:image/([%w%+%-%.]+);base64,(.+)$")
    if not mime or not encoded then return nil end
    local decoder
    if type(base64decode) == "function" then decoder = base64decode
    elseif type(base64_decode) == "function" then decoder = base64_decode
    elseif type(crypt) == "table" and type(crypt.base64decode) == "function" then decoder = crypt.base64decode
    elseif type(syn) == "table" and type(syn.crypt) == "table" and type(syn.crypt.base64) == "table" and type(syn.crypt.base64.decode) == "function" then decoder = syn.crypt.base64.decode end
    if not decoder then return nil end
    local ok, decoded = pcall(decoder, encoded)
    if not ok or type(decoded) ~= "string" then return nil end
    return decoded, (mime == "jpeg" or mime == "jpg") and "jpg" or "png"
end

local function embeddedTexture(doc, bytes, primitive, glbPath)
    local material = primitive.material ~= nil and doc.materials and doc.materials[primitive.material + 1]
    local pbr = material and material.pbrMetallicRoughness
    local info = pbr and pbr.baseColorTexture
    if not info then return nil end
    local texture = doc.textures and doc.textures[info.index + 1]
    local image = texture and doc.images and doc.images[(texture.source or -1) + 1]
    if not image then return nil end
    local ext = (image.mimeType == "image/jpeg" or image.mimeType == "image/jpg") and "jpg" or "png"
    local transform = (info.extensions or {}).KHR_texture_transform or {}
    local texCoord = transform.texCoord or info.texCoord or 0
    if image.bufferView ~= nil then
        local view = doc.bufferViews and doc.bufferViews[image.bufferView + 1]
        if not view then return nil end
        local first = (view.byteOffset or 0) + 1
        local last = first + view.byteLength - 1
        return bytes:sub(first, last), ext, texCoord, transform
    end
    if type(image.uri) == "string" then
        if image.uri:sub(1,5) == "data:" then
            local imageBytes, dataExt = decodeImageDataUri(image.uri)
            if imageBytes then return imageBytes, dataExt, texCoord, transform end
        elseif image.uri:match("^https?://") then
            local ok, imageBytes = pcall(function() return game:HttpGet(image.uri) end)
            if ok and type(imageBytes) == "string" and #imageBytes > 8 then
                return imageBytes, ext, texCoord, transform
            end
        elseif type(readfile) == "function" then
            local base = type(glbPath) == "string" and glbPath:match("^(.*[/\\\\])") or ""
            local ok, imageBytes = pcall(readfile, base .. image.uri)
            if ok and type(imageBytes) == "string" and #imageBytes > 8 then
                return imageBytes, ext, texCoord, transform
            end
        end
    end
    return nil
end

local function quantizeColor(color, alpha, paletteSize)
    local levels = math.max(2, math.floor((paletteSize / 4) ^ (1/3)))
    local function q(v)
        local n = math.floor(math.clamp(v, 0, 1) * (levels - 1) + 0.5)
        return n / (levels - 1), n
    end
    local r, ri = q(color.R)
    local g, gi = q(color.G)
    local b, bi = q(color.B)
    local ai = math.floor(math.clamp(alpha, 0, 1) * 3 + 0.5)
    return Color3.new(r,g,b), ai / 3, ri..":"..gi..":"..bi..":"..ai
end

local function importFile(path, targetPart, targetOffset, hideTarget, requestedTargetDimension, job)
    if type(readfile) ~= "function" then error("Executor не поддерживает readfile().") end
    local function checkpoint(phase, current, total, message)
        if job and job.cancelled then error("Импорт отменён пользователем.") end
        if job then job.phase = phase end
        if job and type(job.progress) == "function" then
            pcall(job.progress, phase, current or 0, total or 1, message or phase)
        end
        task.wait()
    end
    checkpoint("READ", 0, 1, "Чтение GLB")
    local bytes = readfile(path)
    checkpoint("PARSE", 0, 1, "Разбор GLB / JSON / BIN")
    local doc, bin = parseGLB(bytes)
    if not doc.meshes then error("В GLB не найдены meshes.") end

    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if targetPart and not targetPart:IsA("BasePart") then error("Цель косметической привязки не является BasePart.") end
    local targetCFrame = targetPart and (targetPart.CFrame * (typeof(targetOffset) == "CFrame" and targetOffset or CFrame.new())) or (root and (root.CFrame * CFrame.new(0, 0, -7)) or CFrame.new(0, 5, 0))
    local model = Instance.new("Model")
    model.Name = "wvisuals_GLB_" .. path:gsub("[^%w_%-]", "_")
    model.Parent = targetPart and targetPart.Parent or Workspace
    if job then job.model = model end

    local totalTriangles, totalParts = 0, 0
    local hasImageTextures, textureAssetsLoaded = false, 0
    local targetLargestDimension = tonumber(requestedTargetDimension) or (targetPart and 3.5 or TARGET_HEIGHT)
    -- Use one shared origin and scale for the ENTIRE GLB. Per-primitive centering
    -- makes separate body parts overlap and causes the model to sit badly on the avatar.
    local minV, maxV = Vector3.new(math.huge,math.huge,math.huge), Vector3.new(-math.huge,-math.huge,-math.huge)
    local meshInstances = collectMeshInstances(doc)
    local boundsWork = 0
    checkpoint("ANALYZE", 0, #meshInstances, "Анализ сцены, узлов и материалов")
    for _, instance in ipairs(meshInstances) do
        local mesh = doc.meshes[instance.meshIndex]
        if mesh then
        for _, primitive in ipairs(mesh.primitives or {}) do
            local posIndex = primitive.attributes and primitive.attributes.POSITION
            if posIndex ~= nil then
                local posAccessor = doc.accessors[posIndex + 1]
                local indexAccessor = primitive.indices
                local indexCount = indexAccessor and doc.accessors[indexAccessor + 1].count or posAccessor.count
                for item = 0, indexCount - 1 do
                    local sourceIndex = indexAccessor and getIndex(doc, bin, indexAccessor, item) or item
                    local p = transformPosition(doc, bin, posIndex, sourceIndex, instance.matrix)
                    minV = Vector3.new(math.min(minV.X,p.X),math.min(minV.Y,p.Y),math.min(minV.Z,p.Z))
                    maxV = Vector3.new(math.max(maxV.X,p.X),math.max(maxV.Y,p.Y),math.max(maxV.Z,p.Z))
                    boundsWork += 1
                    if boundsWork % 2500 == 0 then checkpoint("ANALYZE", boundsWork, math.max(1, doc.accessors[posIndex + 1].count), "Расчёт границ и масштаба модели") end
                end
            end
        end
        end
    end
    if minV.X == math.huge then error("В GLB нет вершин POSITION.") end
    local globalExtent = maxV - minV
    local globalLargest = math.max(globalExtent.X, globalExtent.Y, globalExtent.Z)
    local globalScale = globalLargest > 0 and (targetLargestDimension / globalLargest) or 1
    local globalCenter = (minV + maxV) * 0.5
    checkpoint("GEOMETRY", 0, 1, "Геометрия подготовлена; масштаб рассчитан")

    local processedTriangles = 0
    for _, instance in ipairs(meshInstances) do
        local mesh = doc.meshes[instance.meshIndex]
        if mesh then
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
            if hasImageTexture then hasImageTextures = true end
            local colorAccessor = primitive.attributes and primitive.attributes.COLOR_0
            -- glTF bufferView offsets for embedded images are relative to the BIN chunk,
            -- not to the complete GLB file (which also contains the 12-byte header and JSON chunk).
            local binBytes = buffer.tostring(bin)
            checkpoint("TEXTURE", totalParts, math.max(1, #meshInstances), "Извлечение изображений, материалов и UV")
            local textureBytes, textureExt, textureSet, textureTransform = embeddedTexture(doc, binBytes, primitive, path)
            local uvAccessor = primitive.attributes and primitive.attributes["TEXCOORD_" .. tostring(textureSet or 0)]
            local textureAsset
            local assetLoader = type(getcustomasset) == "function" and getcustomasset or getsynasset
            if textureBytes and type(writefile) == "function" and type(assetLoader) == "function" then
                local modelTextureKey = tostring(path or "model"):gsub("[^%w_%-]", "_")
                local uniqueTextureKey = HttpService:GenerateGUID(false):gsub("[^%w]", "")
                local texturePath = "wvisuals_texture_" .. modelTextureKey .. "_mat" .. tostring(primitive.material or 0) .. "_" .. uniqueTextureKey .. "." .. textureExt
                if pcall(writefile, texturePath, textureBytes) then
                    local assetOK, assetUri = pcall(assetLoader, texturePath)
                    if assetOK and type(assetUri) == "string" then textureAsset = assetUri; textureAssetsLoaded += 1 end
                end
            end

            local remaining = MAX_TOTAL_TRIANGLES - totalTriangles
            if remaining <= 0 then break end
            local takeTriangles = math.min(triangleCount, remaining)

            -- All primitives share the same model-space origin and scale.
            -- EditableMesh has a per-mesh triangle ceiling; split large primitives into chunks.
            local chunkStart = 0
            while chunkStart < takeTriangles do
                local chunkTriangles = math.min(MAX_TRIANGLES_PER_MESH, takeTriangles - chunkStart)
                local meshData = AssetService:CreateEditableMesh()
                if not meshData then
                    error("Roblox отказал в EditableMesh: лимит памяти/API. Уже создано треугольников: " .. tostring(totalTriangles))
                end
                local colorCache = {}
                local uvOverflow = false
                for tri = chunkStart, chunkStart + chunkTriangles - 1 do
                    if (tri - chunkStart) % 500 == 0 then
                        checkpoint("BUILD_MESH", processedTriangles, math.max(1, MAX_TOTAL_TRIANGLES), "Создание вершин, граней и UV")
                    end
                    local ids, cornerColors, cornerUVs = {}, {}, {}
                    for corner = 0, 2 do
                        local sourceIndex = indexAccessor and getIndex(doc, bin, indexAccessor, tri * 3 + corner) or (tri * 3 + corner)
                        local p = (transformPosition(doc, bin, posIndex, sourceIndex, instance.matrix) - globalCenter) * globalScale
                        ids[corner + 1] = meshData:AddVertex(p)
                        local cr, cg, cb, ca = 1, 1, 1, 1
                        if colorAccessor ~= nil then
                            local vertexColor = accessorColor(doc, bin, colorAccessor, sourceIndex)
                            cr, cg, cb, ca = vertexColor[1], vertexColor[2], vertexColor[3], vertexColor[4] or 1
                        end
                        local rawColor = Color3.new(math.clamp(cr * tint.R,0,1), math.clamp(cg * tint.G,0,1), math.clamp(cb * tint.B,0,1))
                        local finalColor, finalAlpha, colorKey = quantizeColor(rawColor, math.clamp(ca * alpha,0,1), COLOR_PALETTE_SIZE)
                        local colorId = colorCache[colorKey]
                        if not colorId then
                            colorId = meshData:AddColor(finalColor, finalAlpha)
                            colorCache[colorKey] = colorId
                        end
                        cornerColors[corner + 1] = colorId
                        if textureAsset and uvAccessor ~= nil then
                            -- Keep the UV value attached to this exact source corner.
                            -- Do not deduplicate UV IDs: UV seams and mirrored islands must remain independent.
                            cornerUVs[corner + 1] = accessorUV(doc, bin, uvAccessor, sourceIndex, textureTransform)
                        end
                    end
                    local faceId = meshData:AddTriangle(ids[1], ids[3], ids[2])
                    -- Face corner order follows AddTriangle(ids[1], ids[3], ids[2]).
                    meshData:SetFaceColors(faceId, {cornerColors[1], cornerColors[3], cornerColors[2]})
                    if textureAsset and uvAccessor ~= nil and cornerUVs[1] and cornerUVs[2] and cornerUVs[3] then
                        -- AddTriangle was created in 1,3,2 order. Fetch each face-corner UV
                        -- directly and write the matching source UV; this avoids UV seam/ID
                        -- reuse causing faces (especially eyes/mouth) to sample another island.
                        local sourceUVs = {cornerUVs[1], cornerUVs[3], cornerUVs[2]}
                        -- Assign fresh UV IDs per face corner. This preserves atlas
                        -- seams even when adjacent triangles share the same position.
                        local uvIds = {
                            meshData:AddUV(sourceUVs[1]),
                            meshData:AddUV(sourceUVs[2]),
                            meshData:AddUV(sourceUVs[3])
                        }
                        local uvSetOK = pcall(function()
                            meshData:SetFaceUVs(faceId, uvIds)
                        end)
                        if not uvSetOK then
                            -- Compatibility fallback for older EditableMesh implementations.
                            local faceVertices = {ids[1], ids[3], ids[2]}
                            for uvCorner = 1, 3 do
                                local uvId = meshData:GetVertexFaceUV(faceVertices[uvCorner], faceId)
                                if uvId then meshData:SetUV(uvId, sourceUVs[uvCorner]) end
                            end
                        end
                    end
                end

                local meshPart = AssetService:CreateMeshPartAsync(Content.fromObject(meshData), {
                    CollisionFidelity = Enum.CollisionFidelity.Box,
                    RenderFidelity = Enum.RenderFidelity.Performance
                })
                checkpoint("RENDER", totalParts, math.max(1, math.ceil(takeTriangles / MAX_TRIANGLES_PER_MESH)), "Создание клиентской MeshPart")
                meshPart.Name = "GLB_Mesh_" .. tostring(totalParts + 1)
                meshPart.Anchored = targetPart == nil
                meshPart.CanCollide = false
                meshPart.CanTouch = false
                meshPart.CanQuery = false
                meshPart.Massless = true
                meshPart.Color = Color3.new(1, 1, 1)
                if textureAsset and uvAccessor ~= nil then
                    -- SurfaceAppearance is the supported material path for textured MeshParts.
                    local appearance = Instance.new("SurfaceAppearance")
                    local applied = pcall(function()
                        appearance.ColorMap = textureAsset
                        appearance.Parent = meshPart
                    end)
                    if not applied then
                        appearance:Destroy()
                        pcall(function() meshPart.TextureID = textureAsset end)
                    end
                end
                meshPart.CFrame = targetCFrame
                meshPart.Parent = model
                if targetPart then
                    local weld = Instance.new("WeldConstraint")
                    weld.Part0 = targetPart
                    weld.Part1 = meshPart
                    weld.Parent = meshPart
                end
                totalTriangles += chunkTriangles
                processedTriangles += chunkTriangles
                totalParts += 1
                chunkStart += chunkTriangles
            end
            if totalTriangles >= MAX_TOTAL_TRIANGLES then break end
        end
        if totalTriangles >= MAX_TOTAL_TRIANGLES then break end
        end
    end

    if totalParts == 0 then model:Destroy(); error("Не найдено подходящей треугольной геометрии.") end
    checkpoint("FINALIZE", totalParts, totalParts, "Финальная сборка и привязка объекта")
    if targetPart then
        if hideTarget ~= false then targetPart.LocalTransparencyModifier = 1 end
        model.Name = "wvisuals_Cosmetic_" .. path:gsub("[^%w_%-]", "_")
    end
    return model, totalTriangles, totalParts, hasImageTextures, textureAssetsLoaded
end

local API = {}
function API.Import(path, targetPart, targetOffset, hideTarget, requestedTargetDimension)
    local model, triangles, parts, hasImageTextures, textureAssetsLoaded = importFile(path, targetPart, targetOffset, hideTarget, requestedTargetDimension)
    return true, model, triangles, parts, hasImageTextures, textureAssetsLoaded
end

-- Fully client-side staged pipeline. Heavy parsing/build work runs in its own task,
-- yields between batches, reports progress, and can be cancelled without freezing the menu.
function API.ImportAsync(path, targetPart, targetOffset, hideTarget, requestedTargetDimension, onProgress, onComplete)
    local job = {cancelled = false, done = false, phase = "QUEUED"}
    job.progress = onProgress
    function job:Cancel()
        if self.done then return false end
        self.cancelled = true
        return true
    end
    task.spawn(function()
        local ok, model, triangles, parts, hasImageTextures, textureAssetsLoaded = pcall(
            importFile, path, targetPart, targetOffset, hideTarget, requestedTargetDimension, job
        )
        job.done = true
        job.phase = ok and "DONE" or "ERROR"
        if not ok and job.model then
            pcall(function() job.model:Destroy() end)
            job.model = nil
        end
        if not ok and type(model) == "string" and string.find(model, "отменён", 1, true) then
            job.phase = "CANCELLED"
        end
        if type(onComplete) == "function" then
            pcall(onComplete, ok, model, triangles, parts, hasImageTextures, textureAssetsLoaded, job.phase)
        end
    end)
    return job
end
function API.SetColorPaletteSize(size)
    local allowed = {[256]=true,[512]=true,[1024]=true,[2048]=true}
    if not allowed[size] then return false, "Допустимые палитры: 256, 512, 1024, 2048." end
    COLOR_PALETTE_SIZE = size
    return true, COLOR_PALETTE_SIZE
end
function API.GetLimits()
    return { totalTriangles = MAX_TOTAL_TRIANGLES, trianglesPerMesh = MAX_TRIANGLES_PER_MESH, colorPalette = COLOR_PALETTE_SIZE }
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
