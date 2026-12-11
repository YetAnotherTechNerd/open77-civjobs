-- Night City vendor zones, fixed stalls, docks, depots, and job dispatch hubs.
-- Coordinates flagged `measured = true` are walked Night City world coordinates verified against
-- open77-resources/rp (rp_shops, rp_zones, rp_streetfood, rp_salvage, rp_delamain).

CivJobsLocations = {
    vendorZones = {
        {
            id = "kabuki_market_plaza",
            label = "Kabuki Market Plaza",
            district = "Watson / Kabuki",
            shape = "circle",
            center = { x = -1191.30, y = 2006.88, z = 7.82 },
            radius = 70.0,
            maxTents = 6,
            allowedJobs = { streetfood = true, stylist = true },
            measured = true,
        },
        {
            id = "japantown_promenade",
            label = "Japantown Food & Style Promenade",
            district = "Westbrook / Japantown",
            shape = "circle",
            center = { x = -398.89, y = 715.85, z = 115.00 },
            radius = 45.0,
            maxTents = 6,
            allowedJobs = { streetfood = true, stylist = true },
            measured = true,
        },
        {
            id = "vista_del_rey_courtyard",
            label = "Afterlife Courtyard Plaza",
            district = "Watson / Little China",
            shape = "circle",
            center = { x = -1453.00, y = 1017.00, z = 16.60 },
            radius = 50.0,
            maxTents = 5,
            allowedJobs = { streetfood = true, stylist = true },
            measured = true,
        },
        {
            id = "rancho_coronado_strip",
            label = "Rancho Coronado Night Strip",
            district = "Santo Domingo / Rancho Coronado",
            shape = "circle",
            center = { x = 1374.50, y = -1681.00, z = 49.30 },
            radius = 65.0,
            maxTents = 6,
            allowedJobs = { streetfood = true, stylist = true },
            measured = true,
        },
        {
            id = "watson_northside_market",
            label = "Kabuki Lizzie's Strip",
            district = "Watson / Kabuki",
            shape = "circle",
            center = { x = -1188.90, y = 1566.20, z = 22.90 },
            radius = 45.0,
            maxTents = 5,
            allowedJobs = { streetfood = true, stylist = true },
            measured = true,
        },
    },

    fixedStalls = {
        {
            stallId = "fixed_kabuki_yakitori",
            jobId = "streetfood",
            zoneId = "kabuki_market_plaza",
            shopName = "Kabuki Noodle Row Counter",
            pos = { x = -1178.66, y = 2028.45, z = 7.95 },
            yaw = 149.6,
            measured = true,
        },
        {
            stallId = "fixed_kabuki_boutique",
            jobId = "stylist",
            zoneId = "kabuki_market_plaza",
            shopName = "Kabuki Vendor Lane Atelier",
            pos = { x = -1212.26, y = 1978.53, z = 7.98 },
            yaw = 323.5,
            measured = true,
        },
        {
            stallId = "fixed_japantown_boutique",
            jobId = "stylist",
            zoneId = "japantown_promenade",
            shopName = "Silk Road Pop-Up Rack",
            pos = { x = -380.60, y = 706.10, z = 115.00 },
            yaw = 120.0,
            measured = false,
        },
    },

    wholesaleDocks = {
        {
            id = "dock_northside_freight",
            label = "Northside Container Docks",
            district = "Watson / Northside",
            pos = { x = -1815.00, y = 2165.00, z = 8.20 },
            yaw = 180.0,
            measured = false,
        },
        {
            id = "dock_westbrook_lot",
            label = "Westbrook Freight Distribution Lot",
            district = "Westbrook / Charter Hill",
            pos = { x = -1442.20, y = 127.40, z = 18.00 },
            yaw = 90.0,
            measured = true,
        },
    },

    fulfillmentDepots = {
        {
            id = "depot_watson_central",
            label = "Afterlife South Logistics Lot",
            district = "Watson / Little China",
            pos = { x = -1440.00, y = 1035.00, z = 22.70 },
            yaw = 0.0,
            measured = true,
        },
        {
            id = "depot_santo_domingo",
            label = "Santo Domingo Loading Bay",
            district = "Santo Domingo / Rancho Coronado",
            pos = { x = 1378.00, y = -1671.00, z = 49.30 },
            yaw = 90.0,
            measured = true,
        },
    },

    jobDepots = {
        streetfood = { pos = { x = -397.62,  y = 715.14,   z = 115.00 }, label = "Japantown Hospitality Grill", yaw = 64.0,  measured = true },
        stylist    = { pos = { x = -1191.30, y = 2006.88,  z = 7.82 },   label = "Kabuki Stylist Guild",        yaw = 0.0,   measured = true },
        retrieval  = { pos = { x = -1442.20, y = 127.40,   z = 18.00 },  label = "Westbrook Freight Yard",      yaw = 90.0,  measured = true },
        delivery   = { pos = { x = -1440.00, y = 1035.00,  z = 22.70 },  label = "Afterlife Courier Depot",     yaw = 0.0,   measured = true },
        utility    = { pos = { x = -1408.00, y = 960.00,   z = 23.50 },  label = "NC Power & NetGrid Depot",    yaw = 0.0,   measured = true },
        cab        = { pos = { x = -1188.90, y = 1566.20,  z = 22.90 },  label = "Lizzie's Cab Rank",           yaw = 0.0,   measured = true },
        industrial = { pos = { x = 1374.00,  y = -1671.50, z = 49.30 },  label = "Rancho Salvage & Recovery",   yaw = 180.0, measured = true },
    },

    surgeDistricts = {
        ["Watson / Kabuki"] = 1.15,
        ["Watson / Little China"] = 1.15,
        ["Westbrook / Japantown"] = 1.10,
        ["Westbrook / Charter Hill"] = 1.05,
        ["Santo Domingo / Rancho Coronado"] = 1.10,
        ["Watson / Northside"] = 1.20,
    },

    utilityFaultNodes = {
        {
            id = "scsm_kabuki_01",
            kind = "scsm",
            label = "Kabuki East Row SCSM Terminal",
            district = "Watson / Kabuki",
            pos = { x = -1160.50, y = 2019.06, z = 7.76 },
            measured = true,
        },
        {
            id = "relay_japantown_02",
            kind = "relay",
            label = "Japantown Food Court NetGrid Relay",
            district = "Westbrook / Japantown",
            pos = { x = -397.62, y = 715.14, z = 115.00 },
            measured = true,
        },
        {
            id = "holo_afterlife_03",
            kind = "holo",
            label = "Little China Afterlife Holo Transmitter",
            district = "Watson / Little China",
            pos = { x = -1408.00, y = 960.00, z = 23.50 },
            measured = true,
        },
        {
            id = "scsm_h10_04",
            kind = "scsm",
            label = "Megabuilding H10 SCSM Kiosk",
            district = "Watson / Little China",
            pos = { x = -1391.90, y = 1271.70, z = 123.10 },
            measured = true,
        },
        {
            id = "substation_rancho_coop",
            kind = "coop_substation",
            label = "Rancho Junkyard Substation (Co-Op)",
            district = "Santo Domingo / Rancho Coronado",
            pos = { x = 1376.30, y = -1684.00, z = 49.30 },
            measured = true,
        },
    },

    sanitationRoutes = {
        {
            id = "watson_waste_loop",
            label = "Watson Market Waste Loop",
            district = "Watson / Kabuki",
            reclamationPos = { x = -1440.00, y = 1035.00, z = 22.70 },
            measured = true,
            stops = {
                { id = "bin_kabuki_01", label = "Kabuki Noodle Row Compactor #1", pos = { x = -1178.66, y = 2028.45, z = 7.95 }, measured = true },
                { id = "bin_kabuki_02", label = "Kabuki Market Stalls Bin #2",    pos = { x = -1223.91, y = 1989.45, z = 7.98 }, measured = true },
                { id = "bin_lizzies_03", label = "Lizzie's Alley Skip #3",        pos = { x = -1188.90, y = 1566.20, z = 22.90 }, measured = true },
            },
        },
        {
            id = "rancho_waste_loop",
            label = "Rancho Coronado Industrial Loop",
            district = "Santo Domingo / Rancho Coronado",
            reclamationPos = { x = 1373.00, y = -1678.50, z = 49.30 },
            measured = true,
            stops = {
                { id = "bin_rancho_01", label = "Rancho Loading Bay Bin #1", pos = { x = 1378.00, y = -1671.00, z = 49.30 }, measured = true },
                { id = "bin_rancho_02", label = "Rancho Yard Scale Bin #2",  pos = { x = 1376.30, y = -1684.00, z = 49.30 }, measured = true },
                { id = "bin_rancho_03", label = "Rancho Crusher Stack #3",   pos = { x = 1368.00, y = -1690.80, z = 49.30 }, measured = true },
            },
        },
    },

    salvageWrecks = {
        {
            id = "wreck_thorton",
            label = "Burnt-out Thorton Wreck",
            district = "Santo Domingo / Rancho Coronado",
            pos = { x = 1368.00, y = -1690.80, z = 49.30 },
            scrapBase = 3,
            measured = true,
        },
        {
            id = "wreck_quadra",
            label = "Gutted Quadra Hull",
            district = "Santo Domingo / Rancho Coronado",
            pos = { x = 1371.00, y = -1690.80, z = 49.30 },
            scrapBase = 4,
            measured = true,
        },
        {
            id = "wreck_mizutani",
            label = "Rusted Mizutani Frame",
            district = "Santo Domingo / Rancho Coronado",
            pos = { x = 1378.00, y = -1690.80, z = 49.30 },
            scrapBase = 3,
            measured = true,
        },
        {
            id = "wreck_archer",
            label = "Crushed Archer Chassis",
            district = "Santo Domingo / Rancho Coronado",
            pos = { x = 1381.00, y = -1690.80, z = 49.30 },
            scrapBase = 3,
            measured = true,
        },
        {
            id = "wreck_makigai",
            label = "Stripped Makigai Compact",
            district = "Santo Domingo / Rancho Coronado",
            pos = { x = 1371.00, y = -1671.50, z = 49.30 },
            scrapBase = 3,
            measured = true,
        },
    },

    recoveryDepot = {
        id = "depot_rancho_impound",
        label = "Rancho Salvage & Impound Bay",
        district = "Santo Domingo / Rancho Coronado",
        pos = { x = 1373.00, y = -1678.50, z = 49.30 },
        yaw = 90.0,
        measured = true,
    },
}

function CivJobsLocations.getCoordinateStats()
    local total, measured = 0, 0
    local function countEntry(entry)
        if type(entry) ~= "table" then return end
        total = total + 1
        if entry.measured == true then
            measured = measured + 1
        end
    end

    for _, z in ipairs(CivJobsLocations.vendorZones or {}) do countEntry(z) end
    for _, s in ipairs(CivJobsLocations.fixedStalls or {}) do countEntry(s) end
    for _, d in ipairs(CivJobsLocations.wholesaleDocks or {}) do countEntry(d) end
    for _, d in ipairs(CivJobsLocations.fulfillmentDepots or {}) do countEntry(d) end
    for _, d in pairs(CivJobsLocations.jobDepots or {}) do countEntry(d) end
    for _, n in ipairs(CivJobsLocations.utilityFaultNodes or {}) do countEntry(n) end
    for _, r in ipairs(CivJobsLocations.sanitationRoutes or {}) do
        countEntry(r)
        for _, stop in ipairs(r.stops or {}) do countEntry(stop) end
    end
    for _, w in ipairs(CivJobsLocations.salvageWrecks or {}) do countEntry(w) end
    countEntry(CivJobsLocations.recoveryDepot)

    return {
        total = total,
        measured = measured,
        unmeasured = math.max(0, total - measured),
    }
end
