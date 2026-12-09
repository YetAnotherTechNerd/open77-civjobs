-- Night City vendor zones, fixed stalls, docks, depots, and job dispatch hubs.
-- Note: Coordinates marked measured = false are baseline district anchors pending Phase 4 in-game walk verification.

CivJobsLocations = {
    vendorZones = {
        {
            id = "kabuki_market_plaza",
            label = "Kabuki Market Plaza",
            district = "Watson / Kabuki",
            shape = "circle",
            center = { x = -1198.0, y = 1236.0, z = 22.8 },
            radius = 45.0,
            maxTents = 6,
            allowedJobs = { streetfood = true, stylist = true },
            measured = false,
        },
        {
            id = "japantown_promenade",
            label = "Japantown Food & Style Promenade",
            district = "Westbrook / Japantown",
            shape = "circle",
            center = { x = -398.0, y = 716.0, z = 115.0 },
            radius = 45.0,
            maxTents = 6,
            allowedJobs = { streetfood = true, stylist = true },
            measured = false,
        },
        {
            id = "vista_del_rey_courtyard",
            label = "Vista del Rey Market Courtyard",
            district = "Heywood / Vista del Rey",
            shape = "circle",
            center = { x = -962.0, y = -834.0, z = 8.4 },
            radius = 42.0,
            maxTents = 5,
            allowedJobs = { streetfood = true, stylist = true },
            measured = false,
        },
        {
            id = "rancho_coronado_strip",
            label = "Rancho Coronado Night Strip",
            district = "Santo Domingo / Rancho Coronado",
            shape = "circle",
            center = { x = 442.0, y = -1820.0, z = 19.6 },
            radius = 50.0,
            maxTents = 6,
            allowedJobs = { streetfood = true, stylist = true },
            measured = false,
        },
        {
            id = "watson_northside_market",
            label = "Northside Pop-Up Market",
            district = "Watson / Northside",
            shape = "circle",
            center = { x = -1408.0, y = 1785.0, z = 18.2 },
            radius = 45.0,
            maxTents = 5,
            allowedJobs = { streetfood = true, stylist = true },
            measured = false,
        },
    },

    fixedStalls = {
        {
            stallId = "fixed_kabuki_yakitori",
            jobId = "streetfood",
            zoneId = "kabuki_market_plaza",
            shopName = "Kabuki Yakitori Counter",
            pos = { x = -1180.5, y = 1228.0, z = 22.8 },
            yaw = 45.0,
            measured = false,
        },
        {
            stallId = "fixed_japantown_boutique",
            jobId = "stylist",
            zoneId = "japantown_promenade",
            shopName = "Silk Road Pop-Up Rack",
            pos = { x = -380.6, y = 706.1, z = 115.0 },
            yaw = 120.0,
            measured = false,
        },
    },

    wholesaleDocks = {
        {
            id = "dock_northside_freight",
            label = "Northside Container Docks",
            district = "Watson / Northside",
            pos = { x = -1815.0, y = 2165.0, z = 8.2 },
            yaw = 180.0,
            measured = false,
        },
        {
            id = "dock_allfoods_plant",
            label = "All Foods Wholesale Plant",
            district = "Watson / Northside",
            pos = { x = -780.0, y = 2190.0, z = 53.0 },
            yaw = 90.0,
            measured = false,
        },
    },

    fulfillmentDepots = {
        {
            id = "depot_watson_central",
            label = "Watson Fulfillment Depot",
            district = "Watson / Little China",
            pos = { x = -1440.0, y = 1035.0, z = 22.7 },
            yaw = 0.0,
            measured = false,
        },
        {
            id = "depot_santo_domingo",
            label = "Santo Domingo Logistics Hub",
            district = "Santo Domingo / Arroyo",
            pos = { x = 1368.0, y = -1690.8, z = 49.3 },
            yaw = 90.0,
            measured = false,
        },
    },

    jobDepots = {
        streetfood = { pos = { x = -398.0, y = 716.0, z = 115.0 }, label = "Japantown Hospitality Hub", yaw = 0.0 },
        stylist    = { pos = { x = -1198.0, y = 1236.0, z = 22.8 }, label = "Kabuki Stylist Guild", yaw = 0.0 },
        retrieval  = { pos = { x = -1815.0, y = 2165.0, z = 8.2 }, label = "Northside Freight Yard", yaw = 180.0 },
        delivery   = { pos = { x = -1440.0, y = 1035.0, z = 22.7 }, label = "Watson Courier Depot", yaw = 0.0 },
        utility    = { pos = { x = -1408.0, y = 960.0, z = 23.5 }, label = "NC Power & NetGrid Depot", yaw = 0.0 },
        cab        = { pos = { x = -1425.0, y = 995.0, z = 23.1 }, label = "Night City Cab Rank", yaw = 0.0 },
        industrial = { pos = { x = 1374.0, y = -1671.5, z = 49.3 }, label = "Rancho Salvage & Recovery", yaw = 0.0 },
    },

    surgeDistricts = {
        ["Watson / Kabuki"] = 1.15,
        ["Westbrook / Japantown"] = 1.10,
        ["Heywood / Vista del Rey"] = 1.05,
        ["Santo Domingo / Rancho Coronado"] = 1.10,
        ["Watson / Northside"] = 1.20,
    },
}
