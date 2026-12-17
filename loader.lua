-- fe8eWe8e — made by fe8e and deepseek
-- loader.lua

local BASE = "https://raw.githubusercontent.com/Faisalueu/dino-life/main/"

local function loadModule(path)
    local ok, src = pcall(function()
        return game:HttpGet(BASE .. path)
    end)
    if not ok or not src then
        warn("[fe8eWe8e] failed to fetch: " .. path)
        return nil
    end
    local fn, err = loadstring(src)
    if not fn then
        warn("[fe8eWe8e] loadstring error (" .. path .. "): " .. tostring(err))
        return nil
    end
    local ok2, res = pcall(fn)
    if not ok2 then
        warn("[fe8eWe8e] module error (" .. path .. "): " .. tostring(res))
        return nil
    end
    return res
end

local Config = loadModule("modules/config.lua")
if not Config then
    warn("[fe8eWe8e] config missing — abort")
    return
end
Config.base = BASE

-- Dollarware UI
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

-- تحميل الموديولات
local Modules = {
    eat_grass = loadModule("modules/eat_grass.lua"),
    drink_water = loadModule("modules/drink_water.lua"),
    move_sneak_rest = loadModule("modules/move_sneak_rest.lua"),
    combat_aura = loadModule("modules/combat_aura.lua"),
    stamina = loadModule("modules/stamina.lua"),
}

local function initModule(name)
    local m = Modules[name]
    if not m then return nil end
    if m.init then
        local ok, err = pcall(m.init, Config)
        if not ok then warn("[fe8eWe8e] init " .. name .. ": " .. tostring(err)) end
    end
    return m
end

for name in pairs(Modules) do initModule(name) end

local function setModule(name, on)
    local m = Modules[name]
    if not m then return end
    if on then
        if m.start then pcall(m.start) end
    else
        if m.stop then pcall(m.stop) end
    end
end

-- ===== Menu: Combat =====
local combatMenu = window:addMenu({ text = "Combat" })
do
    local sec = combatMenu:addSection({ text = "Combat", side = "left" })
    local auraToggle = sec:addToggle({ text = "Aura Kill", state = false })
    auraToggle:bindToEvent("onToggle", function(state)
        setModule("combat_aura", state)
    end)
    sec:addSlider({ text = "Hitbox Multiplier", min = 2, max = 50, step = 1, val = Config.combat.sizeMultiplier }, function(v)
        Config.combat.sizeMultiplier = v
        if Modules.combat_aura and Modules.combat_aura.setMultiplier then
            Modules.combat_aura.setMultiplier(v)
        end
    end)
end

-- ===== Menu: Tasks =====
local tasksMenu = window:addMenu({ text = "Tasks" })
do
    local sec = tasksMenu:addSection({ text = "Move / Sneak / Rest", side = "left" })
    local msrToggle = sec:addToggle({ text = "Auto Move/Sneak/Rest", state = false })
    msrToggle:bindToEvent("onToggle", function(state)
        setModule("move_sneak_rest", state)
    end)

    local sec2 = tasksMenu:addSection({ text = "Food / Water", side = "right" })
    local eatToggle = sec2:addToggle({ text = "Eat Grass", state = false })
    eatToggle:bindToEvent("onToggle", function(state)
        setModule("eat_grass", state)
    end)
    local drinkToggle = sec2:addToggle({ text = "Drink Water", state = false })
    drinkToggle:bindToEvent("onToggle", function(state)
        setModule("drink_water", state)
    end)
end

-- ===== Menu: Stats =====
local statsMenu = window:addMenu({ text = "Stats" })
do
    local sec = statsMenu:addSection({ text = "Stats", side = "left" })
    local stamToggle = sec:addToggle({ text = "Infinite Stamina", state = false })
    stamToggle:bindToEvent("onToggle", function(state)
        setModule("stamina", state)
    end)
end

ui.notify({ title = Config.name, message = Config.credit, duration = 5 })
print("[fe8eWe8e] loaded — " .. Config.credit)
