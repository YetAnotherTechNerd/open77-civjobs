-- Shared wholesale and retail catalogue for Street Food, Boutique & Stylist, and Industrial tracks.
-- All garment records are verified flags = 7 (male + female + selectable) entries from open77_appearance/server/catalog.lua.

CivJobsCatalogue = CivJobsCatalogue or {}

CivJobsCatalogue.ingredients = {
    {
        id = "ing_ramen_pack",
        itemType = "ingredient",
        label = "Synthetic Ramen & Broth Crate",
        category = "streetfood",
        unitsPerCrate = 10,
        wholesalePrice = 120,
        defaultRetail = 25,
        minPrice = 15,
        maxPrice = 65,
        tags = { "hot", "noodles", "watson" },
    },
    {
        id = "ing_yakitori_skewers",
        itemType = "ingredient",
        label = "Synth-Protein Yakitori Crate",
        category = "streetfood",
        unitsPerCrate = 12,
        wholesalePrice = 150,
        defaultRetail = 30,
        minPrice = 18,
        maxPrice = 75,
        tags = { "grill", "protein", "kabuki" },
    },
    {
        id = "ing_scop_tacos",
        itemType = "ingredient",
        label = "Spiced Scop Tortilla Crate",
        category = "streetfood",
        unitsPerCrate = 12,
        wholesalePrice = 110,
        defaultRetail = 22,
        minPrice = 12,
        maxPrice = 60,
        tags = { "street", "spicy", "heywood" },
    },
    {
        id = "ing_nicola_syrup",
        itemType = "ingredient",
        label = "NiCola & Matcha Syrup Case",
        category = "streetfood",
        unitsPerCrate = 16,
        wholesalePrice = 100,
        defaultRetail = 18,
        minPrice = 10,
        maxPrice = 50,
        tags = { "drink", "caffeine" },
    },
}

CivJobsCatalogue.dishes = {
    {
        id = "dish_kabuki_ramen",
        label = "Kabuki Midnight Ramen",
        ingredientId = "ing_ramen_pack",
        ingredientUnits = 1,
        minPrice = 25,
        maxPrice = 120,
        defaultPrice = 55,
        needs = { hunger = 35, thirst = 12 },
    },
    {
        id = "dish_charcoal_yakitori",
        label = "Charcoal Yakitori Skewers",
        ingredientId = "ing_yakitori_skewers",
        ingredientUnits = 1,
        minPrice = 30,
        maxPrice = 140,
        defaultPrice = 65,
        needs = { hunger = 40, thirst = 0 },
    },
    {
        id = "dish_vista_tacos",
        label = "Vista del Rey Scop Tacos",
        ingredientId = "ing_scop_tacos",
        ingredientUnits = 1,
        minPrice = 20,
        maxPrice = 100,
        defaultPrice = 45,
        needs = { hunger = 30, thirst = 0 },
    },
    {
        id = "dish_iced_nicola",
        label = "Iced NiCola Matcha Fizz",
        ingredientId = "ing_nicola_syrup",
        ingredientUnits = 1,
        minPrice = 15,
        maxPrice = 80,
        defaultPrice = 32,
        needs = { hunger = 0, thirst = 38 },
    },
}

CivJobsCatalogue.garments = {
    { id = "Items.Cap_01_basic_01",            itemType = "garment", slot = "Head",       label = "Street Cap (Graphite)",        style = "streetwear", wholesalePrice = 45,  defaultRetail = 95,  minPrice = 60,  maxPrice = 250, unitsPerCrate = 4 },
    { id = "Items.Cap_01_basic_02",            itemType = "garment", slot = "Head",       label = "Street Cap (Crimson)",         style = "streetwear", wholesalePrice = 48,  defaultRetail = 100, minPrice = 60,  maxPrice = 250, unitsPerCrate = 4 },
    { id = "Items.Hat_01_basic_01",            itemType = "garment", slot = "Head",       label = "Kabuki Field Hat (Slate)",     style = "nomad",      wholesalePrice = 55,  defaultRetail = 115, minPrice = 70,  maxPrice = 280, unitsPerCrate = 4 },
    { id = "Items.Hat_01_basic_02",            itemType = "garment", slot = "Head",       label = "Kabuki Field Hat (Ochre)",     style = "nomad",      wholesalePrice = 55,  defaultRetail = 115, minPrice = 70,  maxPrice = 280, unitsPerCrate = 4 },
    { id = "Items.Glasses_01_basic_01",        itemType = "garment", slot = "Face",       label = "Optic Shades (Amber)",         style = "kitsch",     wholesalePrice = 60,  defaultRetail = 130, minPrice = 80,  maxPrice = 320, unitsPerCrate = 4 },
    { id = "Items.Glasses_01_basic_02",        itemType = "garment", slot = "Face",       label = "Optic Shades (Cyan)",          style = "kitsch",     wholesalePrice = 65,  defaultRetail = 135, minPrice = 80,  maxPrice = 320, unitsPerCrate = 4 },
    { id = "Items.Corporate_01_Set_Glasses",   itemType = "garment", slot = "Face",       label = "Arasaka Plaza Specs",          style = "corpo",      wholesalePrice = 110, defaultRetail = 240, minPrice = 150, maxPrice = 550, unitsPerCrate = 2 },
    { id = "Items.TShirt_01_basic_01",         itemType = "garment", slot = "InnerChest", label = "Watson Cotton Tee (Carbon)",   style = "streetwear", wholesalePrice = 35,  defaultRetail = 75,  minPrice = 45,  maxPrice = 180, unitsPerCrate = 6 },
    { id = "Items.TShirt_01_basic_02",         itemType = "garment", slot = "InnerChest", label = "Watson Cotton Tee (Signal)",   style = "streetwear", wholesalePrice = 35,  defaultRetail = 75,  minPrice = 45,  maxPrice = 180, unitsPerCrate = 6 },
    { id = "Items.Shirt_01_basic_01",          itemType = "garment", slot = "InnerChest", label = "Japantown Collar Shirt",       style = "neokitsch",  wholesalePrice = 70,  defaultRetail = 150, minPrice = 95,  maxPrice = 350, unitsPerCrate = 4 },
    { id = "Items.Shirt_01_basic_02",          itemType = "garment", slot = "InnerChest", label = "Westbrook Linen Shirt",        style = "neokitsch",  wholesalePrice = 75,  defaultRetail = 160, minPrice = 95,  maxPrice = 350, unitsPerCrate = 4 },
    { id = "Items.Corporate_01_Set_FormalShirt", itemType = "garment", slot = "InnerChest", label = "Executive Silk Dress Shirt", style = "corpo",      wholesalePrice = 140, defaultRetail = 310, minPrice = 190, maxPrice = 700, unitsPerCrate = 2 },
    { id = "Items.Jacket_01_basic_01",         itemType = "garment", slot = "OuterChest", label = "Edgerunner Bomber (Matte)",    style = "streetwear", wholesalePrice = 150, defaultRetail = 320, minPrice = 200, maxPrice = 720, unitsPerCrate = 2 },
    { id = "Items.Jacket_01_basic_02",         itemType = "garment", slot = "OuterChest", label = "Edgerunner Bomber (Cobalt)",   style = "streetwear", wholesalePrice = 155, defaultRetail = 330, minPrice = 200, maxPrice = 720, unitsPerCrate = 2 },
    { id = "Items.Vest_01_basic_01",           itemType = "garment", slot = "OuterChest", label = "Utility Street Vest",          style = "entropism",  wholesalePrice = 110, defaultRetail = 230, minPrice = 140, maxPrice = 520, unitsPerCrate = 3 },
    { id = "Items.Coat_01_basic_01",           itemType = "garment", slot = "OuterChest", label = "Rain-Shell Trench (Charcoal)", style = "neomilitarism", wholesalePrice = 190, defaultRetail = 420, minPrice = 260, maxPrice = 920, unitsPerCrate = 2 },
    { id = "Items.Coat_01_basic_02",           itemType = "garment", slot = "OuterChest", label = "Rain-Shell Trench (Ivory)",    style = "neokitsch",  wholesalePrice = 210, defaultRetail = 460, minPrice = 280, maxPrice = 980, unitsPerCrate = 2 },
    { id = "Items.Pants_01_basic_01",          itemType = "garment", slot = "Legs",       label = "Cargo Joggers (Obsidian)",     style = "streetwear", wholesalePrice = 80,  defaultRetail = 175, minPrice = 110, maxPrice = 390, unitsPerCrate = 4 },
    { id = "Items.Pants_01_basic_02",          itemType = "garment", slot = "Legs",       label = "Cargo Joggers (Ash)",          style = "streetwear", wholesalePrice = 80,  defaultRetail = 175, minPrice = 110, maxPrice = 390, unitsPerCrate = 4 },
    { id = "Items.Corporate_01_Set_Pants",     itemType = "garment", slot = "Legs",       label = "Executive Tailored Slacks",    style = "corpo",      wholesalePrice = 145, defaultRetail = 320, minPrice = 200, maxPrice = 720, unitsPerCrate = 2 },
    { id = "Items.CasualShoes_01_basic_01",    itemType = "garment", slot = "Feet",       label = "Neon-Trim Sneakers",           style = "kitsch",     wholesalePrice = 65,  defaultRetail = 140, minPrice = 90,  maxPrice = 320, unitsPerCrate = 4 },
    { id = "Items.Boots_01_basic_01",          itemType = "garment", slot = "Feet",       label = "Reinforced Work Boots",        style = "entropism",  wholesalePrice = 95,  defaultRetail = 205, minPrice = 130, maxPrice = 460, unitsPerCrate = 3 },
    { id = "Items.FormalShoes_01_basic_01",    itemType = "garment", slot = "Feet",       label = "Corpo Plaza Loafers",          style = "corpo",      wholesalePrice = 130, defaultRetail = 280, minPrice = 180, maxPrice = 620, unitsPerCrate = 2 },
}

CivJobsCatalogue.tools = {
    { id = "tool_cutting_torch", label = "Plasma Cutting Torch", maxDurability = 100, wearPerUse = 8 },
    { id = "tool_crowbar",       label = "Reinforced Prybar",    maxDurability = 100, wearPerUse = 5 },
    { id = "tool_diag_kit",      label = "NetGrid Diagnostic Kit", maxDurability = 100, wearPerUse = 4 },
}

local indexByKey = {}
for _, item in ipairs(CivJobsCatalogue.ingredients) do
    indexByKey["ingredient:" .. item.id] = item
end
for _, item in ipairs(CivJobsCatalogue.garments) do
    indexByKey["garment:" .. item.id] = item
end

function CivJobsCatalogue.findWholesaleItem(itemType, itemId)
    if type(itemType) ~= "string" or type(itemId) ~= "string" then
        return nil
    end
    return indexByKey[itemType .. ":" .. itemId]
end

function CivJobsCatalogue.queryWholesale(category, filters, page, pageSize)
    local source = {}
    if category == "streetfood" or category == "ingredient" then
        source = CivJobsCatalogue.ingredients
    elseif category == "stylist" or category == "garment" then
        source = CivJobsCatalogue.garments
    else
        for _, v in ipairs(CivJobsCatalogue.ingredients) do source[#source + 1] = v end
        for _, v in ipairs(CivJobsCatalogue.garments) do source[#source + 1] = v end
    end

    local f = type(filters) == "table" and filters or {}
    local search = type(f.search) == "string" and f.search:lower() or ""
    local slotFilter = type(f.slot) == "string" and f.slot ~= "" and f.slot or nil
    local styleFilter = type(f.style) == "string" and f.style ~= "" and f.style or nil

    local filtered = {}
    for _, entry in ipairs(source) do
        local match = true
        if slotFilter and entry.slot ~= slotFilter then
            match = false
        end
        if match and styleFilter and entry.style ~= styleFilter then
            match = false
        end
        if match and search ~= "" then
            local hay = ((entry.label or "") .. " " .. (entry.id or "") .. " " .. (entry.style or "")):lower()
            if not hay:find(search, 1, true) then
                match = false
            end
        end
        if match then
            filtered[#filtered + 1] = entry
        end
    end

    return CivJobsUtil.paginate(filtered, page or 1, math.min(tonumber(pageSize) or 64, 64))
end
