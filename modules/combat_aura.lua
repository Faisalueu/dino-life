-- Dino Life — Aura v6 (hitbox expand via Profile.Pose hook)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local CONFIG = {
    enabled = false,
    sizeMultiplier = 12,   -- حجم الهيتبوكس ×
    interval = 0.08,
    directFire = false,    -- نعتمد على الهجوم الحقيقي
    scanRange = 80,
    includeNPCs = true,
}

local attackRemote = RS:WaitForChild("AttackHandlerRemoteEvent")
local profileMod = require(RS.AnimalGameFrameworkShared.Hitboxes.Profile)

-- hook Pose
local oldPose = profileMod.Pose
local hooked = false

local function applyHook()
    if hooked then return end
    profileMod.Pose = function(def, anchor, scale)
        local cf, size = oldPose(def, anchor, scale)
        if CONFIG.enabled and CONFIG.sizeMultiplier > 1 then
            return cf, size * CONFIG.sizeMultiplier
        end
        return cf, size
    end
    hooked = true
    print("[Aura v6] Profile.Pose hooked")
end

local function removeHook()
    if hooked then
        profileMod.Pose = oldPose
        hooked = false
        print("[Aura v6] Profile.Pose restored")
    end
end

-- framework
local function getFramework()
    local ps = LP:FindFirstChild("PlayerScripts")
    return ps and ps:FindFirstChild("AnimalGameFramework", true)
end
local fwMod = nil
pcall(function() fwMod = require(getFramework()) end)

local function getMyChar() return WS:FindFirstChild(LP.Name) end
local function getMyHRP()
    local c = getMyChar()
    return c and c:FindFirstChild("HumanoidRootPart")
end

local function getTargetPart(char)
    local h = char:FindFirstChild("Head")
    if h and h:IsA("BasePart") then return h end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp and hrp:IsA("BasePart") then return hrp end
    return char:FindFirstChildWhichIsA("BasePart")
end

local function getTargets()
    local out = {}
    local myHRP = getMyHRP()
    if not myHRP then return out end
    local myPos = myHRP.Position
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LP then
            local c = WS:FindFirstChild(p.Name)
            if c then
                local part = getTargetPart(c)
                if part and (part.Position - myPos).Magnitude <= CONFIG.scanRange then
                    table.insert(out, {part = part, char = c})
                end
            end
        end
    end
    if CONFIG.includeNPCs then
        for _, m in ipairs(WS:GetChildren()) do
            if m:IsA("Model") and not Players:GetPlayerFromCharacter(m) then
                local part = getTargetPart(m)
                if part and (part.Position - myPos).Magnitude <= CONFIG.scanRange then
                    table.insert(out, {part = part, char = m})
                end
            end
        end
    end
    return out
end

local auraThread
local function startAura()
    applyHook()
    if auraThread then task.cancel(auraThread) end
    auraThread = task.spawn(function()
        while CONFIG.enabled do
            local myChar = getMyChar()
            if myChar then
                pcall(function()
                    myChar:SetAttribute("BasicAttackOnCooldown", nil)
                    myChar:SetAttribute("BasicAttacksDisabled", nil)
                end)
            end

            -- الهجوم الحقيقي — الهيتبوكس المكبّر يلتقط الأهداف
            if fwMod and fwMod.TriggerBasicAttack then
                pcall(function() fwMod.TriggerBasicAttack() end)
            end

            if CONFIG.directFire then
                for _, t in ipairs(getTargets()) do
                    pcall(function() attackRemote:FireServer(t.part) end)
                end
            end

            task.wait(CONFIG.interval)
        end
    end)
end

local function stopAura()
    CONFIG.enabled = false
    if auraThread then task.cancel(auraThread); auraThread = nil end
    removeHook()
end

-- GUI
local sg = Instance.new("ScreenGui")
sg.Name = "DinoAuraV6"
sg.ResetOnSpawn = false
sg.Parent = LP:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 260, 0, 190)
frame.Position = UDim2.new(0, 20, 0, 100)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = sg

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

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 28)
title.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
title.Text = "Dino Life — Aura v6 (hitbox ×)"
title.TextColor3 = Color3.fromRGB(235, 235, 235)
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.Parent = frame

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -12, 0, 32)
toggleBtn.Position = UDim2.new(0, 6, 0, 36)
toggleBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
toggleBtn.Text = "Aura: OFF"
toggleBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
toggleBtn.Font = Enum.Font.Gotham
toggleBtn.TextSize = 13
toggleBtn.Parent = frame

local function toggleAura()
    CONFIG.enabled = not CONFIG.enabled
    toggleBtn.Text = "Aura: " .. (CONFIG.enabled and "ON" or "OFF")
    toggleBtn.BackgroundColor3 = CONFIG.enabled and Color3.fromRGB(50, 130, 50) or Color3.fromRGB(40, 40, 50)
    if CONFIG.enabled then startAura() else stopAura() end
end
toggleBtn.MouseButton1Click:Connect(toggleAura)

local function makeBox(y, label, val, cb)
    local b = Instance.new("TextBox")
    b.Size = UDim2.new(1, -12, 0, 28)
    b.Position = UDim2.new(0, 6, 0, y)
    b.BackgroundColor3 = Color3.fromRGB(35, 35, 45)
    b.Text = label .. val
    b.TextColor3 = Color3.fromRGB(220, 220, 220)
    b.Font = Enum.Font.Gotham
    b.TextSize = 13
    b.Parent = frame
    b.FocusLost:Connect(function()
        local n = tonumber(b.Text:match("[%d%.]+"))
        if n and cb(n) then val = n end
        b.Text = label .. val
    end)
    return b
end

makeBox(74, "Multiplier: ", CONFIG.sizeMultiplier, function(n) if n >= 1 and n <= 100 then CONFIG.sizeMultiplier = n return true end end)
makeBox(106, "Interval: ", CONFIG.interval, function(n) if n >= 0.01 and n <= 5 then CONFIG.interval = n return true end end)
makeBox(138, "Scan: ", CONFIG.scanRange, function(n) if n > 0 and n <= 500 then CONFIG.scanRange = n return true end end)

UIS.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.F then toggleAura() end
end)

print("[DinoAura v6] loaded — F toggle, Profile.Pose hook ready")