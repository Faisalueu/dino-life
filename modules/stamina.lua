-- Dino Life — Infinite Stamina + Oxygen + Food/Water
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LP = Players.LocalPlayer

local CONFIG = {
    enabled = true,
    interval = 0.05,
    stats = {"Stamina", "Oxygen", "Food", "Water"},
    value = 100,
}

-- نحاول نوصل StatsHandler
local statsMod = nil
pcall(function()
    local ps = LP:FindFirstChild("PlayerScripts")
    local fw = ps and ps:FindFirstChild("AnimalGameFramework", true)
    local sh = fw and fw:FindFirstChild("StatsHandler")
    if sh then statsMod = require(sh) end
end)
print("[Stamina] StatsHandler:", statsMod and "OK" or "nil")

local function getMyChar() return WS:FindFirstChild(LP.Name) end

local thread
local function startLoop()
    if thread then task.cancel(thread) end
    thread = task.spawn(function()
        while CONFIG.enabled do
            local char = getMyChar()
            if char then
                for _, stat in ipairs(CONFIG.stats) do
                    pcall(function() char:SetAttribute(stat, CONFIG.value) end)
                end
                if statsMod and statsMod.SetStatAsync then
                    pcall(function() statsMod.SetStatAsync("Stamina", CONFIG.value) end)
                    pcall(function() statsMod.SetStatAsync("Oxygen", CONFIG.value) end)
                end
                -- نمنع الاستنزاف كمان
                pcall(function()
                    char:SetAttribute("StaminaDrainOverride", 0)
                end)
            end
            task.wait(CONFIG.interval)
        end
    end)
end

-- GUI صغير
local sg = Instance.new("ScreenGui")
sg.Name = "DinoStamina"
sg.ResetOnSpawn = false
sg.Parent = LP:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 220, 0, 100)
frame.Position = UDim2.new(0, 20, 0, 310)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = sg

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 28)
title.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
title.Text = "Dino Life — Infinite Stamina"
title.TextColor3 = Color3.fromRGB(235, 235, 235)
title.Font = Enum.Font.GothamBold
title.TextSize = 12
title.Parent = frame

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -12, 0, 32)
toggleBtn.Position = UDim2.new(0, 6, 0, 36)
toggleBtn.BackgroundColor3 = Color3.fromRGB(50, 130, 50)
toggleBtn.Text = "Infinite Stamina: ON"
toggleBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
toggleBtn.Font = Enum.Font.Gotham
toggleBtn.TextSize = 12
toggleBtn.Parent = frame

local function toggle()
    CONFIG.enabled = not CONFIG.enabled
    toggleBtn.Text = "Infinite Stamina: " .. (CONFIG.enabled and "ON" or "OFF")
    toggleBtn.BackgroundColor3 = CONFIG.enabled and Color3.fromRGB(50, 130, 50) or Color3.fromRGB(40, 40, 50)
    if CONFIG.enabled then startLoop() end
end
toggleBtn.MouseButton1Click:Connect(toggle)

-- drag
local dragStart, startPos
frame.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragStart = input.Position
        startPos = frame.Position
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then dragStart = nil end
        end)
    end
end)
UIS.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement and dragStart then
        local delta = input.Position - dragStart
        frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end)

startLoop()
print("[Stamina] loaded — infinite stamina active")