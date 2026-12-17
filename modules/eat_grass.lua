-- Dino Life — Auto Eat Grass v5.4 (no MovementDisabled block)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local LP = Players.LocalPlayer

local CONFIG = {
    enabled = false,
    waypoints = { Vector3.new(-116.119, 53.582, -263.855) },
    reachDist = 6,
    minEatSeconds = 5.5,
    maxEatSeconds = 8.0,
    eatTimeout = 4.0,
    searchTime = 20,
    spotCooldown = 60,
    jumpCooldown = 0.6,
    maxSpots = 30,
}

pcall(function()
    local pg = LP:FindFirstChild("PlayerGui")
    if pg then
        for _, g in ipairs(pg:GetChildren()) do
            if g:IsA("ScreenGui") then
                local n = g.Name:lower()
                if n:find("eatgrass") or n:find("autotasks") or n:find("dinoaura") then g:Destroy() end
            end
        end
    end
end)

local foodRemote = RS:FindFirstChild("CanEatDrink.SetFoodTypeRemoteEvent", true)
local vegRemote = RS:FindFirstChild("VegetationEatingRemoteEvent", true)
local stateRemote = RS:FindFirstChild("SendCurrentStateToServerRemoteEvent", true)

local FORCE_DIR, FORCE_ACTIVE = nil, false
local EATING_LOCK = false
local lastJump = 0
local statusText = "idle"
local wasEating = false
local spots = {}
local goodSpots = {}
local eatDebug = ""

local function getChar() return WS:FindFirstChild(LP.Name) end
local function getHRP()
    local c = getChar()
    return c and c:FindFirstChild("HumanoidRootPart")
end
local function flat(v) return Vector3.new(v.X, 0, v.Z) end
local function distFlat(a, b) return (flat(a) - flat(b)).Magnitude end

local oldNamecall
oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
    local method = getnamecallmethod()
    if method == "Move" and self == LP then
        if EATING_LOCK then
            return oldNamecall(self, Vector3.zero, false)
        end
        if FORCE_ACTIVE and FORCE_DIR then
            return oldNamecall(self, FORCE_DIR, false)
        end
    end
    return oldNamecall(self, ...)
end))

local function setState(s)
    local c = getChar()
    if c then pcall(function() c:SetAttribute("MovementState", s) end) end
    if stateRemote then pcall(function() stateRemote:FireServer(s) end) end
end
local function setSpeed(n)
    local c = getChar()
    if c then pcall(function() c:SetAttribute("TargetSpeed", n) end) end
end
local function sendKey(code, down)
    local name = code.Name
    if down and type(keydown) == "function" then pcall(keydown, name) return end
    if not down and type(keyup) == "function" then pcall(keyup, name) return end
    pcall(function() VIM:SendKeyEvent(down, code, false, game) end)
end
local function tapKey(code)
    sendKey(code, true); task.wait(0.06); sendKey(code, false)
end
local function jump()
    local now = os.clock()
    if now - lastJump < CONFIG.jumpCooldown then return end
    lastJump = now
    local c = getChar()
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if hum then pcall(function() hum.Jump = true end) end
    tapKey(Enum.KeyCode.Space)
end

-- قفل الحركة بدون MovementDisabled
local function setLock(locked)
    EATING_LOCK = locked
    if locked then
        setSpeed(0); FORCE_ACTIVE = false; FORCE_DIR = nil
        setState("Idling")
    end
end

local function startMove(dir, stateName, speed)
    FORCE_DIR = dir; FORCE_ACTIVE = true
    setSpeed(speed or 24); setState(stateName or "Sprinting")
end
local function stopMove()
    FORCE_ACTIVE = false; FORCE_DIR = nil
    setSpeed(0); setState("Idling")
end

local function getFood()
    local c = getChar()
    return c and c:GetAttribute("Food")
end
local function getState()
    local c = getChar()
    if not c then return "?" end
    return (c:GetAttribute("MovementState") or "?") .. "/" .. (c:GetAttribute("SubState") or "-")
end

local function exitEating()
    local c = getChar()
    if not c then return end
    local st = c:GetAttribute("MovementState")
    local sub = c:GetAttribute("SubState")
    if wasEating or st == "Eating" or st == "Drinking" or sub == "Eating" or sub == "Drinking" then
        tapKey(Enum.KeyCode.E)
        task.wait(0.2)
    end
    wasEating = false
end

local function getNearbyVegetation(maxDist)
    local c, hrp = getChar(), getHRP()
    if not c or not hrp then return nil end
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {c}
    local parts = {}
    local ok = pcall(function()
        parts = WS:GetPartBoundsInRadius(hrp.Position, maxDist or 8, params)
    end)
    if not ok or #parts == 0 then return nil end
    local keys = {"grass","fern","plant","bush","leaf","leaves","bamboo","flora","vegetation","flower","herb"}
    local best, bestDist = nil, 1e9
    for _, p in ipairs(parts) do
        local n = p.Name:lower()
        local pn = p.Parent and p.Parent.Name:lower() or ""
        local hit = false
        for _, k in ipairs(keys) do if n:find(k) or pn:find(k) then hit = true break end end
        if hit then
            local d = (p.Position - hrp.Position).Magnitude
            if d < bestDist then bestDist = d; best = p end
        end
    end
    return best, bestDist
end

local function isAtGoodGrass()
    local hrp = getHRP()
    if not hrp then return false end
    for _, gp in ipairs(goodSpots) do
        if distFlat(gp, hrp.Position) <= 8 then return true end
    end
    local ok, veg = pcall(getNearbyVegetation, 8)
    if ok and veg then return true end
    -- fallback: raycast material Grass تحت الرأس (نفس CanEatDrink)
    local c = getChar()
    if c then
        local head = c:FindFirstChild("Head")
        if head then
            local params = RaycastParams.new()
            params.FilterType = Enum.RaycastFilterType.Exclude
            params.FilterDescendantsInstances = {c}
            local hit = WS:Raycast(head.Position + Vector3.new(0, 6, 0), Vector3.new(0, -80, 0), params)
            if hit and hit.Material == Enum.Material.Grass then return true end
        end
    end
    return false
end

local function addGoodSpot(pos)
    for _, gp in ipairs(goodSpots) do
        if distFlat(gp, pos) < 8 then return end
    end
    table.insert(goodSpots, Vector3.new(pos.X, pos.Y, pos.Z))
    print("[Eat] saved good spot:", tostring(pos))
end

local function addSpot(pos)
    if not pos then return end
    if #spots >= CONFIG.maxSpots then return end
    for _, s in ipairs(spots) do
        if distFlat(s.pos, pos) < 10 then return end
    end
    table.insert(spots, {pos = Vector3.new(pos.X, pos.Y, pos.Z), usedAt = 0})
end
local function markUsed(pos)
    for _, s in ipairs(spots) do
        if distFlat(s.pos, pos) < 10 then s.usedAt = os.clock(); return end
    end
    table.insert(spots, {pos = Vector3.new(pos.X, pos.Y, pos.Z), usedAt = os.clock()})
end
local function pickNextSpot()
    local hrp = getHRP(); if not hrp then return nil end
    local now = os.clock()
    local best, bestDist = nil, 1e9
    for _, gp in ipairs(goodSpots) do
        local d = distFlat(gp, hrp.Position)
        if d < bestDist and d > CONFIG.reachDist then bestDist = d; best = {pos = gp} end
    end
    if best then return best end
    for _, s in ipairs(spots) do
        if (now - s.usedAt) >= CONFIG.spotCooldown then
            local d = distFlat(s.pos, hrp.Position)
            if d < bestDist and d > CONFIG.reachDist then bestDist = d; best = s end
        end
    end
    return best
end

local function moveToward(targetPos, maxTime)
    local hrp = getHRP(); if not hrp then return false end
    exitEating(); setLock(false)
    local t0 = os.clock()
    local lastPos, lastCheck = hrp.Position, t0
    local altDir, altUntil = nil, 0
    local reached = false
    while os.clock() - t0 < maxTime do
        local myPos = hrp.Position
        local diff = targetPos - myPos
        local horiz = Vector3.new(diff.X, 0, diff.Z)
        if horiz.Magnitude <= CONFIG.reachDist then reached = true break end
        local dir = horiz.Unit
        if altDir and os.clock() < altUntil then dir = altDir end
        startMove(dir, "Sprinting", 26)
        task.wait(0.15)
        if os.clock() - lastCheck > 0.5 then
            if (hrp.Position - lastPos).Magnitude < 0.5 then
                jump()
                local right = Vector3.new(dir.Z, 0, -dir.X)
                if math.random() > 0.5 then right = -right end
                altDir = (dir + right).Unit
                altUntil = os.clock() + 1.0
            end
            lastPos = hrp.Position; lastCheck = os.clock()
        end
    end
    stopMove()
    return reached
end

local function eatWithHunger()
    local c = getChar(); if not c then return false end
    stopMove(); setLock(true)
    local startFood = getFood() or 0
    local lastFood = startFood
    local startT = os.clock()
    local lastIncreaseT = startT
    local hadIncrease = false
    local startPos = getHRP().Position

    statusText = string.format("eating (food %.0f)", startFood)
    print(string.format("[Eat] start food=%.1f state=%s", startFood, getState()))
    if foodRemote then pcall(function() foodRemote:FireServer("Grass") end) end
    pcall(function() c:SetAttribute("FoodType", "Grass") end)
    -- اضغط E مرة لبدء الأكل (toggle)
    tapKey(Enum.KeyCode.E)
    wasEating = true

    local lastPrint = 0
    while true do
        task.wait(0.2)
        local elapsed = os.clock() - startT
        local f = getFood()
        if f and f > lastFood + 0.1 then
            lastFood = f; lastIncreaseT = os.clock(); hadIncrease = true
            statusText = string.format("eating (food %.0f)", f)
        end
        if os.clock() - lastPrint >= 0.5 then
            lastPrint = os.clock()
            eatDebug = string.format("t=%.1f food=%s st=%s", elapsed, f and string.format("%.1f", f) or "?", getState())
            print("[Eat] " .. eatDebug)
        end

        if elapsed < CONFIG.minEatSeconds then
        elseif elapsed >= CONFIG.maxEatSeconds then
            statusText = "eat done"; break
        elseif hadIncrease then
        elseif (os.clock() - lastIncreaseT) >= CONFIG.eatTimeout then
            statusText = "food stalled"; break
        end
    end

    exitEating(); setLock(false)
    print(string.format("[Eat] end food=%.1f state=%s hadIncrease=%s", getFood() or -1, getState(), tostring(hadIncrease)))
    if hadIncrease then addGoodSpot(startPos) end
    return hadIncrease
end

for _, wp in ipairs(CONFIG.waypoints) do addSpot(wp) end

local function stepLoop()
    local lastScan = 0
    while CONFIG.enabled do
        local hrp = getHRP()
        if not hrp then task.wait(0.5) continue end

        if isAtGoodGrass() then
            local ok = eatWithHunger()
            markUsed(hrp.Position)
            if not ok then
                local ang = math.random() * math.pi * 2
                local away = hrp.Position + Vector3.new(math.cos(ang), 0, math.sin(ang)) * 18
                moveToward(away, 4)
            end
            task.wait(0.3)
        else
            if os.clock() - lastScan > 3 then
                addSpot(hrp.Position)
                lastScan = os.clock()
            end
            local s = pickNextSpot()
            if s then
                statusText = string.format("to spot (%.0f)", distFlat(s.pos, hrp.Position))
                moveToward(s.pos, CONFIG.searchTime)
            else
                statusText = "roaming"
                local ang = math.random() * math.pi * 2
                local target = hrp.Position + Vector3.new(math.cos(ang), 0, math.sin(ang)) * 30
                moveToward(target, 6)
            end
        end
        task.wait(0.25)
    end
    stopMove(); setLock(false)
end

local thread
local function startScript()
    if thread then task.cancel(thread) end
    thread = task.spawn(stepLoop)
end

-- GUI
local sg = Instance.new("ScreenGui")
sg.Name = "EatGrassV54"
sg.ResetOnSpawn = false
sg.Parent = LP:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 300, 0, 160)
frame.Position = UDim2.new(0, 20, 0, 20)
frame.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
frame.BorderSizePixel = 0
frame.Active = true
frame.Parent = sg

local dragStart, startPos
frame.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragStart = input.Position; startPos = frame.Position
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
title.Size = UDim2.new(1, 0, 0, 26)
title.BackgroundColor3 = Color3.fromRGB(30, 30, 38)
title.Text = "Eat Grass v5.4 (eat state fix)"
title.TextColor3 = Color3.fromRGB(235, 235, 235)
title.Font = Enum.Font.GothamBold
title.TextSize = 12
title.Parent = frame

local btn = Instance.new("TextButton")
btn.Size = UDim2.new(1, -12, 0, 30)
btn.Position = UDim2.new(0, 6, 0, 32)
btn.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
btn.Text = "Eat Grass: OFF"
btn.TextColor3 = Color3.fromRGB(220, 220, 220)
btn.Font = Enum.Font.Gotham
btn.TextSize = 12
btn.Parent = frame
btn.MouseButton1Click:Connect(function()
    CONFIG.enabled = not CONFIG.enabled
    btn.Text = "Eat Grass: " .. (CONFIG.enabled and "ON" or "OFF")
    btn.BackgroundColor3 = CONFIG.enabled and Color3.fromRGB(50, 130, 50) or Color3.fromRGB(40, 40, 50)
    if CONFIG.enabled then startScript() else stopMove(); setLock(false) end
end)

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, -12, 0, 70)
statusLbl.Position = UDim2.new(0, 6, 0, 68)
statusLbl.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
statusLbl.Text = "status: idle"
statusLbl.TextColor3 = Color3.fromRGB(200, 200, 200)
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.Parent = frame

task.spawn(function()
    while true do
        local f = getFood()
        statusLbl.Text = string.format("status: %s\nspots:%d good:%d food:%s st:%s\n%s", statusText, #spots, #goodSpots, f and string.format("%.0f", f) or "?", getState(), eatDebug)
        task.wait(0.5)
    end
end)

print("[EatGrass v5.4] loaded — toggle in GUI")