-- dino-life/config.lua
return {
    name = "fe8eWe8e",
    credit = "made by fe8e and deepseek",
    waypoints = {
        Grass = Vector3.new(-116.119, 53.582, -263.855),
        Water = Vector3.new(-228.466, 30.326, -190.373),
    },
    eatGrass = {
        minEatSeconds = 5.5,
        maxEatSeconds = 8.0,
        eatTimeout = 4.0,
        reachDist = 6,
    },
    drinkWater = {
        minDrinkSeconds = 5.5,
        maxDrinkSeconds = 8.0,
        drinkTimeout = 4.0,
        reachDist = 6,
    },
    combat = {
        sizeMultiplier = 12,
        interval = 0.1,
    },
    stamina = {
        interval = 0.05,
        value = 100,
    },
    protection = {
        interval = 0.1,
    },
}