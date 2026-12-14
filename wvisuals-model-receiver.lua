-- wvisuals v1 | Roblox model receiver / scaler | Arceus X Neo
-- Receives a Roblox-uploaded asset ID, scales it to fit the local character bounds,
-- then places it in Workspace near the player. This does NOT parse local GLB files.

local Players = game:GetService("Players")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local GUI_NAME = "WVisualsModelReceiver"
local old = playerGui:FindFirstChild(GUI_NAME)
if old then old:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = GUI_NAME
gui.ResetOnSpawn = false
pcall(function() gui.Parent = game:GetService("CoreGui") end)
if not gui.Parent then gui.Parent = playerGui end

local frame = Instance.new("Frame")
frame.Size = UDim2.fromOffset(310, 190)
frame.Position = UDim2.new(0.5, -155, 0.5, -95)
frame.BackgroundColor3 = Color3.fromRGB(15, 15, 19)
frame.BorderSizePixel = 0
frame.Parent = gui
Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 10)

local function label(text, y, height)
    local item = Instance.new("TextLabel")
    item.Position = UDim2.fromOffset(12, y)
    item.Size = UDim2.new(1, -24, 0, height)
    item.BackgroundTransparency = 1
    item.Text = text
    item.TextColor3 = Color3.fromRGB(240, 240, 245)
    item.Font = Enum.Font.Gotham
    item.TextSize = 13
    item.TextXAlignment = Enum.TextXAlignment.Left
    item.Parent = frame
    return item
end

label("wvisuals • MODEL RECEIVER", 10, 24).Font = Enum.Font.GothamBold

local input = Instance.new("TextBox")
input.Position = UDim2.fromOffset(12, 43)
input.Size = UDim2.new(1, -24, 0, 36)
input.BackgroundColor3 = Color3.fromRGB(35, 35, 43)
input.BorderSizePixel = 0
input.PlaceholderText = "Roblox Asset ID (digits only)"
input.Text = ""
input.TextColor3 = Color3.new(1,1,1)
input.PlaceholderColor3 = Color3.fromRGB(155,155,165)
input.Font = Enum.Font.Gotham
input.TextSize = 13
input.ClearTextOnFocus = false
input.Parent = frame
Instance.new("UICorner", input).CornerRadius = UDim.new(0, 7)

local status = label("Enter an uploaded Roblox model Asset ID.", 84, 34)
status.TextColor3 = Color3.fromRGB(180, 180, 190)
status.TextWrapped = true

local button = Instance.new("TextButton")
button.Position = UDim2.fromOffset(12, 126)
button.Size = UDim2.new(1, -24, 0, 38)
button.BackgroundColor3 = Color3.fromRGB(65, 85, 145)
button.BorderSizePixel = 0
button.Text = "RECEIVE • SCALE • PLACE"
button.TextColor3 = Color3.new(1,1,1)
button.Font = Enum.Font.GothamBold
button.TextSize = 12
button.Parent = frame
Instance.new("UICorner", button).CornerRadius = UDim.new(0, 7)

local close = Instance.new("TextButton")
close.Position = UDim2.new(1, -34, 0, 7)
close.Size = UDim2.fromOffset(24, 24)
close.BackgroundTransparency = 1
close.Text = "×"
close.TextColor3 = Color3.new(1,1,1)
close.TextSize = 20
close.Parent = frame
close.MouseButton1Click:Connect(function() gui:Destroy() end)

local busy = false
local function setStatus(message, isError)
    status.Text = message
    status.TextColor3 = isError and Color3.fromRGB(255, 125, 125) or Color3.fromRGB(170, 220, 180)
end

local function convertToModel(object)
    if object:IsA("Model") then return object end
    local model = Instance.new("Model")
    model.Name = object.Name
    if object:IsA("BasePart") then
        object.Parent = model
        return model
    end
    if object:IsA("Folder") then
        for _, child in ipairs(object:GetChildren()) do child.Parent = model end
        object:Destroy()
        return model
    end
    return nil
end

local function receiveAsset(assetId)
    local character = player.Character or player.CharacterAdded:Wait()
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root then
        return false, "Character or HumanoidRootPart not found."
    end

    local ok, objects = pcall(function()
        return game:GetObjects("rbxassetid://" .. assetId)
    end)
    if not ok or type(objects) ~= "table" or not objects[1] then
        return false, "Could not receive asset. Check ID, permissions, and executor support."
    end

    local model = convertToModel(objects[1])
    if not model then
        for _, object in ipairs(objects) do pcall(function() object:Destroy() end) end
        return false, "Asset root must be a Model, Folder, or BasePart."
    end

    model.Parent = workspace
    local boundsOK, modelBox, modelSize = pcall(function()
        local boxCF, size = model:GetBoundingBox()
        return boxCF, size
    end)
    if not boundsOK or modelSize.X <= 0 or modelSize.Y <= 0 or modelSize.Z <= 0 then
        model:Destroy()
        return false, "Model has invalid or empty bounds."
    end

    local characterSize = character:GetExtentsSize()
    if characterSize.X <= 0 or characterSize.Y <= 0 or characterSize.Z <= 0 then
        model:Destroy()
        return false, "Could not calculate character dimensions."
    end

    -- Uniform fit: min of the three axis ratios preserves the model's proportions.
    local fit = math.min(
        characterSize.X / modelSize.X,
        characterSize.Y / modelSize.Y,
        characterSize.Z / modelSize.Z
    ) * 0.98

    local scaleOK = pcall(function()
        model:ScaleTo(model:GetScale() * fit)
    end)
    if not scaleOK then
        model:Destroy()
        return false, "This asset cannot be uniformly scaled by the current client."
    end

    local newBoxCF = model:GetBoundingBox()
    local pivotToBox = model:GetPivot():ToObjectSpace(newBoxCF)
    local targetBoxCF = root.CFrame * CFrame.new(4, 0, -4)
    model:PivotTo(targetBoxCF * pivotToBox:Inverse())
    model.Name = "wvisuals_received_" .. assetId

    return true, string.format(
        "Placed in Workspace. Uniform scale: %.4f | Target character bounds: %.2f × %.2f × %.2f",
        fit, characterSize.X, characterSize.Y, characterSize.Z
    )
end

button.MouseButton1Click:Connect(function()
    if busy then return end
    local id = input.Text:match("^%s*(%d+)%s*$")
    if not id then
        setStatus("Enter a numeric Roblox Asset ID.", true)
        return
    end
    busy = true
    button.Text = "RECEIVING..."
    local ok, message = receiveAsset(id)
    setStatus(message, not ok)
    button.Text = "RECEIVE • SCALE • PLACE"
    busy = false
end)
