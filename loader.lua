-- fe8eWe8e — made by fe8e and deepseek
-- loader.lua (v3: stamina-only, AutoFullTasks, color picker, cooldown 0.5, settings save)

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local LP = Players.LocalPlayer

-- ===== Settings load/save =====
local SETTINGS_FILE = string.format("fe8eWe8e_settings_%d_%d.json", game.PlaceId, LP.UserId)

local function loadSettings()
    if not (isfile and readfile) then return nil end
    local ok, data = pcall(function()
        if isfile(SETTINGS_FILE) then return readfile(SETTINGS_FILE) end
        return nil
    end)
    if not ok or not data or data == "" then return nil end
    local ok2, res = pcall(function()
        return game:GetService("HttpService"):JSONDecode(data)
    end)
    if ok2 and type(res) == "table" then return res end
    return nil
end

local function saveSettings(tbl)
    if not (writefile and game:GetService("HttpService")) then return end
    pcall(function()
        local json = game:GetService("HttpService"):JSONEncode(tbl)
        writefile(SETTINGS_FILE, json)
    end)
end

-- ===== Config =====
local Config = {
    name = "fe8eWe8e",
    credit = "made by fe8e and deepseek",
    theme = "cherry",
    accentColor = Color3.fromRGB(255, 60, 90),
    waypoints = {
        Grass = Vector3.new(-116.119, 53.582, -263.855),
        Water = Vector3.new(-228.466, 30.326, -190.373),
    },
    eatGrass = { minEatSeconds = 5.5, maxEatSeconds = 8.0, eatTimeout = 4.0, reachDist = 6, scanRadius = 60, spotCooldown = 60, maxSpots = 30 },
    drinkWater = { minDrinkSeconds = 5.5, maxDrinkSeconds = 8.0, drinkTimeout = 4.0, reachDist = 6, spotCooldown = 60, maxSpots = 30, scanRadius = 60, searchTime = 20 },
    combat = { sizeMultiplier = 12, interval = 0.5 },
    stamina = { interval = 0.05, value = 100 },
}

-- apply saved
do
    local saved = loadSettings()
    if saved then
        if type(saved.theme) == "string" then Config.theme = saved.theme end
        if type(saved.accentColor) == "table" and saved.accentColor.r then
            Config.accentColor = Color3.new(saved.accentColor.r, saved.accentColor.g, saved.accentColor.b)
        end
        if type(saved.combat) == "table" then
            for k, v in pairs(saved.combat) do Config.combat[k] = v end
        end
        if type(saved.eatGrass) == "table" then
            for k, v in pairs(saved.eatGrass) do Config.eatGrass[k] = v end
        end
        if type(saved.drinkWater) == "table" then
            for k, v in pairs(saved.drinkWater) do Config.drinkWater[k] = v end
        end
        if type(saved.stamina) == "table" then
            for k, v in pairs(saved.stamina) do Config.stamina[k] = v end
        end
        if type(saved.waypoints) == "table" then
            for k, v in pairs(saved.waypoints) do
                if type(v) == "table" and v.x and v.y and v.z then
                    Config.waypoints[k] = Vector3.new(v.x, v.y, v.z)
                end
            end
        end
    end
end

local function persist()
    saveSettings({
        theme = Config.theme,
        accentColor = Config.accentColor and { r = Config.accentColor.R, g = Config.accentColor.G, b = Config.accentColor.B } or nil,
        combat = Config.combat,
        eatGrass = Config.eatGrass,
        drinkWater = Config.drinkWater,
        stamina = Config.stamina,
        waypoints = {
            Grass = { x = Config.waypoints.Grass.X, y = Config.waypoints.Grass.Y, z = Config.waypoints.Grass.Z },
            Water = { x = Config.waypoints.Water.X, y = Config.waypoints.Water.Y, z = Config.waypoints.Water.Z },
        },
    })
end

local foodRemote = RS:FindFirstChild("CanEatDrink.SetFoodTypeRemoteEvent", true)
local stateRemote = RS:FindFirstChild("SendCurrentStateToServerRemoteEvent", true)
local qte = RS:FindFirstChild("QuickTasksRemoteEvent", true)
local snap = nil
pcall(function() snap = require(RS.AnimalGameSharedCore.QuickTasks.Snapshot) end)
local UtilsMod = require(RS.AnimalGameFrameworkShared.Utils)
local CanEatDrink = UtilsMod.CanEatDrink

local fwMod = nil
pcall(function()
    local ps = LP:FindFirstChild("PlayerScripts")
    local fw = ps and ps:FindFirstChild("AnimalGameFramework", true)
    if fw then fwMod = require(fw) end
end)

-- ===== Shared =====
local FORCE_DIR, FORCE_ACTIVE = nil, false
local EATING_LOCK = false
local lastJump = 0
local JUMP_CD = 0.6

local function getChar() return WS:FindFirstChild(LP.Name) end
local function getHRP()
    local c = getChar()
    return c and c:FindFirstChild("HumanoidRootPart")
end
local function getHead()
    local c = getChar()
    return c and c:FindFirstChild("Head")
end
local function flat(v) return Vector3.new(v.X, 0, v.Z) end
local function distFlat(a, b) return (flat(a) - flat(b)).Magnitude end

local oldNamecall
oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
    local method = getnamecallmethod()
    if method == "Move" and self == LP then
        if EATING_LOCK then return oldNamecall(self, Vector3.zero, false) end
        if FORCE_ACTIVE and FORCE_DIR then return oldNamecall(self, FORCE_DIR, false) end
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
    if now - lastJump < JUMP_CD then return end
    lastJump = now
    local c = getChar()
    local hum = c and c:FindFirstChildOfClass("Humanoid")
    if hum then pcall(function() hum.Jump = true end) end
    tapKey(Enum.KeyCode.Space)
end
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
local function getFood() local c = getChar(); return c and c:GetAttribute("Food") end
local function getWater() local c = getChar(); return c and c:GetAttribute("Water") end
local function getState()
    local c = getChar()
    if not c then return "?" end
    return (c:GetAttribute("MovementState") or "?") .. "/" .. (c:GetAttribute("SubState") or "-")
end
local function exitEating()
    local c = getChar()
    if not c then return end
    local st, sub = c:GetAttribute("MovementState"), c:GetAttribute("SubState")
    if st == "Eating" or st == "Drinking" or sub == "Eating" or sub == "Drinking" then
        tapKey(Enum.KeyCode.E); task.wait(0.2)
    end
end
local function moveToward(targetPos, maxTime, stateName, speed, reachDist)
    local hrp = getHRP(); if not hrp then return false end
    exitEating(); setLock(false)
    local rd = reachDist or 6
    local t0 = os.clock()
    local lastPos, lastCheck = hrp.Position, t0
    local altDir, altUntil = nil, 0
    local reached = false
    while os.clock() - t0 < maxTime do
        local myPos = hrp.Position
        local diff = targetPos - myPos
        local horiz = Vector3.new(diff.X, 0, diff.Z)
        if horiz.Magnitude <= rd then reached = true break end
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

-- ===== Eat Grass =====
local EatGrass = { enabled = false, spots = {}, good = {}, thread = nil, debug = "" }
local function egAddSpot(pos)
    if not pos then return end
    if #EatGrass.spots >= Config.eatGrass.maxSpots then return end
    for _, s in ipairs(EatGrass.spots) do if distFlat(s.pos, pos) < 10 then return end end
    table.insert(EatGrass.spots, {pos = Vector3.new(pos.X, pos.Y, pos.Z), usedAt = 0})
end
local function egMarkUsed(pos)
    for _, s in ipairs(EatGrass.spots) do
        if distFlat(s.pos, pos) < 10 then s.usedAt = os.clock(); return end
    end
    table.insert(EatGrass.spots, {pos = Vector3.new(pos.X, pos.Y, pos.Z), usedAt = os.clock()})
end
local function egAddGood(pos)
    for _, gp in ipairs(EatGrass.good) do if distFlat(gp, pos) < 8 then return end end
    table.insert(EatGrass.good, Vector3.new(pos.X, pos.Y, pos.Z))
    print("[Eat] saved good spot:", tostring(pos))
end
local function egNearVeg(maxDist)
    local c, hrp = getChar(), getHRP()
    if not c or not hrp then return nil end
    local params = OverlapParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {c}
    local parts = {}
    pcall(function() parts = WS:GetPartBoundsInRadius(hrp.Position, maxDist or 8, params) end)
    if #parts == 0 then return nil end
    local keys = {"grass","fern","plant","bush","leaf","leaves","bamboo","flora","vegetation","flower","herb"}
    local best, bd = nil, 1e9
    for _, p in ipairs(parts) do
        local n = p.Name:lower()
        local pn = p.Parent and p.Parent.Name:lower() or ""
        local hit = false
        for _, k in ipairs(keys) do if n:find(k) or pn:find(k) then hit = true break end end
        if hit then
            local d = (p.Position - hrp.Position).Magnitude
            if d < bd then bd = d; best = p end
        end
    end
    return best
end
local function egAtGrass()
    local hrp = getHRP(); if not hrp then return false end
    for _, gp in ipairs(EatGrass.good) do if distFlat(gp, hrp.Position) <= 8 then return true end end
    if egNearVeg(8) then return true end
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
local function egPickSpot()
    local hrp = getHRP(); if not hrp then return nil end
    local now = os.clock()
    local best, bd = nil, 1e9
    for _, gp in ipairs(EatGrass.good) do
        local d = distFlat(gp, hrp.Position)
        if d < bd and d > Config.eatGrass.reachDist then bd = d; best = {pos = gp} end
    end
    if best then return best end
    for _, s in ipairs(EatGrass.spots) do
        if (now - s.usedAt) >= Config.eatGrass.spotCooldown then
            local d = distFlat(s.pos, hrp.Position)
            if d < bd and d > Config.eatGrass.reachDist then bd = d; best = s end
        end
    end
    return best
end
local function egEat()
    local c = getChar(); if not c then return false end
    stopMove(); setLock(true)
    local startFood = getFood() or 0
    local lastFood = startFood
    local startT = os.clock()
    local lastIncT = startT
    local hadInc = false
    local startPos = getHRP().Position
    print(string.format("[Eat] start food=%.1f state=%s", startFood, getState()))
    if foodRemote then pcall(function() foodRemote:FireServer("Grass") end) end
    pcall(function() c:SetAttribute("FoodType", "Grass") end)
    tapKey(Enum.KeyCode.E)
    local lastPrint = 0
    while true do
        task.wait(0.2)
        local elapsed = os.clock() - startT
        local f = getFood()
        if f and f > lastFood + 0.1 then lastFood = f; lastIncT = os.clock(); hadInc = true end
        if os.clock() - lastPrint >= 0.5 then
            lastPrint = os.clock()
            EatGrass.debug = string.format("t=%.1f food=%s st=%s", elapsed, f and string.format("%.1f", f) or "?", getState())
            print("[Eat] " .. EatGrass.debug)
        end
        if elapsed < Config.eatGrass.minEatSeconds then
        elseif elapsed >= Config.eatGrass.maxEatSeconds then break
        elseif hadInc then
        elseif (os.clock() - lastIncT) >= Config.eatGrass.eatTimeout then break end
    end
    exitEating(); setLock(false)
    print(string.format("[Eat] end food=%.1f hadIncrease=%s", getFood() or -1, tostring(hadInc)))
    if hadInc then egAddGood(startPos) end
    return hadInc
end
function EatGrass.tryEatOnce()
    if egAtGrass() then return egEat() end
    local s = egPickSpot()
    if s then
        moveToward(s.pos, 20, "Sprinting", 26, Config.eatGrass.reachDist)
        if egAtGrass() then return egEat() end
    end
    return false
end
function EatGrass.start()
    if EatGrass.enabled then return end
    EatGrass.enabled = true
    egAddSpot(Config.waypoints.Grass)
    EatGrass.thread = task.spawn(function()
        local lastScan = 0
        while EatGrass.enabled do
            local hrp = getHRP()
            if not hrp then task.wait(0.5) continue end
            if egAtGrass() then
                local ok = egEat()
                egMarkUsed(hrp.Position)
                if not ok then
                    local ang = math.random() * math.pi * 2
                    moveToward(hrp.Position + Vector3.new(math.cos(ang),0,math.sin(ang))*18, 4, "Sprinting", 26, Config.eatGrass.reachDist)
                end
                task.wait(0.3)
            else
                if os.clock() - lastScan > 3 then egAddSpot(hrp.Position); lastScan = os.clock() end
                local s = egPickSpot()
                if s then moveToward(s.pos, 20, "Sprinting", 26, Config.eatGrass.reachDist)
                else
                    local ang = math.random() * math.pi * 2
                    moveToward(hrp.Position + Vector3.new(math.cos(ang),0,math.sin(ang))*30, 6, "Sprinting", 26, Config.eatGrass.reachDist)
                end
            end
            task.wait(0.25)
        end
        stopMove(); setLock(false)
    end)
end
function EatGrass.stop()
    EatGrass.enabled = false
    if EatGrass.thread then task.cancel(EatGrass.thread); EatGrass.thread = nil end
    stopMove(); setLock(false); exitEating()
end

-- ===== Drink Water =====
local DrinkWater = { enabled = false, spots = {}, good = {}, thread = nil, debug = "" }
local function dwWaterBelow(pos, h)
    local ok, res = pcall(function() return CanEatDrink.IsWaterBelow(pos, h) end)
    return ok and res == true
end
local function dwUnderHead()
    local c, head = getChar(), getHead()
    if not c or not head then return false end
    local h = c:GetExtentsSize().Y
    if dwWaterBelow(head.Position, h) then return true end
    local look = head.CFrame.LookVector
    local front = head.Position + Vector3.new(look.X,0,look.Z).Unit * 2
    return dwWaterBelow(front, h)
end
local function dwFindShore(maxR)
    local c, hrp = getChar(), getHRP()
    if not c or not hrp then return nil end
    local h = c:GetExtentsSize().Y
    local myPos = hrp.Position
    for r = 5, maxR or 60, 5 do
        for a = 0, 15 do
            local ang = a/16*math.pi*2
            local p = Vector3.new(myPos.X + math.cos(ang)*r, myPos.Y, myPos.Z + math.sin(ang)*r)
            if dwWaterBelow(p + Vector3.new(0, h*0.5, 0), h) then return p, r end
        end
    end
    return nil
end
local function dwAddSpot(pos)
    if not pos then return end
    if #DrinkWater.spots >= Config.drinkWater.maxSpots then return end
    for _, s in ipairs(DrinkWater.spots) do if distFlat(s.pos, pos) < 10 then return end end
    table.insert(DrinkWater.spots, {pos = Vector3.new(pos.X, pos.Y, pos.Z), usedAt = 0})
end
local function dwMarkUsed(pos)
    for _, s in ipairs(DrinkWater.spots) do
        if distFlat(s.pos, pos) < 10 then s.usedAt = os.clock(); return end
    end
    table.insert(DrinkWater.spots, {pos = Vector3.new(pos.X, pos.Y, pos.Z), usedAt = os.clock()})
end
local function dwAddGood(pos)
    for _, gp in ipairs(DrinkWater.good) do if distFlat(gp, pos) < 8 then return end end
    table.insert(DrinkWater.good, Vector3.new(pos.X, pos.Y, pos.Z))
    print("[Drink] saved good spot:", tostring(pos))
end
local function dwPickSpot()
    local hrp = getHRP(); if not hrp then return nil end
    local now = os.clock()
    local best, bd = nil, 1e9
    for _, gp in ipairs(DrinkWater.good) do
        local d = distFlat(gp, hrp.Position)
        if d < bd and d > Config.drinkWater.reachDist then bd = d; best = {pos = gp} end
    end
    if best then return best end
    for _, s in ipairs(DrinkWater.spots) do
        if (now - s.usedAt) >= Config.drinkWater.spotCooldown then
            local d = distFlat(s.pos, hrp.Position)
            if d < bd and d > Config.drinkWater.reachDist then bd = d; best = s end
        end
    end
    return best
end
local function dwDrink()
    local c = getChar(); if not c then return false end
    stopMove(); setLock(true)
    local startW = getWater() or 0
    local lastW = startW
    local startT = os.clock()
    local lastIncT = startT
    local hadInc = false
    local startPos = getHRP().Position
    print(string.format("[Drink] start water=%.1f state=%s", startW, getState()))
    if foodRemote then pcall(function() foodRemote:FireServer("Water") end) end
    tapKey(Enum.KeyCode.E)
    local lastPrint = 0
    while true do
        task.wait(0.2)
        local elapsed = os.clock() - startT
        local w = getWater()
        if w and w > lastW + 0.1 then lastW = w; lastIncT = os.clock(); hadInc = true end
        if os.clock() - lastPrint >= 0.5 then
            lastPrint = os.clock()
            DrinkWater.debug = string.format("t=%.1f water=%s st=%s", elapsed, w and string.format("%.1f", w) or "?", getState())
            print("[Drink] " .. DrinkWater.debug)
        end
        if elapsed < Config.drinkWater.minDrinkSeconds then
        elseif elapsed >= Config.drinkWater.maxDrinkSeconds then break
        elseif hadInc then
        elseif (os.clock() - lastIncT) >= Config.drinkWater.drinkTimeout then break end
    end
    exitEating(); setLock(false)
    print(string.format("[Drink] end water=%.1f hadIncrease=%s", getWater() or -1, tostring(hadInc)))
    if hadInc then dwAddGood(startPos) end
    return hadInc
end
function DrinkWater.tryDrinkOnce()
    if dwUnderHead() then return dwDrink() end
    local shore = dwFindShore(Config.drinkWater.scanRadius)
    if shore then
        moveToward(shore, Config.drinkWater.searchTime, "Sprinting", 26, Config.drinkWater.reachDist)
        if dwUnderHead() then return dwDrink() end
    end
    local s = dwPickSpot()
    if s then
        moveToward(s.pos, Config.drinkWater.searchTime, "Sprinting", 26, Config.drinkWater.reachDist)
        if dwUnderHead() then return dwDrink() end
    end
    return false
end
function DrinkWater.start()
    if DrinkWater.enabled then return end
    DrinkWater.enabled = true
    dwAddSpot(Config.waypoints.Water)
    DrinkWater.thread = task.spawn(function()
        local lastScan = 0
        while DrinkWater.enabled do
            local hrp = getHRP()
            if not hrp then task.wait(0.5) continue end
            if dwUnderHead() then
                local ok = dwDrink()
                dwMarkUsed(hrp.Position)
                if not ok then
                    local ang = math.random() * math.pi * 2
                    moveToward(hrp.Position + Vector3.new(math.cos(ang),0,math.sin(ang))*14, 4, "Sprinting", 26, Config.drinkWater.reachDist)
                end
                task.wait(0.3)
            else
                if os.clock() - lastScan > 3 then dwAddSpot(hrp.Position); lastScan = os.clock() end
                local shore, sd = dwFindShore(Config.drinkWater.scanRadius)
                if shore then
                    moveToward(shore, Config.drinkWater.searchTime, "Sprinting", 26, Config.drinkWater.reachDist)
                else
                    local s = dwPickSpot()
                    if s then moveToward(s.pos, Config.drinkWater.searchTime, "Sprinting", 26, Config.drinkWater.reachDist)
                    else
                        local ang = math.random() * math.pi * 2
                        moveToward(hrp.Position + Vector3.new(math.cos(ang),0,math.sin(ang))*30, 6, "Sprinting", 26, Config.drinkWater.reachDist)
                    end
                end
            end
            task.wait(0.25)
        end
        stopMove(); setLock(false)
    end)
end
function DrinkWater.stop()
    DrinkWater.enabled = false
    if DrinkWater.thread then task.cancel(DrinkWater.thread); DrinkWater.thread = nil end
    stopMove(); setLock(false); exitEating()
end

-- ===== Move / Sneak / Rest =====
local MSR = { enabled = false, thread = nil, board = { rows = {} }, current = nil, lastProgress = {}, lastSwitch = 0 }
local function msrDoMove()
    local hrp = getHRP(); if not hrp then return end
    moveToward(hrp.Position + hrp.CFrame.LookVector * 40, 3, "Sprinting", 28, 6)
end
local function msrDoSneak()
    local hrp = getHRP(); if not hrp then return end
    tapKey(Enum.KeyCode.C); task.wait(0.15)
    moveToward(hrp.Position + hrp.CFrame.LookVector * 16, 3, "Sneaking", 6, 6)
    tapKey(Enum.KeyCode.C)
end
local function msrDoRest()
    stopMove(); setState("Idling")
    tapKey(Enum.KeyCode.R); task.wait(0.3)
    local t0 = os.clock()
    local lastP, lastPT = -1, t0
    local maxT = 30
    while os.clock() - t0 < maxT do
        local c = getChar(); if not c then break end
        local st, sub = c:GetAttribute("MovementState"), c:GetAttribute("SubState")
        if st ~= "Resting" and sub ~= "Resting" and st ~= "Sleeping" then
            tapKey(Enum.KeyCode.R); task.wait(0.3)
        end
        if MSR.current and MSR.current.id ~= "Rest" and MSR.current.id ~= "Sleep" then break end
        if MSR.current then
            local p = math.floor(MSR.current.progress or 0)
            if p >= (MSR.current.target or 999) then break end
            if p ~= lastP then lastP = p; lastPT = os.clock() else if os.clock() - lastPT > 8 then break end end
        end
        task.wait(0.5)
    end
    tapKey(Enum.KeyCode.R); task.wait(0.2); setState("Idling")
end
local function msrPick()
    for _, r in ipairs(MSR.board.rows) do
        if not r.done then
            local id = r.id
            if id == "Move" or id == "Travel" or id == "Sneak" or id == "Rest" or id == "Sleep" then
                return r
            end
        end
    end
    return nil
end
if qte and snap then
    qte.OnClientEvent:Connect(function(kind, payload)
        if kind == "State" and type(payload) == "table" then
            local d = snap.Decode(payload)
            if d then MSR.board.rows = d.rows end
        end
    end)
end
function MSR.start()
    if MSR.enabled then return end
    MSR.enabled = true
    MSR.thread = task.spawn(function()
        MSR.lastSwitch = os.clock()
        while MSR.enabled do
            local row = msrPick()
            MSR.current = row
            local now = os.clock()
            if row then
                local key = row.id
                local p = math.floor(row.progress or 0)
                if MSR.lastProgress[key] ~= p then MSR.lastProgress[key] = p; MSR.lastSwitch = now
                elseif now - MSR.lastSwitch > 15 then
                    MSR.lastSwitch = now
                    local idx = row.index or 1
                    table.remove(MSR.board.rows, idx)
                    table.insert(MSR.board.rows, row)
                end
                if row.id == "Sneak" then msrDoSneak()
                elseif row.id == "Rest" or row.id == "Sleep" then msrDoRest()
                else msrDoMove() end
            else task.wait(0.5) end
            task.wait(0.25)
        end
        stopMove()
    end)
end
function MSR.stop()
    MSR.enabled = false
    if MSR.thread then task.cancel(MSR.thread); MSR.thread = nil end
    stopMove()
end

-- ===== Combat Aura =====
local Combat = { enabled = false, thread = nil, oldPose = nil, hooked = false, multiplier = Config.combat.sizeMultiplier }
local profileMod = require(RS.AnimalGameFrameworkShared.Hitboxes.Profile)
local function combatApplyHook()
    if Combat.hooked then return end
    Combat.oldPose = profileMod.Pose
    profileMod.Pose = function(def, anchor, scale)
        local cf, size = Combat.oldPose(def, anchor, scale)
        if Combat.enabled and Combat.multiplier > 1 then
            return cf, size * Combat.multiplier
        end
        return cf, size
    end
    Combat.hooked = true
    print("[Aura] Profile.Pose hooked x" .. Combat.multiplier)
end
local function combatRemoveHook()
    if Combat.hooked and Combat.oldPose then
        profileMod.Pose = Combat.oldPose
        Combat.hooked = false
        print("[Aura] Profile.Pose restored")
    end
end
function Combat.setMultiplier(n)
    Combat.multiplier = n
end
function Combat.start()
    if Combat.enabled then return end
    Combat.enabled = true
    combatApplyHook()
    Combat.thread = task.spawn(function()
        while Combat.enabled do
            local c = getChar()
            if c then pcall(function()
                c:SetAttribute("BasicAttackOnCooldown", nil)
                c:SetAttribute("BasicAttacksDisabled", nil)
            end) end
            if fwMod and fwMod.TriggerBasicAttack then pcall(function() fwMod.TriggerBasicAttack() end) end
            task.wait(Config.combat.interval)
        end
    end)
end
function Combat.stop()
    Combat.enabled = false
    if Combat.thread then task.cancel(Combat.thread); Combat.thread = nil end
    combatRemoveHook()
end

-- ===== Infinite Stamina (Stamina only) =====
local Stamina = { enabled = false, thread = nil }
local statsMod = nil
pcall(function()
    local ps = LP:FindFirstChild("PlayerScripts")
    local fw = ps and ps:FindFirstChild("AnimalGameFramework", true)
    local sh = fw and fw:FindFirstChild("StatsHandler")
    if sh then statsMod = require(sh) end
end)
function Stamina.start()
    if Stamina.enabled then return end
    Stamina.enabled = true
    Stamina.thread = task.spawn(function()
        while Stamina.enabled do
            local c = getChar()
            if c then
                pcall(function() c:SetAttribute("Stamina", Config.stamina.value) end)
                if statsMod and statsMod.SetStatAsync then
                    pcall(function() statsMod.SetStatAsync("Stamina", Config.stamina.value) end)
                end
                pcall(function() c:SetAttribute("StaminaDrainOverride", 0) end)
            end
            task.wait(Config.stamina.interval)
        end
    end)
end
function Stamina.stop()
    Stamina.enabled = false
    if Stamina.thread then task.cancel(Stamina.thread); Stamina.thread = nil end
end

-- ===== Auto Full Tasks =====
local AutoAll = { enabled = false, thread = nil, board = { rows = {} }, current = nil, lastProgress = {}, lastSwitch = 0 }
if qte and snap then
    qte.OnClientEvent:Connect(function(kind, payload)
        if kind == "State" and type(payload) == "table" then
            local d = snap.Decode(payload)
            if d then AutoAll.board.rows = d.rows end
        end
    end)
end
local function autoPick()
    for _, r in ipairs(AutoAll.board.rows) do
        if not r.done then return r end
    end
    return nil
end
local function autoDoAttack()
    local c = getChar()
    if c then pcall(function()
        c:SetAttribute("BasicAttackOnCooldown", nil)
        c:SetAttribute("BasicAttacksDisabled", nil)
    end) end
    for i = 1, 12 do
        if not AutoAll.enabled then break end
        if fwMod and fwMod.TriggerBasicAttack then pcall(function() fwMod.TriggerBasicAttack() end) end
        task.wait(0.25)
    end
end
local function autoDoSpecial()
    for i = 1, 6 do
        if not AutoAll.enabled then break end
        if fwMod and fwMod.TriggerSpecialAttack then pcall(function() fwMod.TriggerSpecialAttack() end) end
        task.wait(0.6)
    end
end
local function autoDoEmote()
    tapKey(Enum.KeyCode.Q); task.wait(0.35)
    tapKey(Enum.KeyCode.One); task.wait(0.3)
    tapKey(Enum.KeyCode.Q); task.wait(0.3)
end
local function autoDispatch(row)
    local id = row.id
    if id == "Move" or id == "Travel" or id == "Charge" or id == "Fly" then
        msrDoMove()
    elseif id == "Sneak" then
        msrDoSneak()
    elseif id == "Rest" or id == "Sleep" then
        msrDoRest()
    elseif id == "EatFood" or id == "EatMeat" or id == "EatGrass" or id == "EatLeaves" or id == "EatBamboo" then
        EatGrass.tryEatOnce()
    elseif id == "Drink" or id == "Swim" or id == "SwimFast" then
        DrinkWater.tryDrinkOnce()
    elseif id == "Call" then
        autoDoEmote()
    elseif id == "Attack" then
        autoDoAttack()
    elseif id == "Special" or id == "Spit" or id == "Spout" then
        autoDoSpecial()
    end
end
function AutoAll.start()
    if AutoAll.enabled then return end
    AutoAll.enabled = true
    AutoAll.thread = task.spawn(function()
        AutoAll.lastSwitch = os.clock()
        while AutoAll.enabled do
            local row = autoPick()
            AutoAll.current = row
            local now = os.clock()
            if row then
                local key = row.id
                local p = math.floor(row.progress or 0)
                if AutoAll.lastProgress[key] ~= p then AutoAll.lastProgress[key] = p; AutoAll.lastSwitch = now
                elseif now - AutoAll.lastSwitch > 25 then
                    AutoAll.lastSwitch = now
                    local idx = row.index or 1
                    table.remove(AutoAll.board.rows, idx)
                    table.insert(AutoAll.board.rows, row)
                end
                autoDispatch(row)
            else task.wait(0.5) end
            task.wait(0.3)
        end
        stopMove()
    end)
end
function AutoAll.stop()
    AutoAll.enabled = false
    if AutoAll.thread then task.cancel(AutoAll.thread); AutoAll.thread = nil end
    stopMove()
end

-- ===== Dollarware UI =====
local uiLoader = loadstring(game:HttpGet("https://raw.githubusercontent.com/topitbopit/dollarware/main/library.lua"))
local ui = uiLoader({
    rounding = false,
    theme = Config.theme,
    smoothDragging = false,
})
ui.autoDisableToggles = true

local window = ui.newWindow({
    text = Config.name .. " — " .. Config.credit,
    resize = true,
    size = Vector2.new(560, 420),
})

-- Combat
local combatMenu = window:addMenu({ text = "Combat" })
do
    local sec = combatMenu:addSection({ text = "Aura", side = "left" })
    local t = sec:addToggle({ text = "Aura Kill", state = false })
    t:bindToEvent("onToggle", function(s)
        if s then Combat.start() else Combat.stop() end
    end)
    sec:addSlider({ text = "Hitbox Multiplier", min = 2, max = 50, step = 1, val = Config.combat.sizeMultiplier }, function(v)
        Config.combat.sizeMultiplier = v
        Combat.setMultiplier(v)
        persist()
    end)
    sec:addSlider({ text = "Attack Cooldown", min = 0.05, max = 2, step = 0.05, val = Config.combat.interval }, function(v)
        Config.combat.interval = v
        persist()
    end)
end

-- Tasks
local tasksMenu = window:addMenu({ text = "Tasks" })
do
    local sec = tasksMenu:addSection({ text = "All Tasks", side = "left" })
    local autoAllToggle = sec:addToggle({ text = "Auto Full Tasks", state = false })
    autoAllToggle:bindToEvent("onToggle", function(s)
        if s then
            if MSR.enabled then MSR.stop() end
            if EatGrass.enabled then EatGrass.stop() end
            if DrinkWater.enabled then DrinkWater.stop() end
            AutoAll.start()
        else
            AutoAll.stop()
        end
    end)

    local secM = tasksMenu:addSection({ text = "Move / Sneak / Rest", side = "left" })
    local t1 = secM:addToggle({ text = "Auto Move/Sneak/Rest", state = false })
    t1:bindToEvent("onToggle", function(s)
        if s then
            if AutoAll.enabled then AutoAll.stop() end
            MSR.start()
        else MSR.stop() end
    end)

    local sec2 = tasksMenu:addSection({ text = "Food / Water", side = "right" })
    local t2 = sec2:addToggle({ text = "Eat Grass", state = false })
    t2:bindToEvent("onToggle", function(s)
        if s then
            if AutoAll.enabled then AutoAll.stop() end
            EatGrass.start()
        else EatGrass.stop() end
    end)
    local t3 = sec2:addToggle({ text = "Drink Water", state = false })
    t3:bindToEvent("onToggle", function(s)
        if s then
            if AutoAll.enabled then AutoAll.stop() end
            DrinkWater.start()
        else DrinkWater.stop() end
    end)
end

-- Stats
local statsMenu = window:addMenu({ text = "Stats" })
do
    local sec = statsMenu:addSection({ text = "Stats", side = "left" })
    local t = sec:addToggle({ text = "Infinite Stamina", state = false })
    t:bindToEvent("onToggle", function(s)
        if s then Stamina.start() else Stamina.stop() end
    end)
end

-- Settings (Color Picker live try)
local settingsMenu = window:addMenu({ text = "Settings" })
do
    local sec = settingsMenu:addSection({ text = "Appearance", side = "left" })

    local function tryApplyColor(color)
        local applied = false
        local candidates = {
            "setThemeColor", "setAccentColor", "setPrimaryColor",
            "setColor", "setTheme", "changeTheme", "setThemeColor3"
        }
        for _, name in ipairs(candidates) do
            if type(ui[name]) == "function" then
                local ok = pcall(function() ui[name](color) end)
                if ok then applied = true; break end
            end
        end
        if not applied then
            local props = {"ThemeColor", "AccentColor", "PrimaryColor", "Color"}
            for _, prop in ipairs(props) do
                local ok = pcall(function() ui[prop] = color end)
                if ok then applied = true; break end
            end
        end
        return applied
    end

    local initColor = Config.accentColor or Color3.fromRGB(255, 60, 90)
    sec:addColorPicker({ text = "Theme Color", color = initColor }, function(newColor)
        pcall(function()
            Config.accentColor = newColor
            persist()
            local ok = tryApplyColor(newColor)
            if ok then
                ui.notify({ title = "Theme", message = "Color applied live", duration = 3 })
            else
                ui.notify({ title = "Theme", message = "Color saved (reload if needed)", duration = 4 })
            end
        end)
    end)

    sec:addButton({ text = "Print UI API", style = "small" }, function()
        local keys = {}
        for k, v in pairs(ui) do
            table.insert(keys, k .. ":" .. type(v))
        end
        table.sort(keys)
        print("[UI API] " .. table.concat(keys, " | "))
        ui.notify({ title = "UI API", message = "Printed to console", duration = 3 })
    end)
end

ui.notify({ title = Config.name, message = Config.credit, duration = 5 })
print("[fe8eWe8e] loaded — " .. Config.credit)
