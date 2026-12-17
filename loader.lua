-- fe8eWe8e — made by fe8e and deepseek
-- single-file version (Dollarware UI + all modules)

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local WS = game:GetService("Workspace")
local UIS = game:GetService("UserInputService")
local VIM = game:GetService("VirtualInputManager")
local LP = Players.LocalPlayer

-- ===== Config =====
local Config = {
    name = "fe8eWe8e",
    credit = "made by fe8e and deepseek",
    waypoints = {
        Grass = Vector3.new(-116.119, 53.582, -263.855),
        Water = Vector3.new(-228.466, 30.326, -190.373),
    },
    eatGrass = { minEatSeconds = 5.5, maxEatSeconds = 8.0, eatTimeout = 4.0, reachDist = 6, scanRadius = 60, spotCooldown = 60, maxSpots = 30 },
    drinkWater = { minDrinkSeconds = 5.5, maxDrinkSeconds = 8.0, drinkTimeout = 4.0, reachDist = 6, spotCooldown = 60, maxSpots = 30, scanRadius = 60, searchTime = 20 },
    combat = { sizeMultiplier = 12, interval = 0.1 },
    stamina = { interval = 0.05, value = 100 },
}

local foodRemote = RS:FindFirstChild("CanEatDrink.SetFoodTypeRemoteEvent", true)
local vegRemote = RS:FindFirstChild("VegetationEatingRemoteEvent", true)
local stateRemote = RS:FindFirstChild("SendCurrentStateToServerRemoteEvent", true)
local qte = RS:FindFirstChild("QuickTasksRemoteEvent", true)
local snap = nil
pcall(function() snap = require(RS.AnimalGameSharedCore.QuickTasks.Snapshot) end)
local EatApproachSearch = require(RS.AnimalGameFrameworkShared.EatApproachSearch)
local UtilsMod = require(RS.AnimalGameFrameworkShared.Utils)
local CanEatDrink = UtilsMod.CanEatDrink
local WaterAccessor = require(RS.AnimalGameSharedCore.WaterSurfaceAccessor)

local fwMod = nil
pcall(function()
    local ps = LP:FindFirstChild("PlayerScripts")
    local fw = ps and ps:FindFirstChild("AnimalGameFramework", true)
    if fw then fwMod = require(fw) end
end)

-- ===== Shared state =====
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

-- ===== Move hook (once) =====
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
        if f and f > lastFood + 0.1 then
            lastFood = f; lastIncT = os.clock(); hadInc = true
        end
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
                if s then
                    moveToward(s.pos, 20, "Sprinting", 26, Config.eatGrass.reachDist)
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
                    if s then
                        moveToward(s.pos, Config.drinkWater.searchTime, "Sprinting", 26, Config.drinkWater.reachDist)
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

-- ===== Move / Sneak / Rest (QuickTasks auto) =====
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
local function msrHandlers()
    return {
        Move = msrDoMove, Travel = msrDoMove,
        Sneak = msrDoSneak,
        Rest = msrDoRest, Sleep = msrDoRest,
    }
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
                local h = msrHandlers()[row.id]
                if h then pcall(h) end
            else
                task.wait(0.5)
            end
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

-- ===== Infinite Stamina =====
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
                for _, stat in ipairs({"Stamina","Oxygen","Food","Water"}) do
                    pcall(function() c:SetAttribute(stat, Config.stamina.value) end)
                end
                if statsMod and statsMod.SetStatAsync then
                    pcall(function() statsMod.SetStatAsync("Stamina", Config.stamina.value) end)
                    pcall(function() statsMod.SetStatAsync("Oxygen", Config.stamina.value) end)
                end
            end
            task.wait(Config.stamina.interval)
        end
    end)
end
function Stamina.stop()
    Stamina.enabled = false
    if Stamina.thread then task.cancel(Stamina.thread); Stamina.thread = nil end
end

-- ===== Dollarware UI =====
local uiLoader = loadstring(game:HttpGet("https://raw.githubusercontent.com/topitbopit/dollarware/main/library.lua"))
local ui = uiLoader({
    rounding = false,
    theme = "cherry",
    smoothDragging = false,
})
ui.autoDisableToggles = true

local window = ui.newWindow({
    text = Config.name .. " — " .. Config.credit,
    resize = true,
    size = Vector2.new(560, 420),
})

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
    end)
end

local tasksMenu = window:addMenu({ text = "Tasks" })
do
    local sec = tasksMenu:addSection({ text = "Move / Sneak / Rest", side = "left" })
    local t1 = sec:addToggle({ text = "Auto Move/Sneak/Rest", state = false })
    t1:bindToEvent("onToggle", function(s)
        if s then MSR.start() else MSR.stop() end
    end)
    local sec2 = tasksMenu:addSection({ text = "Food / Water", side = "right" })
    local t2 = sec2:addToggle({ text = "Eat Grass", state = false })
    t2:bindToEvent("onToggle", function(s)
        if s then EatGrass.start() else EatGrass.stop() end
    end)
    local t3 = sec2:addToggle({ text = "Drink Water", state = false })
    t3:bindToEvent("onToggle", function(s)
        if s then DrinkWater.start() else DrinkWater.stop() end
    end)
end

local statsMenu = window:addMenu({ text = "Stats" })
do
    local sec = statsMenu:addSection({ text = "Stats", side = "left" })
    local t = sec:addToggle({ text = "Infinite Stamina", state = false })
    t:bindToEvent("onToggle", function(s)
        if s then Stamina.start() else Stamina.stop() end
    end)
end

ui.notify({ title = Config.name, message = Config.credit, duration = 5 })
print("[fe8eWe8e] loaded — " .. Config.credit)
