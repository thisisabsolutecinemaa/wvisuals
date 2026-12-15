-- wvisuals v1 | Arceus X Neo | client-side visual menu
-- Standalone: no Roblox Studio folders, ModuleScripts, or ReplicatedStorage setup.
-- GLB receiver is loaded automatically by this menu. Local import requires executor/API support.

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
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

-- Local GLB assets are downloaded automatically; receiver API is fetched once by the menu.
local MODEL_FILES = {
    ["Tung Tung Sahur"] = "tung_tung_tung_sahur.glb",
    ["ОЗК / Hazmat"] = "worker-in-hazmat-suit.glb",
    ["AWP"] = "csgo_awp.glb",
    ["AK-47"] = "ak47.glb",
}
local MODEL_IDS = {
    ["Tung Tung Sahur"] = nil,
    ["ОЗК / Hazmat"] = nil,
    ["AWP"] = nil,
    ["AK-47"] = nil,
}
local RECEIVER_URL = "https://raw.githubusercontent.com/thisisabsolutecinemaa/wvisuals/main/wvisuals-model-receiver.lua"
local GLBReceiver
local activeCosmeticModel, activeCosmeticHandle
local WEAPON_HINTS = {"awp","ak","gun","rifle","weapon","pistol","shotgun","sniper","smg","m4","glock","deagle","revolver","kar98","mosin","scar","aug","mp5","vector"}
local NON_WEAPON_HINTS = {"lantern","flashlight","torch","lamp","medkit","bandage","food","toolbox","radio"}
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
local selectedColorPalette = 1024
local function clearCosmeticReplacement()
    if activeCosmeticHandle then pcall(function() activeCosmeticHandle.LocalTransparencyModifier = 0 end) end
    if activeCosmeticModel then pcall(function() activeCosmeticModel:Destroy() end) end
    activeCosmeticModel, activeCosmeticHandle = nil, nil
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
local function installLocalGLBs()
    if type(writefile) ~= "function" then
        return false, "Установка недоступна: Arceus X не предоставляет writefile."
    end
    local installed, failed = 0, {}
    for name, filename in pairs(MODEL_FILES) do
        local url = ASSET_BASE_URL .. filename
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
    end
    if #failed == 0 then
        return true, "Установлено GLB-файлов: " .. tostring(installed) .. ". Они сохранены в файловой папке executor."
    end
    return installed > 0, "Установлено: " .. tostring(installed) .. "/4. Не удалось: " .. table.concat(failed, ", ")
end

local function spawnRobloxAsset(name, assetId)
    if not assetId then return false, "Для " .. name .. " не задан Roblox Asset ID." end
    local ok, objects = pcall(function()
        return game:GetObjects("rbxassetid://" .. tostring(assetId))
    end)
    if not ok or type(objects) ~= "table" or not objects[1] then
        return false, "Roblox не разрешил загрузить Asset ID " .. tostring(assetId) .. "."
    end
    local model = objects[1]
    model.Parent = workspace
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if root and model:IsA("Model") then
        pcall(function() model:PivotTo(root.CFrame * CFrame.new(4,0,-5)) end)
    elseif root and model:IsA("BasePart") then
        model.CFrame = root.CFrame * CFrame.new(4,0,-5)
    end
    return true, name .. " добавлен локально из Roblox Asset."
end

local shaders = {
 {"Clean",0,0.05,0.04,0.04,Color3.new(1,1,1)}, {"Cinematic",-0.02,0.18,-0.08,0.18,Color3.new(1,1,1)},
 {"Vibrant",0.02,0.12,0.35,0.12,Color3.new(1,1,1)}, {"Soft",0.04,-0.08,0.08,0.16,Color3.new(1,1,1)},
 {"Cold",-0.02,0.12,-0.12,0.06,Color3.fromRGB(205,225,255)}, {"Warm",0,0.08,0.12,0.08,Color3.fromRGB(255,226,190)},
 {"Noir",-0.04,0.3,-1,0.05,Color3.new(1,1,1)}, {"Retro",-0.02,0.16,-0.2,0.08,Color3.fromRGB(255,235,205)},
 {"Dream",0.05,-0.12,0.18,0.3,Color3.new(1,1,1)}, {"Sharp",-0.03,0.28,0.08,0,Color3.new(1,1,1)},
 {"Pastel",0.06,-0.15,-0.18,0.16,Color3.new(1,1,1)}, {"Emerald",-0.02,0.12,0.2,0.08,Color3.fromRGB(205,255,220)},
 {"Sunset",-0.03,0.2,0.25,0.12,Color3.fromRGB(255,205,165)}, {"Moonlight",-0.05,0.22,-0.25,0.04,Color3.fromRGB(190,205,255)},
 {"Film",-0.02,0.14,-0.1,0.06,Color3.new(1,1,1)}, {"Bright",0.08,0.05,0.1,0.1,Color3.new(1,1,1)},
 {"Muted",-0.03,0.05,-0.4,0,Color3.new(1,1,1)}, {"Candy",0.03,0.16,0.5,0.18,Color3.new(1,1,1)},
 {"Steel",-0.05,0.25,-0.35,0.02,Color3.fromRGB(215,225,235)}, {"Golden",0,0.15,0.2,0.1,Color3.fromRGB(255,240,190)},
}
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
local corrections = {
 {"Neutral",0,0,0,Color3.new(1,1,1)}, {"Warm",0.03,0.08,0.12,Color3.fromRGB(255,225,195)},
 {"Cold",0,0.12,-0.08,Color3.fromRGB(205,225,255)}, {"Vivid",0.02,0.18,0.35,Color3.new(1,1,1)},
 {"Desaturated",-0.02,0.1,-0.65,Color3.new(1,1,1)},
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
local shaderCC = getEffect("ColorCorrectionEffect", "WVisuals_ShaderCC")
local bloom = getEffect("BloomEffect", "WVisuals_Bloom")
local fog = getEffect("Atmosphere", "WVisuals_Atmosphere")
local cc = getEffect("ColorCorrectionEffect", "WVisuals_CC")
local rainbowConnection
local function stopRainbow()
    if rainbowConnection then rainbowConnection:Disconnect(); rainbowConnection = nil end
end
local function applyShader(p)
    stopRainbow()
    shaderCC.Brightness, shaderCC.Contrast, shaderCC.Saturation, shaderCC.TintColor = p[2],p[3],p[4],p[6]
    bloom.Intensity, bloom.Size, bloom.Threshold = p[5],24,1
    shaderCC.Enabled, bloom.Enabled = true,true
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
local function applyCC(p)
    stopRainbow()
    cc.Brightness,cc.Contrast,cc.Saturation,cc.TintColor = p[2],p[3],p[4],p[5]
    cc.Enabled = true
end
local function resetEffects()
    stopRainbow()
    shaderCC.Enabled,bloom.Enabled,cc.Enabled = false,false,false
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

-- Character Lab: all transforms/animations operate on a local preview clone.
local previewModel, previewHumanoid, previewAnimator, previewTrack, previewWeapon
local previewOffset = Vector3.new(0,0,-7)
local previewRotation = Vector3.new(0,0,0)
local previewScale = 1
local previewAnimationId = ""

local function removeCharacterPreview()
    if previewTrack then pcall(function() previewTrack:Stop() end); previewTrack = nil end
    if previewModel then pcall(function() previewModel:Destroy() end); previewModel = nil end
    previewHumanoid, previewAnimator, previewWeapon = nil, nil, nil
end

local function updateCharacterPreview()
    if not previewModel then return end
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local rotation = CFrame.Angles(math.rad(previewRotation.X), math.rad(previewRotation.Y), math.rad(previewRotation.Z))
    previewModel:PivotTo(root.CFrame * CFrame.new(previewOffset) * rotation)
end

local function createCharacterPreview()
    removeCharacterPreview()
    local character = player.Character
    if not character then addLabel("Character ещё не загружен."); return end
    local oldArchivable = character.Archivable
    character.Archivable = true
    local ok, clone = pcall(function() return character:Clone() end)
    character.Archivable = oldArchivable
    if not ok or not clone then addLabel("Не удалось создать локальную копию."); return end
    for _, object in ipairs(clone:GetDescendants()) do
        if object:IsA("Script") or object:IsA("LocalScript") then
            object:Destroy()
        elseif object:IsA("BasePart") then
            object.CanCollide = false
            object.CanTouch = false
            object.CanQuery = false
            object.Massless = true
        end
    end
    local humanoid = clone:FindFirstChildOfClass("Humanoid")
    local root = clone:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root then
        clone:Destroy()
        addLabel("Для Preview нужны Humanoid и HumanoidRootPart.")
        return
    end
    root.Anchored = true
    clone.Name = "WVisuals_CharacterPreview"
    clone.Parent = workspace
    previewModel, previewHumanoid = clone, humanoid
    previewAnimator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)
    previewOffset, previewRotation, previewScale = Vector3.new(0,0,-7), Vector3.new(0,0,0), 1
    pcall(function() clone:ScaleTo(previewScale) end)
    updateCharacterPreview()
    addLabel("Preview создан. Оригинальный персонаж не изменяется.")
end

local function moveCharacterPreview(axis, amount)
    if not previewModel then addLabel("Сначала создай Preview."); return end
    local delta = Vector3.new(axis == "X" and amount or 0, axis == "Y" and amount or 0, axis == "Z" and amount or 0)
    previewOffset = previewOffset + delta
    updateCharacterPreview()
end

local function rotateCharacterPreview(axis, amount)
    if not previewModel then addLabel("Сначала создай Preview."); return end
    previewRotation = previewRotation + Vector3.new(axis == "X" and amount or 0, axis == "Y" and amount or 0, axis == "Z" and amount or 0)
    updateCharacterPreview()
end

local function scaleCharacterPreview(amount)
    if not previewModel then addLabel("Сначала создай Preview."); return end
    previewScale = math.clamp(previewScale + amount, 0.5, 2.5)
    local ok = pcall(function() previewModel:ScaleTo(previewScale) end)
    if ok then updateCharacterPreview(); addLabel("Preview scale: " .. string.format("%.2f", previewScale))
    else addLabel("Эта модель не поддерживает ScaleTo.") end
end

local function playCharacterPreviewAnimation()
    if not previewAnimator then addLabel("Сначала создай Preview."); return end
    local id = tostring(previewAnimationId):gsub("[^0-9]", "")
    if id == "" then addLabel("Введи числовой Animation ID."); return end
    if previewTrack then pcall(function() previewTrack:Stop() end); previewTrack = nil end
    local animation = Instance.new("Animation")
    animation.AnimationId = "rbxassetid://" .. id
    local ok, track = pcall(function() return previewAnimator:LoadAnimation(animation) end)
    if ok and track then
        previewTrack = track
        track.Looped = true
        track:Play()
        addLabel("Анимация запущена на локальном Preview.")
    else
        addLabel("Не удалось загрузить анимацию. Проверь ID и права доступа.")
    end
end

local function attachVerticalPreviewWeapon(name)
    if not previewModel then addLabel("Сначала создай Character Preview."); return end
    local assetId = MODEL_IDS[name]
    if not assetId then addLabel(name .. ": укажи Roblox Model Asset ID в MODEL_IDS."); return end
    local hand = previewModel:FindFirstChild("RightHand", true) or previewModel:FindFirstChild("Right Arm", true)
    if not hand or not hand:IsA("BasePart") then addLabel("Правая рука не найдена (R6/R15)."); return end
    local ok, objects = pcall(function()
        return game:GetObjects("rbxassetid://" .. tostring(assetId))
    end)
    if not ok or type(objects) ~= "table" or not objects[1] then
        addLabel("Roblox не разрешил загрузить Model Asset.")
        return
    end
    if previewWeapon then pcall(function() previewWeapon:Destroy() end); previewWeapon = nil end
    local weapon = objects[1]
    weapon.Parent = previewModel
    local parts = {}
    if weapon:IsA("BasePart") then table.insert(parts, weapon) end
    for _, object in ipairs(weapon:GetDescendants()) do
        if object:IsA("BasePart") then table.insert(parts, object) end
    end
    if #parts == 0 then weapon:Destroy(); addLabel("В модели оружия нет BasePart."); return end
    local primary = weapon:IsA("Model") and (weapon.PrimaryPart or parts[1]) or parts[1]
    if weapon:IsA("Model") then weapon.PrimaryPart = primary end
    for _, part in ipairs(parts) do
        part.Anchored = false
        part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
        part.Massless = true
    end
    for _, object in ipairs(weapon:GetDescendants()) do
        if object:IsA("Script") or object:IsA("LocalScript") then object:Destroy() end
    end
    local verticalGrip = CFrame.new(0, -0.25, -0.15) * CFrame.Angles(math.rad(90), 0, math.rad(90))
    if weapon:IsA("Model") then weapon:PivotTo(hand.CFrame * verticalGrip)
    else primary.CFrame = hand.CFrame * verticalGrip end
    for _, part in ipairs(parts) do
        if part ~= primary then
            local inner = Instance.new("WeldConstraint")
            inner.Part0, inner.Part1, inner.Parent = primary, part, primary
        end
    end
    local weld = Instance.new("WeldConstraint")
    weld.Part0, weld.Part1, weld.Parent = hand, primary, primary
    previewWeapon = weapon
    addLabel(name .. " закреплено вертикально на правой руке Preview.")
end

local function show(tab)
 clearContent()
 if tab=="Shaders" then
  addLabel("SHADERS  •  20 VISUAL PRESETS")
  for _,p in ipairs(shaders) do addButton(p[1],function() applyShader(p) end,"APPLY") end
 elseif tab=="Fog" then
  addLabel("FOG  •  20 PRESETS + RAINBOW")
  for _,p in ipairs(fogs) do addButton(p[1],function() applyFog(p) end,"APPLY") end
  addButton("Rainbow Fog",rainbowFog,"ANIMATED")
 elseif tab=="CC" then
  addLabel("COLOR CORRECTION  •  5 PRESETS")
  for _,p in ipairs(corrections) do addButton(p[1],function() applyCC(p) end,"APPLY") end
 elseif tab=="Character" then
  addLabel("CHARACTER LAB • LOCAL HUMANOID PREVIEW")
  addButton("Create / refresh Preview",createCharacterPreview,"CLONE")
  addButton("Remove Preview",removeCharacterPreview,"CLEAR")
  addLabel("MOVE FULL HUMANOID • X / Y / Z")
  for _,axis in ipairs({"X","Y","Z"}) do
   addButton("Move "..axis.." +0.5",function() moveCharacterPreview(axis,0.5) end,"+")
   addButton("Move "..axis.." -0.5",function() moveCharacterPreview(axis,-0.5) end,"-")
  end
  addLabel("ROTATE FULL HUMANOID • X / Y / Z")
  for _,axis in ipairs({"X","Y","Z"}) do
   addButton("Rotate "..axis.." +15°",function() rotateCharacterPreview(axis,15) end,"+")
   addButton("Rotate "..axis.." -15°",function() rotateCharacterPreview(axis,-15) end,"-")
  end
  addLabel("SCALE")
  addButton("Scale +0.1",function() scaleCharacterPreview(0.1) end,"+")
  addButton("Scale -0.1",function() scaleCharacterPreview(-0.1) end,"-")
  addLabel("ANIMATION • R6 / R15 (ASSET COMPATIBILITY REQUIRED)")
  local animationBox = Instance.new("TextBox")
  animationBox.Size = UDim2.new(1,-4,0,36)
  animationBox.BackgroundColor3 = Color3.fromRGB(30,30,37)
  animationBox.TextColor3 = Color3.new(1,1,1)
  animationBox.PlaceholderText = "Animation ID (digits only)"
  animationBox.Text = previewAnimationId
  animationBox.ClearTextOnFocus = false
  animationBox.Font = Enum.Font.Gotham
  animationBox.TextSize = 13
  animationBox.Parent = content
  animationBox.FocusLost:Connect(function() previewAnimationId = animationBox.Text:gsub("[^0-9]","") end)
  addButton("Play / loop animation",playCharacterPreviewAnimation,"PLAY")
  addButton("Stop animation",function()
   if previewTrack then pcall(function() previewTrack:Stop() end); previewTrack=nil end
  end,"STOP")
  addLabel("Ниже сохранены прежние функции GLB-библиотеки.")
  addLabel("CHARACTER LIBRARY • GLB → STATIC OBJECT")
  addButton("Install all GLB files",function()
   local ok, message = installLocalGLBs()
   addLabel(message)
  end,"DOWNLOAD 4 FILES")
  for _,name in ipairs({"Tung Tung Sahur","ОЗК / Hazmat"}) do
   local filename = MODEL_FILES[name]
   addButton("IMPORT  •  "..name,function()
    local loaded, loadErr = loadGLBReceiver()
    if not loaded then addLabel("Receiver error: "..tostring(loadErr)); return end
    local ok, imported, model, triangles, parts = pcall(function()
      local found, message, actualPath = inspectLocalGLB(filename)
      if not found then
        local installed, installMessage = installLocalGLBs()
        if not installed then error(tostring(message) .. " | " .. tostring(installMessage)) end
        found, message, actualPath = inspectLocalGLB(filename)
      end
      if not found or not actualPath then error(message or "GLB file path not resolved") end
      return GLBReceiver.Import(actualPath)
    end)
    if ok and imported and model then addLabel("Imported "..name..": "..tostring(triangles).." triangles / "..tostring(parts).." MeshPart(s).")
    else addLabel("GLB import failed: "..tostring(ok and model or imported)) end
   end,"LOCAL GLB")
  end
 elseif tab=="Models Weapon" then
  addLabel("PREVIEW WEAPON • VERTICAL RIGHT-HAND GRIP")
  addButton("Attach AWP vertically",function() attachVerticalPreviewWeapon("AWP") end,"PREVIEW")
  addButton("Attach AK-47 vertically",function() attachVerticalPreviewWeapon("AK-47") end,"PREVIEW")
  addLabel("WEAPON LIBRARY • LOCAL COSMETIC SKIN")
  addButton("CHECK EQUIPPED WEAPON",function()
   local tool, handle, reason = findEquippedTool()
   if tool then addLabel("Recognized firearm: "..tool.Name.." • Handle OK.")
   else addLabel(reason or "No recognized firearm equipped.") end
  end,"SCAN")
  addButton("Restore original weapon look",function()
   clearCosmeticReplacement()
   addLabel("Local cosmetic model removed; original Handle visibility restored.")
  end,"RESTORE")
  addLabel("COLOR PALETTE • " .. tostring(selectedColorPalette) .. " COLORS")
  for _,palette in ipairs({256,512,1024,2048}) do
   addButton("Set color palette: " .. tostring(palette),function()
    selectedColorPalette = palette
    local loaded, loadErr = loadGLBReceiver()
    if not loaded then addLabel("Receiver error: " .. tostring(loadErr)); return end
    local ok, value = GLBReceiver.SetColorPaletteSize(palette)
    if ok then addLabel("Palette set to " .. tostring(value) .. " colors. Applies on next import.")
    else addLabel(tostring(value)) end
   end, palette == selectedColorPalette and "SELECTED" or "PALETTE")
  end
  addButton("Install all GLB files",function()
   local ok, message = installLocalGLBs()
   addLabel(message)
  end,"DOWNLOAD 4 FILES")
  for _,name in ipairs({"AWP","AK-47"}) do
   local filename = MODEL_FILES[name]
   addButton("COSMETIC REPLACE • "..name,function()
    local tool, handle, reason = findEquippedTool()
    if not tool or not handle then addLabel(reason or "Equip a recognized firearm first."); return end
    local loaded, loadErr = loadGLBReceiver()
    if not loaded then addLabel("Receiver error: "..tostring(loadErr)); return end
    local found, message, actualPath = inspectLocalGLB(filename)
    if not found then
     local installed, installMessage = installLocalGLBs()
     if not installed then addLabel(tostring(message).." | "..tostring(installMessage)); return end
     found, message, actualPath = inspectLocalGLB(filename)
    end
    if not found or not actualPath then addLabel(message or "GLB file path not resolved"); return end
    local paletteOK, paletteError = GLBReceiver.SetColorPaletteSize(selectedColorPalette)
    if not paletteOK then addLabel(tostring(paletteError)); return end
    local ok, imported, model, triangles, parts, hasImageTextures = pcall(function()
     return GLBReceiver.Import(actualPath, handle)
    end)
    if ok and imported and model then
     clearCosmeticReplacement()
     activeCosmeticModel, activeCosmeticHandle = model, handle
     addLabel(name.." cosmetic preview attached to "..tool.Name..". Damage and hitboxes unchanged.")
     if hasImageTextures then addLabel("Embedded PNG/JPG texture detected: importer attempts local image + UV mapping. If the executor blocks custom assets, only material/vertex colors remain.") end
    else
     addLabel("Cosmetic attach failed: "..tostring(ok and model or imported)..". Previous cosmetic was kept.")
    end
   end,"LOCAL ONLY")
  end
 end
 addButton("Reset visual effects",resetEffects,"RESET")
end
local tabNames={"Shaders","Fog","CC","Character","Models Weapon"}
for _,name in ipairs(tabNames) do
 local b=Instance.new("TextButton"); b.Size=UDim2.fromOffset(name=="Models Weapon" and 112 or 75,30); b.BackgroundColor3=Color3.fromRGB(42,42,52); b.BorderSizePixel=0; b.Text=name; b.TextColor3=Color3.new(1,1,1); b.Font=Enum.Font.Gotham; b.TextSize=11; b.Parent=tabs; Instance.new("UICorner",b).CornerRadius=UDim.new(0,6); b.MouseButton1Click:Connect(function() show(name) end)
end
-- Receiver is prepared once; GLB files download only when the user imports one.
task.spawn(function()
    local ok, err = loadGLBReceiver()
    if not ok then warn("[wvisuals] GLB receiver unavailable: " .. tostring(err)) end
end)
show("Shaders")
