-- wvisuals v1 | Arceus X Neo | client-side visual menu
-- Standalone: no Roblox Studio folders, ModuleScripts, or ReplicatedStorage setup.
-- GLB receiver is loaded automatically by this menu. Local import requires executor/API support.

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local GUI_NAME = "WVisualsV1_Arceus"
-- Clear stale menu copies from both possible parents.
for _, container in ipairs({playerGui, game:GetService("CoreGui")}) do
    pcall(function()
        local old = container:FindFirstChild(GUI_NAME)
        if old then old:Destroy() end
    end)
end

-- Repository-driven GLB catalogue. Every .glb on main is discovered automatically.
local MODEL_FILES, MODEL_URLS, TEXTURE_URLS = {}, {}, {}
local MODEL_ORDER, CHARACTER_MODEL_ORDER, WEAPON_MODEL_ORDER = {}, {}, {}
local RECEIVER_URL = "https://raw.githubusercontent.com/thisisabsolutecinemaa/wvisuals/main/wvisuals-model-receiver.lua?v=0a5c34f"
local GLBReceiver
local activeCosmeticModel, activeCosmeticHandle, activeCosmeticTool
local WEAPON_HINTS = {"awp","ak","gun","rifle","weapon","pistol","shotgun","sniper","smg","m4","glock","deagle","revolver","kar98","mosin","scar","aug","mp5","vector"}
local NON_WEAPON_HINTS = {"lantern","flashlight","torch","lamp","medkit","bandage","food","toolbox","radio"}
local MODEL_CATALOG_URL = "https://api.github.com/repos/thisisabsolutecinemaa/wvisuals/git/trees/main?recursive=1"
local function refreshRepoModels()
    local ok, body = pcall(function() return game:HttpGet(MODEL_CATALOG_URL) end)
    if not ok or type(body) ~= "string" then return false, "Не удалось получить список моделей GitHub." end
    local decodedOK, data = pcall(function() return HttpService:JSONDecode(body) end)
    if not decodedOK or type(data) ~= "table" or type(data.tree) ~= "table" then
        return false, "GitHub вернул некорректный список файлов."
    end
    local files, urls, textureUrls, all, chars, weapons = {}, {}, {}, {}, {}, {}
    local seen = {}
    for _, item in ipairs(data.tree) do
        if item.type == "blob" and type(item.path) == "string" then
            local lowerPath = item.path:lower()
            if lowerPath:match("%.png$") or lowerPath:match("%.jpg$") or lowerPath:match("%.jpeg$") or lowerPath:match("%.webp$") then
                textureUrls[item.path:match("[^/]+$")] = item.path
            end
        end
        if item.type == "blob" and type(item.path) == "string" and item.path:lower():match("%.glb$") then
            local filename = item.path:match("[^/]+$")
            local base = filename:gsub("%.[Gg][Ll][Bb]$", "")
            local display = base:gsub("[_%-]+", " ")
            display = display:gsub("(%S)(%S*)", function(first, rest) return first:upper() .. rest end)
            if base:lower() == "csgo_awp" then display = "AWP"
            elseif base:lower() == "ak47" then display = "AK-47"
            elseif base:lower() == "worker-in-hazmat-suit" then display = "ОЗК / Hazmat"
            elseif base:lower() == "tung_tung_tung_sahur" then display = "Tung Tung Sahur"
            elseif base:lower() == "steve_minecraft" then display = "Steve Minecraft" end
            local key = display
            if seen[key] then key = display .. " [" .. tostring(#all + 1) .. "]" end
            seen[key] = true
            files[key], urls[key] = filename, item.path
            table.insert(all, key)
            local lower = (display .. " " .. base):lower()
            local isWeapon = false
            for _, hint in ipairs(WEAPON_HINTS) do
                if lower:find(hint, 1, true) then isWeapon = true break end
            end
            for _, hint in ipairs(NON_WEAPON_HINTS) do
                if lower:find(hint, 1, true) then isWeapon = false break end
            end
            table.insert(isWeapon and weapons or chars, key)
        end
    end
    table.sort(all); table.sort(chars); table.sort(weapons)
    MODEL_FILES, MODEL_URLS, TEXTURE_URLS = files, urls, textureUrls
    MODEL_ORDER, CHARACTER_MODEL_ORDER, WEAPON_MODEL_ORDER = all, chars, weapons
    return true, "Найдено GLB: " .. tostring(#all) .. " (персонажи/объекты: " .. tostring(#chars) .. ", оружие: " .. tostring(#weapons) .. ")."
end
local function findEquippedTool()
    local character = player.Character
    if not character then return nil, nil, "Character not loaded" end
    for _, item in ipairs(character:GetChildren()) do
        if item:IsA("Tool") then
            local lower = string.lower(item.Name)
            local rejected = false
            for _, hint in ipairs(NON_WEAPON_HINTS) do
                if string.find(lower, hint, 1, true) then rejected = true break end
            end
            local accepted = false
            for _, hint in ipairs(WEAPON_HINTS) do
                if string.find(lower, hint, 1, true) then accepted = true break end
            end
            local handle = item:FindFirstChild("Handle")
            if not rejected and accepted and handle and handle:IsA("BasePart") then
                return item, handle
            end
        end
    end
    return nil, nil, "No recognizable firearm Tool found. Lanterns and generic Tools are rejected."
end
local hiddenWeaponItems = {}
local function restoreOriginalWeapon()
    for instance, saved in pairs(hiddenWeaponItems) do
        if instance and instance.Parent then
            pcall(function() instance[saved.property] = saved.value end)
        end
    end
    table.clear(hiddenWeaponItems)
end
local function hideOriginalWeapon(tool)
    restoreOriginalWeapon()
    if not tool then return end
    for _, instance in ipairs(tool:GetDescendants()) do
        if instance:IsA("BasePart") then
            hiddenWeaponItems[instance] = {property = "LocalTransparencyModifier", value = instance.LocalTransparencyModifier}
            instance.LocalTransparencyModifier = 1
        elseif instance:IsA("Decal") or instance:IsA("Texture") then
            hiddenWeaponItems[instance] = {property = "Transparency", value = instance.Transparency}
            instance.Transparency = 1
        end
    end
end
local function clearCosmeticReplacement()
    restoreOriginalWeapon()
    if activeCosmeticModel then pcall(function() activeCosmeticModel:Destroy() end) end
    activeCosmeticModel, activeCosmeticHandle, activeCosmeticTool = nil, nil, nil
end
local function loadGLBReceiver()
    if GLBReceiver then return true end
    local ok, result = pcall(function()
        local source = game:HttpGet(RECEIVER_URL)
        local chunk = loadstring(source)
        if type(chunk) ~= "function" then error("Receiver compile failed") end
        return chunk()
    end)
    if ok and type(result) == "table" and type(result.Import) == "function" then
        GLBReceiver = result
        return true
    end
    return false, tostring(result)
end

local function findLocalFile(filename)
    local target = string.lower(filename)
    local seen, queue = {}, {""}
    local head, scanned = 1, 0
    while head <= #queue and scanned < 500 do
        local folder = queue[head]
        head = head + 1
        local ok, entries = pcall(listfiles, folder)
        if ok and type(entries) == "table" then
            for _, path in ipairs(entries) do
                scanned = scanned + 1
                if type(path) == "string" and not seen[path] then
                    seen[path] = true
                    local base = string.lower(path:match("[^/\\\\]+$") or path)
                    if base == target then return path end
                    if type(isfolder) == "function" then
                        local dirOK, isDir = pcall(isfolder, path)
                        if dirOK and isDir and #queue < 500 then
                            table.insert(queue, path)
                        end
                    end
                end
                if scanned >= 500 then break end
            end
        end
    end
    return nil
end

local function inspectLocalGLB(filename)
    if type(readfile) ~= "function" then
        return false, "Arceus X не предоставил readfile."
    end
    local path
    if type(isfile) == "function" then
        local ok, exists = pcall(isfile, filename)
        if ok and exists then path = filename end
    end
    if not path and type(listfiles) == "function" then
        path = findLocalFile(filename)
    end
    if not path then
        return false, "Не найдено: " .. filename .. ". Проверь, что GLB лежит в Workspace Arceus X (не только в GitHub/ZIP)."
    end
    local readOK, bytes = pcall(readfile, path)
    if not readOK or type(bytes) ~= "string" then
        return false, "Файл обнаружен, но не читается: " .. path
    end
    if #bytes < 12 or bytes:sub(1,4) ~= "glTF" then
        return false, "Файл обнаружен, но это не корректный GLB: " .. path
    end
    return true, "НАЙДЕН: " .. path .. " (" .. tostring(#bytes) .. " байт).", path
end
local ASSET_BASE_URL = "https://raw.githubusercontent.com/thisisabsolutecinemaa/wvisuals/main/"
local function installLocalGLBs(requestedNames)
    if type(writefile) ~= "function" then
        return false, "Установка недоступна: Arceus X не предоставляет writefile."
    end
    local installed, failed = 0, {}
    local names = requestedNames or MODEL_ORDER
    for _, name in ipairs(names) do
        local filename = MODEL_FILES[name]
        if filename then
        local url = ASSET_BASE_URL .. (MODEL_URLS[name] or filename)
        local ok, bytes = pcall(function()
            return game:HttpGet(url)
        end)
        if ok and type(bytes) == "string" and #bytes >= 12 and bytes:sub(1,4) == "glTF" then
            local writeOK = pcall(writefile, filename, bytes)
            if writeOK then
                installed = installed + 1
            else
                table.insert(failed, filename .. " (ошибка записи)")
            end
        else
            table.insert(failed, filename .. " (ошибка загрузки/проверки)")
        end
        else
            table.insert(failed, tostring(name) .. " (нет в MODEL_FILES)")
        end
    end
    local texturesInstalled = 0
    for filename, relativePath in pairs(TEXTURE_URLS) do
        local ok, bytes = pcall(function() return game:HttpGet(ASSET_BASE_URL .. relativePath) end)
        if ok and type(bytes) == "string" and #bytes > 8 then
            local writeOK = pcall(writefile, filename, bytes)
            if writeOK then texturesInstalled += 1 else table.insert(failed, filename .. " (ошибка записи текстуры)") end
        else
            table.insert(failed, filename .. " (ошибка загрузки текстуры)")
        end
    end
    if #failed == 0 then
        return true, "Установлено GLB: " .. tostring(installed) .. "/" .. tostring(#names) .. "; текстур: " .. tostring(texturesInstalled) .. "."
    end
    return installed > 0, "Установлено: " .. tostring(installed) .. "/" .. tostring(#names) .. ". Не удалось: " .. table.concat(failed, ", ")
end

local fogs = {
 {"Light",Color3.fromRGB(220,230,240),0.18,0.5},{"White",Color3.fromRGB(245,245,245),0.35,1},
 {"Grey",Color3.fromRGB(130,135,145),0.4,1.2},{"Blue",Color3.fromRGB(110,170,230),0.3,1},
 {"Deep Blue",Color3.fromRGB(35,65,120),0.45,1.5},{"Red",Color3.fromRGB(190,65,65),0.3,1},
 {"Orange",Color3.fromRGB(235,145,75),0.28,1},{"Yellow",Color3.fromRGB(230,210,120),0.25,0.8},
 {"Green",Color3.fromRGB(100,180,120),0.3,1},{"Purple",Color3.fromRGB(145,105,190),0.32,1},
 {"Pink",Color3.fromRGB(235,155,190),0.28,0.9},{"Teal",Color3.fromRGB(80,190,180),0.3,1},
 {"Forest",Color3.fromRGB(65,100,70),0.5,1.8},{"Desert",Color3.fromRGB(205,165,110),0.32,1.3},
 {"Arctic",Color3.fromRGB(195,225,245),0.4,1.5},{"Toxic",Color3.fromRGB(150,220,70),0.38,1.2},
 {"Ash",Color3.fromRGB(90,90,90),0.55,2},{"Misty",Color3.fromRGB(205,215,220),0.62,2.5},
 {"Night",Color3.fromRGB(35,45,75),0.42,1.7},{"Sunrise",Color3.fromRGB(255,185,135),0.25,0.8},
}
local function getEffect(className, name)
    local obj = Lighting:FindFirstChild(name)
    if not obj or not obj:IsA(className) then
        if obj then obj:Destroy() end
        obj = Instance.new(className)
        obj.Name = name
        obj.Parent = Lighting
    end
    return obj
end
local fog = getEffect("Atmosphere", "WVisuals_Atmosphere")
local rainbowConnection
local function stopRainbow()
    if rainbowConnection then rainbowConnection:Disconnect(); rainbowConnection = nil end
end
local function applyFog(p)
    stopRainbow()
    fog.Color, fog.Decay, fog.Density, fog.Haze, fog.Glare = p[2],p[2],p[3],p[4],0
end
local function rainbowFog()
    stopRainbow()
    fog.Density, fog.Haze = 0.35,1
    local hue = 0
    rainbowConnection = RunService.RenderStepped:Connect(function(dt)
        hue = (hue + dt * 0.12) % 1
        local color = Color3.fromHSV(hue,0.85,1)
        fog.Color, fog.Decay = color,color
    end)
end
local function resetEffects()
    stopRainbow()
    fog.Density, fog.Haze, fog.Glare = 0,0,0
end

local gui = Instance.new("ScreenGui")
gui.Name,gui.ResetOnSpawn,gui.ZIndexBehavior = GUI_NAME,false,Enum.ZIndexBehavior.Sibling
pcall(function() gui.Parent = game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = playerGui end
local main = Instance.new("Frame")
main.Name="Main"; main.Size=UDim2.fromOffset(260,315); main.Position=UDim2.new(0,8,0.5,-157)
main.BackgroundColor3=Color3.fromRGB(13,13,16); main.BorderSizePixel=0; main.Parent=gui
Instance.new("UICorner",main).CornerRadius=UDim.new(0,12)
local outline=Instance.new("UIStroke",main); outline.Color=Color3.fromRGB(62,62,72); outline.Thickness=1
local top=Instance.new("Frame"); top.Size=UDim2.new(1,0,0,38); top.BackgroundTransparency=1; top.Parent=main
local title=Instance.new("TextLabel"); title.Size=UDim2.new(1,-55,1,0); title.Position=UDim2.fromOffset(14,0); title.BackgroundTransparency=1
 title.Text="wvisuals v1"; title.TextColor3=Color3.new(1,1,1); title.Font=Enum.Font.GothamBold; title.TextSize=19; title.TextXAlignment=Enum.TextXAlignment.Left; title.Parent=top
local close=Instance.new("TextButton"); close.Size=UDim2.fromOffset(32,30); close.Position=UDim2.new(1,-40,0,8); close.Text="×"; close.TextSize=22; close.Font=Enum.Font.Gotham; close.TextColor3=Color3.new(1,1,1); close.BackgroundColor3=Color3.fromRGB(45,45,54); close.Parent=top; Instance.new("UICorner",close).CornerRadius=UDim.new(0,7)
close.MouseButton1Click:Connect(function() gui:Destroy(); stopRainbow() end)
-- Drag window on touch or mouse
local dragging, dragInput, dragStart, startPos = false, nil, nil, nil
top.InputBegan:Connect(function(input)
 if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
  dragging = true; dragInput = input; dragStart = input.Position; startPos = main.Position
 end
end)
UserInputService.InputChanged:Connect(function(input)
 if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
  local delta = input.Position - dragStart
  main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
 end
end)
UserInputService.InputEnded:Connect(function(input)
 if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
  dragging = false; dragInput = nil
 end
end)

local tabs=Instance.new("ScrollingFrame"); tabs.Size=UDim2.new(1,-16,0,30); tabs.Position=UDim2.fromOffset(8,40); tabs.BackgroundTransparency=1; tabs.BorderSizePixel=0; tabs.ScrollBarThickness=2; tabs.ScrollingDirection=Enum.ScrollingDirection.X; tabs.CanvasSize=UDim2.new(0,520,0,0); tabs.Parent=main
local tabLayout=Instance.new("UIListLayout",tabs); tabLayout.FillDirection=Enum.FillDirection.Horizontal; tabLayout.Padding=UDim.new(0,5)
local content=Instance.new("ScrollingFrame"); content.Size=UDim2.new(1,-16,1,-76); content.Position=UDim2.fromOffset(8,74); content.BackgroundColor3=Color3.fromRGB(21,21,26); content.BorderSizePixel=0; content.ScrollBarThickness=4; content.AutomaticCanvasSize=Enum.AutomaticSize.Y; content.CanvasSize=UDim2.new(); content.Parent=main
Instance.new("UICorner",content).CornerRadius=UDim.new(0,8)
local padding=Instance.new("UIPadding",content); padding.PaddingTop=UDim.new(0,8); padding.PaddingLeft=UDim.new(0,8); padding.PaddingRight=UDim.new(0,8); padding.PaddingBottom=UDim.new(0,8)
local layout=Instance.new("UIListLayout",content); layout.Padding=UDim.new(0,6); layout.SortOrder=Enum.SortOrder.LayoutOrder
local function clearContent() for _,v in ipairs(content:GetChildren()) do if v:IsA("TextButton") or v:IsA("TextLabel") then v:Destroy() end end end
local function addLabel(text)
 local l=Instance.new("TextLabel"); l.Size=UDim2.new(1,-4,0,30); l.BackgroundTransparency=1; l.Text=text; l.TextColor3=Color3.fromRGB(190,190,202); l.Font=Enum.Font.GothamBold; l.TextSize=12; l.TextXAlignment=Enum.TextXAlignment.Left; l.TextWrapped=true; l.Parent=content; return l
end
local function addButton(text,callback,sub)
 local b=Instance.new("TextButton"); b.Size=UDim2.new(1,-4,0,38); b.BackgroundColor3=Color3.fromRGB(36,36,44); b.BorderSizePixel=0; b.Text=text; b.TextColor3=Color3.fromRGB(245,245,248); b.Font=Enum.Font.Gotham; b.TextSize=13; b.TextXAlignment=Enum.TextXAlignment.Left; b.AutoButtonColor=true; b.Parent=content
 local p=Instance.new("UIPadding",b); p.PaddingLeft=UDim.new(0,11); Instance.new("UICorner",b).CornerRadius=UDim.new(0,7)
 if sub then local s=Instance.new("TextLabel"); s.Size=UDim2.new(0,130,1,0); s.Position=UDim2.new(1,-136,0,0); s.BackgroundTransparency=1; s.Text=sub; s.TextColor3=Color3.fromRGB(145,145,158); s.Font=Enum.Font.Gotham; s.TextSize=10; s.TextXAlignment=Enum.TextXAlignment.Right; s.Parent=b end
 b.MouseButton1Click:Connect(callback); return b
end

-- Character replacement controls operate on the imported object, not Humanoid movement or scale.
local activeCharacterModel
local function liveCharacter()
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not character or not humanoid or not root then
        addLabel("Character / Humanoid ещё не загружен.")
        return nil
    end
    return character, humanoid, root
end


local handImportJob
local function importGLBToHand(name)
    if handImportJob and not handImportJob.done then addLabel("Другая задача GLB ещё выполняется."); return end
    local character = player.Character
    local hand = character and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
    if not hand or not hand:IsA("BasePart") then addLabel("Правая рука Humanoid не найдена."); return end
    local loaded, err = loadGLBReceiver()
    if not loaded then addLabel("Receiver error: "..tostring(err)); return end
    local found, message, path = inspectLocalGLB(MODEL_FILES[name])
    if not found then
        local installed, installMessage = installLocalGLBs({name})
        if not installed then addLabel(tostring(message).." | "..tostring(installMessage)); return end
        found, message, path = inspectLocalGLB(MODEL_FILES[name])
    end
    if not found or not path then addLabel(message or "GLB file not found."); return end
    local status = addLabel(name.." • подготовка импорта…")
    handImportJob = GLBReceiver.ImportAsync(path, hand,
        CFrame.new(0,-0.25,-0.15), false, nil,
        function(phase, current, total, messageText)
            if status and status.Parent then status.Text = name.." • "..tostring(phase).." • "..tostring(messageText) end
        end,
        function(ok, model, triangles, parts, hasImageTextures, textureAssetsLoaded, phase)
            if not status or not status.Parent then return end
            if ok and model then
                status.Text = name.." • готово: "..tostring(triangles).." треугольников / "..tostring(parts).." частей"
                if hasImageTextures and (textureAssetsLoaded or 0) == 0 then addLabel("Текстура найдена, но custom asset не зарегистрирован.")
                elseif not hasImageTextures then addLabel("В GLB нет base-color текстуры.")
                else addLabel("Материалы и текстуры применены на клиенте: "..tostring(textureAssetsLoaded)) end
            else
                status.Text = name.." • ошибка: "..tostring(model)
            end
            handImportJob = nil
        end
    )
end

local hiddenCharacterParts = {}
local hiddenHumanoidDisplayType
local hiddenDescendantConnection
local function hideOneCharacterItem(instance)
    if activeCharacterModel and instance:IsDescendantOf(activeCharacterModel) then return end
    if instance:IsA("BasePart") then
        if not hiddenCharacterParts[instance] then
            hiddenCharacterParts[instance] = {property = "LocalTransparencyModifier", value = instance.LocalTransparencyModifier}
        end
        instance.LocalTransparencyModifier = 1
    elseif instance:IsA("Decal") or instance:IsA("Texture") then
        if not hiddenCharacterParts[instance] then
            hiddenCharacterParts[instance] = {property = "Transparency", value = instance.Transparency}
        end
        instance.Transparency = 1
    end
end
local function hideCharacterLook(character, humanoid)
    table.clear(hiddenCharacterParts)
    if hiddenDescendantConnection then hiddenDescendantConnection:Disconnect(); hiddenDescendantConnection = nil end
    for _, descendant in ipairs(character:GetDescendants()) do hideOneCharacterItem(descendant) end
    hiddenDescendantConnection = character.DescendantAdded:Connect(function(descendant)
        task.defer(function()
            if character.Parent and descendant.Parent then hideOneCharacterItem(descendant) end
        end)
    end)
    if humanoid then
        hiddenHumanoidDisplayType = humanoid.DisplayDistanceType
        humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
    end
end
local function restoreCharacterLook()
    if hiddenDescendantConnection then hiddenDescendantConnection:Disconnect(); hiddenDescendantConnection = nil end
    for instance, saved in pairs(hiddenCharacterParts) do
        if instance and instance.Parent then
            pcall(function() instance[saved.property] = saved.value end)
        end
    end
    table.clear(hiddenCharacterParts)
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if humanoid and hiddenHumanoidDisplayType then
        pcall(function() humanoid.DisplayDistanceType = hiddenHumanoidDisplayType end)
    end
    hiddenHumanoidDisplayType = nil
end

local function clearCharacterReplacement()
    restoreCharacterLook()
    if activeCharacterModel then pcall(function() activeCharacterModel:Destroy() end) end
    activeCharacterModel = nil
end

local characterImportJob
local function replaceCharacterWithGLB(name)
    if characterImportJob and not characterImportJob.done then addLabel("Другая задача GLB ещё выполняется."); return end
    local character, humanoid, root = liveCharacter()
    if not character then return end
    local loaded, err = loadGLBReceiver()
    if not loaded then addLabel("Receiver error: "..tostring(err)); return end
    local found, message, path = inspectLocalGLB(MODEL_FILES[name])
    if not found then
        local installed, installMessage = installLocalGLBs({name})
        if not installed then addLabel(tostring(message).." | "..tostring(installMessage)); return end
        found, message, path = inspectLocalGLB(MODEL_FILES[name])
    end
    if not found or not path then addLabel(message or "GLB file not found."); return end

    local modelOffset = CFrame.new()
    local status = addLabel(name.." • очередь обработки GLB…")
    characterImportJob = GLBReceiver.ImportAsync(path, root, modelOffset, false, 5.5,
        function(phase, current, total, messageText)
            if status and status.Parent then
                status.Text = name.." • "..tostring(phase).." • "..tostring(messageText)
            end
        end,
        function(ok, model, triangles, parts, hasImageTextures, textureAssetsLoaded, phase)
            if not status or not status.Parent then
                if model and typeof(model) == "Instance" then model:Destroy() end
                characterImportJob = nil
                return
            end
            if not ok or not model then
                status.Text = name.." • ошибка: "..tostring(model)
                characterImportJob = nil
                return
            end
            if player.Character ~= character or not root.Parent then
                model:Destroy()
                status.Text = name.." • персонаж изменился, импорт отменён."
                characterImportJob = nil
                return
            end
            clearCharacterReplacement()
            activeCharacterModel = model
            hideCharacterLook(character, humanoid)
            status.Text = name.." • готово: "..tostring(triangles).." треугольников / "..tostring(parts).." частей"
            addLabel("Объект обработан и отправлен в клиентскую визуальную сцену. Анимация GLB не переносится.")
            if hasImageTextures and (textureAssetsLoaded or 0) == 0 then
                addLabel("Изображения найдены, но executor не зарегистрировал texture asset.")
            elseif hasImageTextures then
                addLabel("Текстуры назначены: "..tostring(textureAssetsLoaded).." материалов.")
            else
                addLabel("В GLB нет base-color изображений.")
            end
            characterImportJob = nil
        end
    )
end

local function setThirdPerson()
    local _, humanoid = liveCharacter()
    if not humanoid then return end
    player.CameraMode = Enum.CameraMode.Classic
    player.CameraMinZoomDistance = 8
    player.CameraMaxZoomDistance = 18
    local camera = workspace.CurrentCamera
    if camera then camera.CameraType = Enum.CameraType.Custom; camera.CameraSubject = humanoid; camera.FieldOfView = 70 end
    addLabel("Вид от третьего лица включён. Дистанция камеры: 8–18.")
end

local function resetCamera()
    local _, humanoid = liveCharacter()
    player.CameraMode = Enum.CameraMode.Classic
    player.CameraMinZoomDistance = 0.5
    player.CameraMaxZoomDistance = 128
    local camera = workspace.CurrentCamera
    if camera then camera.CameraType = Enum.CameraType.Custom; camera.CameraSubject = humanoid end
    addLabel("Стандартная камера восстановлена.")
end

local function show(tab)
 clearContent()
 if tab=="Fog" then
  addLabel("FOG • 20 PRESETS + RAINBOW")
  for _,p in ipairs(fogs) do addButton(p[1],function() applyFog(p) end,"APPLY") end
  addButton("Rainbow Fog",rainbowFog,"ANIMATED")
  addButton("Reset Fog",resetEffects,"RESET")
 elseif tab=="Character" then
  addLabel("LOCAL CHARACTER • GLB REPLACEMENT")
  addLabel("CHARACTER / OBJECT GLB • AUTO DISCOVERY")
  for _,modelName in ipairs(CHARACTER_MODEL_ORDER) do
   addButton("Replace character • "..modelName,function()
    replaceCharacterWithGLB(modelName)
   end,"GLB")
  end
  addButton("Install character models",function()
   local ok, message = installLocalGLBs(CHARACTER_MODEL_ORDER)
   addLabel(message)
  end,"DOWNLOAD")
  addButton("Cancel GLB processing",function()
   if characterImportJob and characterImportJob:Cancel() then addLabel("Отмена импорта персонажа запрошена.") else addLabel("Нет активной задачи персонажа.") end
  end,"CANCEL")
  addButton("Restore my original character",function()
   if characterImportJob and not characterImportJob.done then characterImportJob:Cancel() end
   clearCharacterReplacement()
   addLabel("Оригинальный внешний вид персонажа восстановлен.")
  end,"RESTORE")
  addLabel("Модель следует за поворотом HumanoidRootPart автоматически; ручного поворота нет.")
  addLabel("После установки GLB исходные части тела, лицо и аксессуары скрываются локально.")
 elseif tab=="Models Weapon" then
  addLabel("GLB WEAPON • LOCAL COSMETIC")
  addButton("Attach AWP vertically",function() importGLBToHand("AWP") end,"GLB")
  addButton("Attach AK-47 vertically",function() importGLBToHand("AK-47") end,"GLB")
  addButton("Cancel weapon GLB processing",function()
   if handImportJob and handImportJob:Cancel() then addLabel("Отмена импорта оружия запрошена.") else addLabel("Нет активной задачи оружия.") end
  end,"CANCEL")
  addLabel("WEAPON LIBRARY • LOCAL COSMETIC SKIN")
  addButton("CHECK EQUIPPED WEAPON",function()
   local tool, handle, reason = findEquippedTool()
   if tool then addLabel("Recognized firearm: "..tool.Name.." • Handle OK.")
   else addLabel(reason or "No recognizable firearm equipped.") end
  end,"SCAN")
  addButton("Restore original weapon look",function()
   clearCosmeticReplacement()
   addLabel("Подмена удалена; оригинальное оружие восстановлено.")
  end,"RESTORE")
  addButton("Install all GLB files",function()
   local ok, message = installLocalGLBs()
   addLabel(message)
  end,"DOWNLOAD ALL")
  for _,name in ipairs(WEAPON_MODEL_ORDER) do
   local filename = MODEL_FILES[name]
   addButton("COSMETIC REPLACE • "..name,function()
    if handImportJob and not handImportJob.done then addLabel("Другая задача GLB ещё выполняется."); return end
    local tool, handle, reason = findEquippedTool()
    if not tool or not handle then addLabel(reason or "Equip a recognized firearm first."); return end
    local loaded, loadErr = loadGLBReceiver()
    if not loaded then addLabel("Receiver error: "..tostring(loadErr)); return end
    local found, message, actualPath = inspectLocalGLB(filename)
    if not found then
     local installed, installMessage = installLocalGLBs({name})
     if not installed then addLabel(tostring(message).." | "..tostring(installMessage)); return end
     found, message, actualPath = inspectLocalGLB(filename)
    end
    if not found or not actualPath then addLabel(message or "GLB file path not resolved"); return end
    local status = addLabel(name.." • запуск клиентской обработки…")
    handImportJob = GLBReceiver.ImportAsync(actualPath, handle, CFrame.new(), false, nil,
     function(phase, current, total, messageText)
      if status and status.Parent then status.Text = name.." • "..tostring(phase).." • "..tostring(messageText) end
     end,
     function(ok, model, triangles, parts, hasImageTextures, textureAssetsLoaded)
      if not status or not status.Parent then if model and typeof(model)=="Instance" then model:Destroy() end; handImportJob=nil; return end
      if ok and model then
       clearCosmeticReplacement()
       activeCosmeticModel, activeCosmeticHandle = model, handle
       status.Text = name.." • готово: "..tostring(triangles).." треугольников / "..tostring(parts).." частей"
       addLabel("Модель отправлена в локальную визуальную сцену. Урон и хитбоксы не меняются.")
       if hasImageTextures and (textureAssetsLoaded or 0)>0 then addLabel("Текстурные файлы зарегистрированы: "..tostring(textureAssetsLoaded))
       elseif hasImageTextures then addLabel("Текстура найдена, но executor не зарегистрировал custom asset.")
       else addLabel("В GLB нет base-color текстуры.") end
      else
       status.Text = name.." • ошибка: "..tostring(model)
      end
      handImportJob=nil
     end
    )
   end,"LOCAL ONLY")
  end
 elseif tab=="Other" then
  addLabel("CAMERA • VIEW")
  addButton("Enable third-person view",setThirdPerson,"8–18 STUDS")
  addButton("Restore default camera",resetCamera,"RESET")
 end
end
local tabNames={"Fog","Character","Models Weapon","Other"}
for _,name in ipairs(tabNames) do
 local b=Instance.new("TextButton"); b.Size=UDim2.fromOffset(name=="Models Weapon" and 112 or (name=="Character" and 82 or 75),30); b.BackgroundColor3=Color3.fromRGB(42,42,52); b.BorderSizePixel=0; b.Text=name; b.TextColor3=Color3.new(1,1,1); b.Font=Enum.Font.Gotham; b.TextSize=11; b.Parent=tabs; Instance.new("UICorner",b).CornerRadius=UDim.new(0,6); b.MouseButton1Click:Connect(function() show(name) end)
end
-- Receiver is prepared once; GLB files download only when the user imports one.
task.spawn(function()
    local catalogueOK, catalogueMessage = refreshRepoModels()
    if not catalogueOK then warn("[wvisuals] GLB catalogue unavailable: " .. tostring(catalogueMessage)) end
    local ok, err = loadGLBReceiver()
    if not ok then warn("[wvisuals] GLB receiver unavailable: " .. tostring(err)) end
end)
show("Character")
