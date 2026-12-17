-- Dino Life — Move / Sneak / Rest (standalone)
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local LP = Players.LocalPlayer

local CONFIG = {
    autoQuickTasks = true,   -- يقرأ QuickTasks ويشتغل على Move/Sneak/Rest فقط
    interval = 0.25,
    moveSeconds = 3.0,
    sneakSeconds = 3.0,
    restSeconds = 3.0,
    reachDist = 6,
    jumpCooldown = 0.6,
    stuckTimeout = 15,
}

pcall(function()
    local pg = LP:FindFirstChild("PlayerGui")
    if pg then
        for _, g in ipairs(pg:GetChildren()) do
            if g:IsA("ScreenGui") and g.Name:find("MoveSneakRest") then g:Destroy() end
        end
    end
end)

local qte = RS:FindFirstChild("QuickTasksRemoteEvent", true)
local snap = require(RS.AnimalGameSharedCore.QuickTasks.Snapshot)
local stateRemote = RS:FindFirstChild("SendCurrentStateToServerRemoteEvent", true)

local FORCE_DIR, FORCE_ACTIVE = nil, false
local MOVE_LOCK = false
local lastJump = 0
local statusText = "idle"
local debugTxt = ""
local board = { rows = {}, doneCount = 0 }
local currentTask = nil
local lastProgress = {}
local lastSwitch = os.clock()

local function getChar() return WS:FindFirstChild(LP.Name) end
local function getHRP()
    local c = getChar()
    return c and c:FindFirstChild("HumanoidRootPart")
end
local function getHum()
    local c = getChar()
    return c and c:FindFirstChildOfClass("Humanoid")
end
local function flat(v) return Vector3.new(v.X, 0, v.Z) end
local function distFlat(a, b) return (flat(a) - flat(b)).Magnitude end

-- Move hook
local oldNamecall
oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
    local method = getnamecallmethod()
    if method == "Move" and self == LP then
        if MOVE_LOCK then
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
    local hum = getHum()
    if hum then pcall(function() hum.Jump = true end) end
    tapKey(Enum.KeyCode.Space)
end

local function startMove(dir, stateName, speed)
    FORCE_DIR = dir; FORCE_ACTIVE = true
    setSpeed(speed or 24); setState(stateName or "Sprinting")
end
local function stopMove()
    FORCE_ACTIVE = false; FORCE_DIR = nil
    setSpeed(0); setState("Idling")
end

local function moveToward(targetPos, maxTime, stateName, speed)
    local hrp = getHRP(); if not hrp then return false end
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
        startMove(dir, stateName, speed)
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

-- Move: يجري للأمام بمسافة
local function doMove(seconds)
    local hrp = getHRP(); if not hrp then return end
    local target = hrp.Position + hrp.CFrame.LookVector * 40
    moveToward(target, seconds or CONFIG.moveSeconds, "Sprinting", 28)
end

-- Sneak: C للزحف + مشي بطيء
local function doSneak(seconds)
    local hrp = getHRP(); if not hrp then return end
    tapKey(Enum.KeyCode.C) -- دخول الزحف
    task.wait(0.15)
    local target = hrp.Position + hrp.CFrame.LookVector * 16
    moveToward(target, seconds or CONFIG.sneakSeconds, "Sneaking", 6)
    tapKey(Enum.KeyCode.C) -- خروج
end

-- Rest: R
local function doRest(seconds)
    stopMove()
    setState("Idling")
    -- ادخل الراحة مرة
    tapKey(Enum.KeyCode.R)
    task.wait(0.3)

    local t0 = os.clock()
    local lastProg = -1
    local lastProgT = t0
    local maxT = seconds or 30

    while os.clock() - t0 < maxT do
        local c = getChar()
        if not c then break end
        local st = c:GetAttribute("MovementState")
        local sub = c:GetAttribute("SubState")

        -- إذا طلع من الراحة، رجّعه
        if st ~= "Resting" and sub ~= "Resting" and st ~= "Sleeping" then
            tapKey(Enum.KeyCode.R)
            task.wait(0.3)
        end

        -- إذا المهمة الحالية تغيرت / خلصت
        if currentTask and currentTask.id ~= "Rest" and currentTask.id ~= "Sleep" then
            break
        end
        if currentTask then
            local p = math.floor(currentTask.progress or 0)
            if p >= (currentTask.target or 999) then break end
            if p ~= lastProg then
                lastProg = p
                lastProgT = os.clock()
                debugTxt = string.format("rest %d/%d", p, currentTask.target)
            elseif os.clock() - lastProgT > 8 then
                -- تقدم واقف 8 ثواني: اطلع
                break
            end
        end
        task.wait(0.5)
    end

    -- اطلع من الراحة
    tapKey(Enum.KeyCode.R)
    task.wait(0.2)
    setState("Idling")
end

-- QuickTasks
if qte then
    qte.OnClientEvent:Connect(function(kind, payload)
        if kind == "State" and type(payload) == "table" then
            local d = snap.Decode(payload)
            if d then board.rows = d.rows; board.doneCount = d.doneCount end
        elseif kind == "Paid" then
            print("[Paid]", payload)
        end
    end)
end

local function pickTask()
    for _, r in ipairs(board.rows) do
        if not r.done then
            local id = r.id
            if id == "Move" or id == "Travel" or id == "Sneak" or id == "Rest" or id == "Sleep" then
                return r
            end
        end
    end
    return nil
end

local HANDLERS = {
    Move = function() doMove() end,
    Travel = function() doMove() end,
    Sneak = function() doSneak() end,
    Rest = function() doRest() end,
    Sleep = function() doRest() end,
}

local loopThread
local function startLoop()
    if loopThread then task.cancel(loopThread) end
    loopThread = task.spawn(function()
        lastSwitch = os.clock()
        while CONFIG.autoQuickTasks do
            local taskRow = pickTask()
            currentTask = taskRow
            local now = os.clock()
            if taskRow then
                local key = taskRow.id
                local p = math.floor(taskRow.progress or 0)
                if lastProgress[key] ~= p then
                    lastProgress[key] = p
                    lastSwitch = now
                elseif now - lastSwitch > CONFIG.stuckTimeout then
                    lastSwitch = now
                    local idx = taskRow.index or 1
                    table.remove(board.rows, idx)
                    table.insert(board.rows, taskRow)
                end
                statusText = "task: " .. taskRow.id
                debugTxt = string.format("%d/%d", math.floor(taskRow.progress), taskRow.target)
                local h = HANDLERS[taskRow.id]
                if h then pcall(h) end
            else
                statusText = "no move/sneak/rest task"
                task.wait(0.5)
            end
            task.wait(CONFIG.interval)
        end
    end)
end

local function stopLoop()
    CONFIG.autoQuickTasks = false
    if loopThread then task.cancel(loopThread); loopThread = nil end
    stopMove()
end

-- GUI
local sg = Instance.new("ScreenGui")
sg.Name = "MoveSneakRest"
sg.ResetOnSpawn = false
sg.Parent = LP:WaitForChild("PlayerGui")

local frame = Instance.new("Frame")
frame.Size = UDim2.new(0, 290, 0, 220)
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
title.Text = "Move / Sneak / Rest (standalone)"
title.TextColor3 = Color3.fromRGB(235, 235, 235)
title.Font = Enum.Font.GothamBold
title.TextSize = 12
title.Parent = frame

local function addBtn(y, text, cb)
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(0.5, -9, 0, 28)
    b.Position = UDim2.new(0, 6, 0, y)
    b.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
    b.Text = text
    b.TextColor3 = Color3.fromRGB(220, 220, 220)
    b.Font = Enum.Font.Gotham
    b.TextSize = 12
    b.Parent = frame
    b.MouseButton1Click:Connect(cb)
    return b
end

local autoBtn = Instance.new("TextButton")
autoBtn.Size = UDim2.new(1, -12, 0, 30)
autoBtn.Position = UDim2.new(0, 6, 0, 32)
autoBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 50)
autoBtn.Text = "Auto QuickTasks (Move/Sneak/Rest): OFF"
autoBtn.TextColor3 = Color3.fromRGB(220, 220, 220)
autoBtn.Font = Enum.Font.Gotham
autoBtn.TextSize = 12
autoBtn.Parent = frame
autoBtn.MouseButton1Click:Connect(function()
    CONFIG.autoQuickTasks = not CONFIG.autoQuickTasks
    autoBtn.Text = "Auto QuickTasks (Move/Sneak/Rest): " .. (CONFIG.autoQuickTasks and "ON" or "OFF")
    autoBtn.BackgroundColor3 = CONFIG.autoQuickTasks and Color3.fromRGB(50, 130, 50) or Color3.fromRGB(40, 40, 50)
    if CONFIG.autoQuickTasks then startLoop() else stopLoop() end
end)

local moveBtn = addBtn(70, "Move", function() doMove() end)
moveBtn.Size = UDim2.new(0.33, -6, 0, 28)
moveBtn.Position = UDim2.new(0, 6, 0, 70)

local sneakBtn = addBtn(70, "Sneak", function() doSneak() end)
sneakBtn.Size = UDim2.new(0.33, -6, 0, 28)
sneakBtn.Position = UDim2.new(0.33, 3, 0, 70)

local restBtn = addBtn(70, "Rest", function() doRest() end)
restBtn.Size = UDim2.new(0.33, -6, 0, 28)
restBtn.Position = UDim2.new(0.66, 3, 0, 70)

local statusLbl = Instance.new("TextLabel")
statusLbl.Size = UDim2.new(1, -12, 0, 90)
statusLbl.Position = UDim2.new(0, 6, 0, 104)
statusLbl.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
statusLbl.Text = "status: idle"
statusLbl.TextColor3 = Color3.fromRGB(200, 200, 200)
statusLbl.Font = Enum.Font.Gotham
statusLbl.TextSize = 11
statusLbl.TextWrapped = true
statusLbl.Parent = frame

task.spawn(function()
    while true do
        statusLbl.Text = string.format("status: %s\n%s\nrows: %d", statusText, debugTxt, #board.rows)
        task.wait(0.5)
    end
end)

print("[MoveSneakRest] loaded — toggle in GUI")