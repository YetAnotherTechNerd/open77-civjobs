# `open77_civjobs` — Night City Civilian Jobs & Social Commerce Design Document

> [!NOTE]
> **Target Platform:** OPEN//77 (Cyberpunk 2077 Multiplayer, Lua 5.4 runtime, verified against build `2.50.0+op77.208`).
> **Resource Name:** `open77_civjobs`
> **Architecture:** Standalone-first with a pluggable Bridge Layer (OPX//77 `opx_infinity`, official `rp_*` pack, or custom server frameworks).

---

## 1. Overview, Vision & Design Pillars

`open77_civjobs` is a serious roleplay civilian careers and social commerce suite for OPEN//77. Instead of isolated "press E to print eddies" loops, every track models a grounded Night City workday and connects players through an active, server-authoritative economy: merchants deploy street tents or claim booths, curate and order real wholesale inventory via a Merchant Dashboard, upstream haulers retrieve stock from docks to fulfillment depots, couriers deliver crates to live storefronts, and service workers sell directly to customers with live try-ons, timed cooking, and skill minigames.

### Core Design Pillars

1. **Standalone-First, Bridge-Ready**
   Works out of the box on a vanilla OPEN//77 server using `Open77.database` (with automatic `Open77.kvp` fallback when SQL is disabled), while exposing clean adapter interfaces for **OPX//77 (`opx_infinity`)**, official **`rp_*`** resources (`rp_economy`, `rp_jobs`, `rp_inventory`, `rp_needs`, `rp_garage`, `open77_transactions`), or custom server stacks.
2. **End-to-End Player Supply Chain**
   Logistics is split into two distinct careers: **Goods Retrieval & Wholesale Procurement** (docks and warehouses to regional fulfillment depots) and **Last-Mile Delivery & Courier** (depots to player-deployed tents, boutiques, food stands, and parcel lockers), with configurable low-population fallbacks so commerce never deadlocks on quiet servers.
3. **Player-Operated Social Commerce & Deployable Tents**
   Merchants can pitch pop-up street tents in approved Night City vendor zones (or claim fixed stalls), manage their own stock and retail pricing through a **Merchant Stock & Ordering Dashboard**, unpack delivered crates into real rack/pantry inventory, and serve players face-to-face over `open77_voice` and `Open77.playerInteractions`.
4. **Tactile Cyberpunk WebUI Minigames**
   Core job actions pair `open77_actions` world animations with fast `5–10 s` cyberpunk WebUI skill minigames that reward mastery with quality tiers, lower tool wear, and bonus payouts—backed by server-side challenge tokens and operator accessibility toggles.
5. **Built on OPEN//77 Platform Libraries & Conflict-Free Toggles**
   Composes official system resources (`open77_actions`, `open77_appearance`, `open77_player_interactions`, `open77_contextmenu`, `open77_worldui`, `open77_containers`, `open77_devices`, `open77_vehicles`, `open77_seating`) and exposes per-track feature flags in `shared/config.lua` so servers running `rp_delamain`, `rp_streetfood`, or `rp_salvage` can toggle individual tracks cleanly.

---

## 2. System Architecture & Bridge Layer

`open77_civjobs` separates **core shift, stall, supply-chain, and POS orchestration**, **7 modular job tracks**, and **5 framework integration adapters** so no job track ever hardcodes a specific economy or persistence backend.

```mermaid
flowchart TD
    subgraph Client ["Client Runtime (Lua 5.4 + CEF WebUI)"]
        WEBUI["Hybrid WebUI SPA (Agency, Merchant Dashboard, Lookbook, Mini-HUD, Minigame Suite)"]
        WORLD["World Interactions (open77_worldui, open77_contextmenu, open77_zones)"]
        NAV["Navigation & Feedback (Open77.map, open77_blips, open77_uikit)"]
    end

    subgraph ServerCore ["Server Core Engine (Authoritative Lua 5.4)"]
        DUTY["Duty & Uniform Manager (workEpoch, AFK-gated paychecks, open77_appearance)"]
        STALLS["Stall & Tent Manager (Deployable Props, Zones, Live Rack & Pantry Stock)"]
        SUPPLY["Supply Chain Orchestrator (Escrow, Order States, Low-Pop Fallbacks)"]
        REP["Reputation & Ratings (1-5 Stars, Reliability, Service Tiers)"]
        FLEET["Fleet Manager (Open77.vehicles, Plate Ledger, Deposits)"]
        POS["Social POS & Consent Engine (Open77.playerInteractions, opId)"]
    end

    subgraph Jobs ["Modular Job Tracks (7 Feature-Flagged Modules)"]
        J1["1. Street Food Stand"]
        J2["2. Boutique & Stylist"]
        J3["3. Goods Retrieval"]
        J4["4. Last-Mile Delivery"]
        J5["5. Utility Tech"]
        J6["6. Cab & Chauffeur"]
        J7["7. Sanitation, Salvage & Tow"]
    end

    subgraph Bridges ["Pluggable Bridge Layer"]
        B_ECON["Economy Bridge"]
        B_INV["Inventory & Needs Bridge"]
        B_JOB["Jobs & Identity Bridge"]
        B_WARD["Wardrobe & Appearance Bridge"]
        B_DB["Persistence Bridge"]
    end

    subgraph Targets ["Server Backends"]
        T_STD["Standalone (Open77.database / Open77.kvp)"]
        T_OPX["OPX//77 (opx_infinity)"]
        T_RP["OPEN//77 rp_* + open77_transactions"]
    end

    Client <-->|"network.events (Validated RPCs & Batched Streams)"| ServerCore
    Jobs --> DUTY
    Jobs --> STALLS
    Jobs --> SUPPLY
    Jobs --> REP
    Jobs --> FLEET
    Jobs --> POS
    ServerCore --> Bridges
    Bridges --> T_STD
    Bridges --> T_OPX
    Bridges --> T_RP
```

### End-to-End Supply Chain Flow

```mermaid
flowchart LR
    M_DASH["Merchant Dashboard (Order Garments or Ingredients)"] -->|"Escrow Wholesale + Delivery Fee"| LEDGER["Supply Chain Ledger (status: ordered)"]
    LEDGER -->|"Claimed by Upstream Hauler"| RETRIEVE["Goods Retrieval Job (Wholesale Docks to Fulfillment Depot)"]
    RETRIEVE -->|"Cargo Minigame & Unload"| DEPOT["Regional Fulfillment Depot (status: staged_at_depot)"]
    DEPOT -->|"Claimed by Courier"| DELIVER["Last-Mile Delivery Job (Depot to Live Tent Drop-Off Mat)"]
    DELIVER -->|"Hand-Off Minigame"| MAT["Tent Drop-Off Mat (status: delivered)"]
    MAT -->|"Merchant Unpacks Crate"| RACK["Live Boutique Rack or Stall Pantry"]
    RACK -->|"Live Customer RP"| SALE["Cook & Serve or Stylist Live Try-On & Purchase"]

    LEDGER -.->|"Low-Pop Fallback: Auto-Stage Timeout or Self-Pickup"| DEPOT
    RACK -.->|"Optional Server Toggle: infiniteStock = true"| SALE
```

### Server Core Sub-Systems

| Sub-System | File(s) | Responsibilities |
| :--- | :--- | :--- |
| **`duty_manager`** | `server/core/duty.lua` | Handles clock-in/out at depots or stalls; increments a monotonic `workEpoch` per player on every duty transition; projects uniforms via `exports.open77_appearance:setTemporaryOutfit(playerId, slots)` and clears them via `clearTemporaryOutfit(playerId)`; runs periodic paycheck ticks gated on verified recent job activity. |
| **`stall_manager`** | `server/core/stalls.lua` | Manages fixed booths and **player-deployed street tents** (`Open77.props` canopy, counter/grill, clothing rack, fitting pad, crate drop-off mat) inside whitelisted `open77_zones`; enforces spacing, per-player limits, real SKU/ingredient inventory (`civjobs_stall_inventory`), and automatic pack-up on disconnect. |
| **`supply_chain`** | `server/core/supply_chain.lua` | Tracks wholesale orders from Merchant Dashboard creation through `ordered -> retrieving -> staged_at_depot -> out_for_delivery -> delivered -> unpacked`; escrows funds, resolves dynamic tent drop-off coordinates, and enforces low-pop timeouts/self-pickup fallbacks. |
| **`reputation_manager`** | `server/core/reputation.lua` | Tracks Uber-style per-job reputation: 1–5 star customer ratings, completed vs. cancelled jobs (reliability %), optional service tags, and dynamic tiers (**Low Rated**, **New**, **Verified**, **Top Rated**, **Premier**) that gate executive fleet vehicles, paycheck multipliers, rack capacity, and stylist commission caps. |
| **`fleet_manager`** | `server/core/fleet.lua` | Spawns company vehicles with `Open77.vehicles.create`, binds them by license plate + `workEpoch`, collects optional refundable deposits, applies `open77_fuel` / damage deductions on return, and despawns abandoned fleet vehicles after configurable idle or disconnect timeouts. |
| **`contract_dispatcher`** | `server/core/dispatcher.lua` | Maintains live contract pools for parcel lockers, utility faults, cab hails, and vehicle recovery requests alongside supply-chain retrieval/delivery dispatches; enforces exclusive target claiming and district surge multipliers. |
| **`npc_clientele`** | `server/core/npc_clientele.lua` | Spawns and settles Night City NPC customers, walk-in stylists' shoppers, dock manifests, parcel drops, SCSM callers, cab hails, and breakdown calls (`Open77.npcs`) across all 7 tracks whenever no live players are using a worker's service. |
| **`social_pos`** | `server/core/pos.lua` | Wraps `Open77.playerInteractions` into a reusable two-player point-of-sale flow: creates an itemized offer (`opId`, subtotal, tip, house/society split), validates proximity, stock availability, and `workEpoch` before settling, and guarantees rollback if either party declines, disconnects, or clocks out. |

### Reputation & Rating System (Uber-Style, No XP)

There is no XP or level grinding. Each worker has a **per-job reputation** (`civjobs_job_reputation`, KVP `civjobs:rep:<character_key>:<job_id>`) built from customer ratings and reliability:

- **Star rating:** customers give 1–5 stars (plus an optional short tag, max 32 chars) after a verified transaction. Average is shown as `1.00–5.00★`; new workers start at `5.00★`.
- **Reliability %:** `completed / (completed + cancelled)`. Completed jobs are recorded on POS settlement, supply-chain completion, and crate unpack; cancellations lower it.
- **Dynamic tiers** (config: `CivJobsConfig.reputation.tiers`):

| Tier | Badge | Requirement | Paycheck | Rack Slots | Stylist Commission Cap | Fleet Access |
| :--- | :--- | :--- | :---: | :---: | :---: | :--- |
| `probation` | Low Rated | `>= 5` ratings and avg `< 3.50★` | `0.85x` | `12` | `10%` | Entry vehicles only |
| `new` | New | `< 3` ratings | `1.00x` | `16` | `15%` | Entry vehicles |
| `standard` | Verified | `>= 3` ratings (default) | `1.00x` | `16` | `15%` | Entry + `standard` vehicles |
| `top_rated` | Top Rated | `>= 5` ratings, `>= 4.50★`, `>= 85%` reliability | `1.15x` | `20` | `20%` | Vans, executive sedans, heavy haulers |
| `premier` | Premier | `>= 15` ratings, `>= 4.80★`, `>= 92%` reliability | `1.25x` | `24` | `25%` | `Chevalier Emperor`, heavy recovery haulers |

- **Fleet gating:** each `fleetTiers` entry has an optional `minTier`; the server refuses spawns with `reputation_tier_required:<tier>`.
- **Anti-boosting:** no self-ratings, one rating per transaction `opId` (`already_rated`), and a same rater/target cooldown (`pairRatingCooldownSec = 300`, `rating_pair_cooldown`). Anti-self-deal on supply orders withholds completion credit.
- **API:** server exports `getJobReputation(playerId, jobId)` and `recordJobRating(raterId, targetId, jobId, score, opId, tag)`.

### Bridge Layer Contracts

All 5 adapters live under `server/bridges/` and auto-detect the active stack (`auto`, `standalone`, `opx_infinity`, `rp_pack`, or `custom`):

| Bridge | Interface Methods | Standalone Behavior | OPX//77 / `rp_*` Integration |
| :--- | :--- | :--- | :--- |
| **`economy`** | `getBalance`, `canAfford`, `credit`, `debit`, `transferP2P`, `societyCredit` | Self-contained `civjobs_profiles` cash/bank ledger via SQL/KVP. | Routes through `opx_infinity` or `rp_economy` (`sale`, `add`, `remove`) and `rp_bank:societyAdd` / `open77_transactions`. |
| **`inventory_needs`** | `hasItem`, `giveItem`, `takeItem`, `applyNeeds` | Lightweight shift-tool & stock-crate tracking; optional no-op for hunger/thirst if standalone. | Delegates items to `opx_infinity` / `rp_inventory` (`moveAsync`, `char:<subject>`) and meals/drinks to `rp_needs:apply`. |
| **`jobs_identity`** | `getCharacterKey`, `getDisplayName`, `setJobDuty`, `getWorkEpoch` | Uses authenticated Open77 character key; enforces RP privacy (never exposes raw account GUIDs or stranger names unless explicitly revealed). | Integrates with `rp_jobs` (`eligible`, `setDuty`, `workEpoch`) or `opx_infinity` job grades and identity privacy rules. |
| **`wardrobe`** | `grantClothingItem`, `equipPurchasedItem`, `applyOutfitSlots` | Persists purchased clothing in `civjobs_wardrobe_purchases` and applies via `Open77.clothing.equip` / `set`. | Delegates ownership/wardrobe records to `open77_equipment` / `open77_wardrobe` / `opx_infinity` clothing stores. |
| **`persistence`** | `exec`, `query`, `single`, `transaction` | `Open77.database` (SQLite/MySQL/MariaDB) when ready, falling back cleanly to `Open77.kvp` (`compareAndSet`). | Uses `Open77.database` alongside server schema conventions; respects `open77_transactions` for durable item/eddy transfers when enabled. |

---

## 3. OPEN//77 Platform Integration & Permissions

`open77_civjobs` relies on verified OPEN//77 platform resources and Lua 5.4 namespaces rather than duplicating low-level engine hooks.

### Platform Capability Matrix

| Capability | OPEN//77 System Resource / API | Usage in `open77_civjobs` |
| :--- | :--- | :--- |
| **Timed Actions & Carrying** | `open77_actions` (`define`, `target`, `verify`, `carryDefine`, `carryPickup`, `claim`) | Cooking, unpacking crates, welding, utility repair bars, pallet/crate carrying to truck beds, exclusive grill/terminal spot claims. |
| **Deployable Tents & Props** | `Open77.props` (validated `Open77.props.catalog()` aliases), `open77_zones` | Player-deployed vendor tents (canopy, counter/grill, garment rack, crate drop-off mat), spacing checks, and automatic pack-up cleanup. |
| **Uniforms & Live Try-On** | `open77_appearance` (`setTemporaryOutfit`, `clearTemporaryOutfit`) + `Open77.clothing` | Non-destructive job uniforms on clock-in; temporary outfit previews on customers during Stylist fittings; permanent `Open77.clothing.equip`/`set` on purchase. |
| **Two-Player Consent** | `open77_player_interactions` / `Open77.playerInteractions.request` | Consented Food Stand dish hand-over, Stylist fitting session invites, and itemized purchase approvals (`Y`/`N`). |
| **World Prompts & Context** | `open77_worldui`, `open77_interactions`, `open77_contextmenu`, `open77_groundcircle`, `open77_markers` | Counter/depot action cards (`E`/`F`/`R`/`Y`), ALT+click context actions on customers/vehicles, fitting-pad rings. |
| **Vanilla Device Override** | `open77_devices` | Suppresses vanilla SCSM vending prompts on target machines so Utility Techs get repair interactions. |
| **World Containers & Held Items** | `open77_containers`, `Open77.heldItems` | Durable stall pantries, scrap wreck nodes, sanitation bins, held drink cans, tool/crate visuals. |
| **Vehicles & Fuel** | `Open77.vehicles` (`create`, `getPosition`, `getPlayerSeat`), `open77_vehicles`, `open77_fuel` | Heavy haulers, delivery vans, cabs, utility trucks, server-authoritative taxi meter sampling, seat checks, fuel/damage accounting. |
| **Effects & Seating** | `Open77.effects`, `open77_seating`, `open77_furniture` | Grill steam/sparks, faulty junction sparks, seated food-court dining after street-food purchases. |
| **HUD, Map & Notifications** | `Open77.webui`, `Open77.map`, `open77_uikit`, `open77_notifications`, `open77_blips`, `open77_icons` | Job Agency, Merchant Dashboard, Stylist Lookbook, WebUI Minigames, custom Lucide SVG map blips, GPS routes, toasts. |
| **Persistence** | `Open77.database`, `Open77.kvp` | Parameterized SQL storage inside `Open77.database.ready(...)` with automatic `Open77.kvp` fallback. |

### Verified `open77.lua` Permissions

Following least-privilege rules from `permissions.json`, `open77_civjobs` requests only the permissions its own scripts call directly (leaving `world.markers`, `world.devices`, and `players.animations.control` encapsulated inside `open77_markers`, `open77_devices`, and `open77_actions`):

- **Server & Shared:** `network.events`, `database.access`, `state.write`, `runtime.commands`, `world.vehicles`, `world.vehicles.appearance`, `world.props`, `world.effects`, `players.interactions.control`, `players.attachments.control`
- **Client:** `network.events`, `map.control`, `map.read`, `webui.cursor`, `webui.modal`
- **NPC Clientele (`world.npcs`):** Built-in across all 7 jobs via `npc_clientele` (`Open77.npcs`, toggleable in `shared/config.lua`) so workers never sit idle without player traffic.

---

## 4. Civilian Job Roster (7 Tracks)

### Track 1: Street Food & Deployable Noodle Stands *(Social Hospitality)*

- **Night City Flavor & Locations:** Fixed yakitori grills and noodle carts in Kabuki Market, Japantown Food Court, Vista del Rey, and Rancho Coronado—plus **player-deployed pop-up food tents** inside approved Night City street-vendor zones.
- **Shift, Stocking & Core Loop:**
  1. Clock in and either claim a fixed food booth or deploy a portable street-food tent (`stall_manager` spawns validated canopy, grill, counter, and crate drop-off mat props).
  2. Open the **Merchant Dashboard (WebUI)** to check pantry ingredients, adjust menu retail prices within configured bounds, and order wholesale ingredient crates (which enter the **Goods Retrieval -> Last-Mile Delivery** supply chain).
  3. Unpack delivered crates from the tent drop-off mat into the stall pantry (`open77_actions`).
  4. Grill dishes via `open77_actions` (`8–12 s` timed animation with `Open77.effects` steam/sizzle) paired with the **Grill / Wok Heat & Timing Minigame**: hitting the target heat band yields *Prime* or *Masterchef* quality (stronger `rp_needs` buff + bonus tip), while mistiming risks a *Scorched* dish.
- **Social / Multiplayer Mechanics:**
  - Customers browse the live menu (`E` prompt), place orders with optional tips, and chat over proximity voice while watching the grill.
  - Cook triggers **Serve Order** -> `Open77.playerInteractions.request` shows dish, quality tier, price, and tip (`Y`/`N`). On accept, `social_pos` settles payment atomically, grants a held drink/food item (`Open77.heldItems`), and lets the customer eat standing, walking, or seated on `open77_seating` / `open77_furniture`.
- **Reputation & Service Tiers:** High star ratings and reliability (**Top Rated** / **Premier**) unlock larger tent footprints, signature specials, expanded pass trays, and higher paycheck multipliers.
- **Low-Pop / Solo Fallback:** Built-in **NPC Food Customers** (`Open77.npcs`) automatically walk up to deployed food tents when no live players order, ordering dishes that consume real stocked pantry ingredients (or `infiniteStock` if enabled) and paying out with minigame-scaled tips (without affecting 1–5★ reputation)—plus *Corporate Catering & Wholesale Prep* meal crates.
- **Key OPEN//77 APIs:** `open77_actions`, `open77_containers`, `Open77.props`, `Open77.playerInteractions`, `Open77.effects`, `Open77.heldItems`, `open77_seating`, `open77_appearance`.

---

### Track 2: Player-Run Street Boutique & Clothing Stylist *(Social Retail — Deep Spotlight)*

- **Night City Flavor & Locations:** Player-deployed pop-up clothing tents and fixed boutiques across Kabuki, Watson/Northside, Westbrook, and City Center.
- **Tent Setup & Merchant Stocking Dashboard:**
  1. Clock in as a Stylist/Merchant and pitch your **Boutique Tent** in an approved vendor zone (spawns canopy, garment rack, fitting-pad ground circle, and crate drop-off mat) or claim a fixed booth.
  2. Open the **Merchant Stock & Ordering Dashboard (WebUI)** to browse wholesale garments (streamed in 64-item paginated batches, filtered by body family, slot, and style tags), pick exact SKUs and quantities, and submit a **Wholesale Order** (escrowed wholesale cost + delivery fee).
  3. Once a Goods Retriever stages the order at a depot and a Last-Mile Courier drops the garment crate on your tent's drop-off mat, unpack it (`open77_actions`) to populate your boutique's live rack (`civjobs_stall_inventory`) and set retail prices/stylist markup.
- **Social / Multiplayer Consultation & Live Try-On:**
  A stylist invites a nearby customer onto the tent's **Fitting Pad** (`open77_zones` + `open77_groundcircle`) or uses `open77_contextmenu` (`ALT + click` -> *Offer Styling Session*). The Lookbook displays garments **actually stocked on that boutique's rack** (matching the customer's body family), lets the stylist project live previews directly onto the customer via `open77_appearance`, optionally run a quick **Tailoring / Fit Adjustment Minigame** for a *Custom Tailored* bonus, and send an itemized consented purchase offer.

```mermaid
sequenceDiagram
    actor S as Stylist / Merchant
    participant UI as Dashboard & Lookbook WebUI
    participant SRV as Server (open77_civjobs)
    participant APP as open77_appearance
    participant POS as Open77.playerInteractions
    actor C as Customer

    Note over S,SRV: "Tent deployed & rack stocked via Supply Chain crates"
    S->>C: "ALT+Click or Fitting Pad -> Offer Styling Session"
    SRV->>POS: "request(S, C, 'style_session')"
    POS-->>C: "Prompt: Accept Styling Session? (Y/N)"
    C-->>POS: "Accept (Y)"
    POS-->>SRV: "Session active (bound to Fitting Pad zone)"
    SRV->>UI: "Stream stocked boutique SKUs matching C's body family (64-item batches)"
    loop "Live Try-On Consultation"
        S->>UI: "Pick Hat / Jacket / Pants / Shoes from Rack"
        UI->>SRV: "previewSlots(sessionId, draftSlots)"
        SRV->>APP: "setTemporaryOutfit(C, draftSlots)"
        APP-->>C: "Projects outfit live (visible to S & nearby players)"
    end
    opt "Optional Bonus Quality"
        S->>UI: "Play Quick Tailoring Minigame (5-8 s)"
        UI-->>SRV: "Verified token -> Custom Tailored tag"
    end
    S->>UI: "Send Itemized Offer (Retail Prices + Stylist Commission)"
    UI->>SRV: "submitOffer(sessionId, items, total, commission)"
    SRV->>POS: "request(S, C, 'buy_outfit', itemizedSummary)"
    alt "Customer Accepts (Buy & Wear / Buy to Closet)"
        C-->>POS: "Accept (Y)"
        SRV->>SRV: "Atomic debit C + decrement rack SKU qty + credit Stylist"
        SRV->>APP: "clearTemporaryOutfit(C)"
        SRV->>SRV: "Commit via Wardrobe Bridge (Open77.clothing.equip / set)"
    else "Customer Declines, Leaves Pad, or Disconnects"
        C-->>POS: "Decline / Timeout / Zone Exit"
        SRV->>APP: "clearTemporaryOutfit(C)"
        APP-->>C: "Restores original worn clothes & transmog"
    end
```

> [!IMPORTANT]
> **Single-Owner Temporary Outfit Constraint:** `open77_appearance:setTemporaryOutfit` allows only **one** owning resource/projection per player at a time, and blocks client wardrobe edits while active. If a customer is currently clocked into another job's temporary uniform, the server cleanly refuses the fitting session and notifies both players to clock out of their shift uniform first. On cancel, zone exit, disconnect, or resource reload, `clearTemporaryOutfit` automatically restores the customer's saved look without corrupting their persistent character record.

- **WebUI Catalogue Streaming:** Because Lua-to-WebUI events enforce a 1,024-value payload limit, both the Wholesale Ordering Dashboard and the Stylist Lookbook paginate `Open77.clothing` records in **64-item batches** filtered by slot (`Head`, `Face`, `InnerChest`, `OuterChest`, `Legs`, `Feet`, `Outfit`), body family, and style tags.
- **Reputation & Service Tiers:** **Top Rated** and **Premier** stylists unlock larger tent rack capacities (`20–24` SKUs), higher stylist commission caps (`10% -> 25%`), and VIP wholesale access.
- **Low-Pop / Solo Fallback:** Built-in **NPC Boutique Shoppers** (`Open77.npcs`) walk onto the tent's fitting pad, request stocked rack garments, equip purchased items via `Open77.npcs.setEquipment`, and pay retail + minigame-scaled tips (without affecting 1–5★ reputation)—alongside *Fixer & Agency Lookbook Commissions* and optional `infiniteStock`.
- **Key OPEN//77 APIs:** `open77_appearance`, `Open77.clothing`, `Open77.props`, `Open77.playerInteractions`, `open77_contextmenu`, `open77_zones`, `open77_groundcircle`, `Open77.webui`.

---

### Track 3: Goods Retrieval & Wholesale Procurement *(Upstream Supply Chain)*

- **Night City Flavor & Locations:** Northside container docks, Watson wholesale warehouses, All Foods/BioTechnica distribution plants, and Badlands freight yards feeding Regional Fulfillment Depots.
- **Shift & Core Loop:**
  1. Clock in at a Wholesale Logistics Yard and check out a heavy box truck or flatbed (`Open77.vehicles.create`).
  2. Claim bulk retrieval manifests from the **Supply Chain Orchestrator**—prioritizing live player Merchant Dashboard orders (`status = ordered`) alongside baseline regional depot restock quotas.
  3. Load pallets/crates at dock bays (`open77_actions` carry + vehicle bed attachments) and pass a quick **Cargo Load Balance & Manifest Check Minigame** for fragile-handling and weight-efficiency bonuses.
  4. Haul cargo to the assigned **Regional Fulfillment Depot**, unload at the staging bay, and advance linked merchant orders to `staged_at_depot`, notifying online Couriers.
- **Social / Multiplayer Mechanics:**
  - Directly unblocks player-run Boutiques and Food Stands waiting on wholesale stock; co-op dock loaders and drivers share bulk-manifest speed bonuses.
- **Reputation & Service Tiers:** Light Pickup Haul -> Box Truck Multi-Pallet (**Verified**) -> Heavy Flatbed Freight & High-Value Corpo Garment Contracts (**Top Rated**).
- **Low-Pop / Solo Fallback:** Built-in **NPC Dock Foremen** (`Open77.npcs`) always post standing wholesale retrieval manifests from docks to regional depots even when no player merchants have open orders.
- **Key OPEN//77 APIs:** `open77_actions`, `Open77.vehicles`, `Open77.props`, `Open77.map`, `open77_blips`, `open77_worldui`.

---

### Track 4: Last-Mile Delivery & Courier *(Downstream Supply Chain)*

- **Night City Flavor & Locations:** Regional Fulfillment Depots dispatching into Kabuki alleys, Megabuildings, Japantown plazas, and player-deployed street tents citywide.
- **Shift & Core Loop:**
  1. Clock in at a Regional Fulfillment Depot and check out an agile scooter/bike (ideal for narrow market alleys) or delivery van (**Top Rated** multi-crate capacity).
  2. Claim `staged_at_depot` merchant crates (Food Stand ingredients or Boutique clothing orders) and/or city parcel-locker contracts.
  3. GPS dynamically routes to the exact live coordinates of the merchant's deployed tent drop-off mat (`Open77.map`).
  4. Complete a quick **Manifest Barcode / Fragile Hand-Off Minigame**, place the crate onto the drop-off mat (`open77_actions`), earn delivery fee + speed/condition bonus, and ping the waiting merchant (`delivered`).
- **Social / Multiplayer Mechanics:**
  - Face-to-face merchant hand-offs earn an express tip bonus and mutual RP ratings; if a merchant is momentarily away from their tent, crates still land safely on their mat (linked to `stall_id`) or refund cleanly on timeout.
- **Reputation & Service Tiers:** Scooter Express -> Multi-Stop Van Courier (**Top Rated**) -> Priority Tent Logistics & Fragile VIP Drops.
- **Low-Pop / Solo Fallback:** Built-in **NPC Parcel Recipients** (`Open77.npcs`) continuously generate Megabuilding parcel-locker and resident storefront deliveries when no player merchant crates are staged.
- **Key OPEN//77 APIs:** `open77_actions` (carrying), `Open77.vehicles`, `Open77.props`, `Open77.map`, `open77_blips`, `open77_worldui`.

---

### Track 5: City Utility & Tech Maintenance *(Field Engineering)*

- **Night City Flavor & Locations:** Night City Power & NetGrid depots servicing broken SCSM vending machines, sparking street relays, holo-ad transmitters, and public kiosks.
- **Shift & Core Loop:**
  1. Clock in at a Utility Depot, receive high-vis tech gear and a diagnostic utility van.
  2. Accept fault dispatches marked with custom Lucide wrench/bolt blips (`open77_blips` + `open77_icons`) and localized spark/smoke VFX (`Open77.effects`).
  3. Approach the device (vanilla vending prompts suppressed via `open77_devices`), run a diagnostic scan + repair (`open77_actions`), and complete the **Circuit / Voltage Calibration Minigame** (`5–8 s`) for faster repair completion and surge payout bonuses (a slip triggers harmless local spark VFX and brief retry).
- **Social / Multiplayer Mechanics:**
  - **Dual-Terminal Co-Op Substations:** High-payout grid faults require two utility techs to synchronize breakers within a shared window.
  - Techs can also respond to service calls on malfunctioning player Food Stand grills or Boutique holo-displays.
- **Reputation & Service Tiers:** Kiosk/SCSM Tech -> Service Truck & High-Voltage Substation Co-Op (**Top Rated**) -> Emergency City Outage Response.
- **Low-Pop / Solo Fallback:** Built-in **NPC Shopkeeper & Municipal Callers** (`Open77.npcs`) continuously feed SCSM and relay repair dispatches when no player tents need servicing.
- **Key OPEN//77 APIs:** `open77_devices`, `open77_actions`, `Open77.effects`, `Open77.vehicles`, `open77_blips`, `open77_icons`, `Open77.webui`.

---

### Track 6: Cab / Chauffeur & Transit *(Passenger Transport)*

- **Night City Flavor & Locations:** Independent Night City Combat Cab / Chauffeur ranks across Downtown, Watson, Heywood, and Pacifica (auto-disables cleanly via config if server runs `rp_delamain`).
- **Shift & Core Loop:**
  1. Clock in at a Cab Dispatch rank, check out a licensed cab or executive sedan (`Open77.vehicles.create`).
  2. Toggle **Available for Dispatch**; incoming hails push a toast + map pin with pickup distance and passenger destination (waypoint or preset landmark).
  3. Accept hail, pick up passenger, and drive while the **server-authoritative meter** tracks distance every 2 seconds.
- **Social / Multiplayer Mechanics:**
  - Passenger sets a map waypoint before or during boarding; driver GPS tracks pickup and drop-off automatically.
  - Live fare ticks in the Mini-HUD; settles automatically on drop-off (`>= 100 m`) with 1–5 star driver rating (`/civjobs rate <playerId> <1-5> [opId] [jobId] [tag]`) and optional tip.
  - Executive Chauffeur tier (**Premier** `>= 4.80★` rating) unlocks multi-stop VIP charter bookings and `Chevalier Emperor` limos.
- **Reputation & Service Tiers:** Standard City Cab -> Executive Sedan (**Top Rated**) -> `Chevalier Emperor` Chauffeur (**Premier**).
- **Low-Pop / Solo Fallback:** Built-in **NPC Street-Hail Passengers** (`Open77.npcs`) spawn at Night City plazas and pay fares + minigame-scaled tips whenever no player passengers are hailing (only live player passengers submit 1–5★ ratings).
- **Key OPEN//77 APIs:** `Open77.vehicles` (`getPosition`, `getPlayerSeat`), `Open77.map`, `open77_blips`, `open77_notifications`, `open77_npcs` (optional).

---

### Track 7: Sanitation, Salvage & Vehicle Recovery *(Industrial & Towing)*

- **Night City Flavor & Locations:** Rancho Coronado scrapyards, Watson waste routes, Badlands reclamation yards, and citywide roadside recovery.
- **Shift & Core Loop:**
  - **Sanitation:** Follow district dumpster routes (`open77_containers` nodes), bag & carry waste (`open77_actions`), load sanitation truck, tip at reclamation drop.
  - **Salvage:** Cut/pry wreck nodes (`open77_containers`) using durable tools (cutting torch / crowbar wear) paired with the **Torch Heat-Control Minigame** (higher scrap yield + lower tool wear on clean cuts), crate scrap, and haul to buyer counter.
  - **Vehicle Recovery / Impound Towing:** Respond to stranded player breakdowns or NCPD/admin impound tags; `ALT + click` vehicle (`open77_contextmenu`), complete the **Winch Tension Balance Minigame**, haul to depot/garage, and log recovery ticket.
- **Social / Multiplayer Mechanics:**
  - Players whose vehicles are disabled or out of fuel (`open77_fuel`) can request roadside recovery or fuel delivery.
  - Co-op salvage crews share wreck-yard clearing bonuses; drivers and loaders split freight payouts.
- **Reputation & Service Tiers:** Street Sweeper / Yard Pickup -> Recovery Truck (**Top Rated**) -> Heavy Container Hauler (**Premier**).
- **Low-Pop / Solo Fallback:** Built-in **NPC Stranded Motorists & Yard Callers** (`Open77.npcs`) provide continuous breakdown recovery, dumpster route, and regrowing wreck salvage dispatches.
- **Key OPEN//77 APIs:** `open77_containers`, `open77_actions`, `open77_contextmenu`, `Open77.vehicles`, `Open77.props`.

> [!WARNING]
> **Towing Physics Fallback Note:** Dynamic vehicle-to-flatbed attachment physics can vary across client builds and routing-bucket transitions. `open77_civjobs` supports a primary flatbed-attach mode where supported, plus a reliable **controlled winch-and-load fallback** (timed `open77_actions` winch bar + server-owned towed-vehicle state transfer to the depot drop point).

---

## 5. Hybrid UI & UX Specification

The interface pairs an **offline-bundled WebUI SPA (`web/`)** (zero external fonts, CDNs, or network calls, styled in Night City dark charcoal, amber, and cyan) with **native OPEN//77 world prompts and map overlays**.

### WebUI Surfaces (`web/`)

1. **Job Agency & Shift Terminal (Modal, `webui.modal` + `webui.cursor`)**
   - Browse all 7 enabled civilian tracks, Uber-style star rating (`1.00–5.00★`), dynamic reputation badge (**New / Verified / Top Rated / Premier / Low Rated**), reliability %, and completed jobs.
   - Preview company uniform & fleet vehicle tier before clicking **Clock In**.
   - View shift earnings log (paychecks, base payouts, tips, commissions) and **Clock Out**.
2. **Merchant Stock & Tent Dashboard (Modal)**
   - **Tent Controls:** Deploy or pack up street tent within nearby approved vendor zones; set custom shop sign name.
   - **Live Rack / Pantry Inventory:** View current stocked SKUs/ingredients, remaining quantities, and retail price sliders (clamped to server bounds).
   - **Wholesale Ordering (64-Item Batched Catalogue):** Search and select clothing SKUs or ingredient crates, view wholesale + delivery fees, and submit orders directly into the Supply Chain.
   - **Live Supply Tracker:** Real-time order pipeline (`Ordered -> Retrieving -> At Depot -> Out for Delivery -> Delivered`).
3. **Active Shift Mini-HUD (Click-Through Overlay)**
   - Compact corner badge showing active job, duty timer, current objective + distance, and running shift earnings (`base + tips`). Automatically hides when off-duty or paused.
4. **Contextual Job Panels**
   - **Stylist Lookbook & Fitting POS:** Body-family filtered view of garments *stocked on the boutique's rack*, slot toggles (`Head`–`Feet` + `Hide Slot`), live preview trigger, and itemized bill builder.
   - **Food Stand Counter & Order Queue:** Active customer tickets, pass-tray slots, and quick *Serve* buttons.
   - **Cab Dispatch & Live Meter:** Incoming hail cards, active ride distance/fare readout, and driver star-rating summary.

### Cyberpunk Skill Minigame Suite (`web/minigames/`)

Every minigame runs for `5–10 s` on a server-issued one-shot challenge token/seed and can be globally tuned or switched to accessibility/auto-pass mode by server operators (`Config.Minigames.enabled` / `accessibilityMode`):

| Minigame | Job Track(s) | Mechanic | Success / Mastery Bonus | Miss / Fail Outcome |
| :--- | :--- | :--- | :--- | :--- |
| **Grill / Wok Heat & Timing** | Street Food Stand | Hold temperature needle inside target searing band (`6 s`). | *Prime / Masterchef* dish (+needs potency, +tip). | *Scorched* dish (lower value or retry). |
| **Quick Tailoring / Fit Adjustment** | Boutique & Stylist | Align 3 garment trim/hem pins cleanly (`5–8 s`). | *Custom Tailored* bonus (+stylist commission). | Standard off-the-rack fit (sale still proceeds). |
| **Cargo Load & Manifest Scan** | Goods Retrieval & Delivery | Balance weight distribution bars / scan fragile crate barcodes (`5–7 s`). | Zero fragility loss + speed/condition payout bonus. | Minor condition deduction; cargo still delivers. |
| **Circuit / Voltage Calibration** | Utility Tech | Match 3-node frequency / route power safely (`6–9 s`). | Instant repair completion + surge bonus payout. | Local spark VFX (`Open77.effects`) + brief retry. |
| **Torch Heat & Winch Tension** | Salvage & Recovery | Feather torch temperature / winch cable tension bar (`6–9 s`). | Higher scrap yield, less tool wear, faster tow hookup. | Extra tool durability wear / slower hookup retry. |

### Native & Platform UI Surfaces

- **World Anchors (`open77_worldui` / `open77_interactions`):** Clean 3D ground rings and `E`/`F`/`R`/`Y` prompts at fixed/deployed stalls, fitting pads, drop-off mats, depots, wrecks, and SCSM machines.
- **Player & Vehicle Context (`open77_contextmenu`):** `ALT + click` on nearby players (*Offer Styling Session*, *Hand Receipt*) or vehicles (*Tow / Recover Vehicle*, *Load Cargo*).
- **Consented Offers (`open77_player_interactions`):** Standardized `Y`/`N` accept/decline cards showing exact item/service, price, and tip before money moves.
- **Map & Toasts (`Open77.map`, `open77_blips`, `open77_icons`, `open77_notifications`, `open77_uikit`):** Custom Lucide SVG map blips, auto-updating GPS routes, and concise progress/alert toasts.

---

## 6. Data Model & Persistence Schema

Inside `Open77.database.ready(...)`, the server initializes parameterized SQL tables with `CREATE TABLE IF NOT EXISTS`. All records are keyed by the server-authoritative `character_key` (never raw unvalidated client IDs).

### SQL Schema (`sql/001_civjobs.sql`)

```sql
CREATE TABLE IF NOT EXISTS civjobs_profiles (
    character_key       VARCHAR(128) PRIMARY KEY,
    standalone_cash     BIGINT NOT NULL DEFAULT 0,
    standalone_bank     BIGINT NOT NULL DEFAULT 0,
    total_shifts        INT NOT NULL DEFAULT 0,
    total_earned        BIGINT NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_job_reputation (
    character_key       VARCHAR(128) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    completed_jobs      INT NOT NULL DEFAULT 0,
    cancelled_jobs      INT NOT NULL DEFAULT 0,
    rating_sum          INT NOT NULL DEFAULT 0,
    rating_count        INT NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (character_key, job_id)
);

CREATE TABLE IF NOT EXISTS civjobs_shifts (
    shift_id            VARCHAR(64) PRIMARY KEY,
    character_key       VARCHAR(128) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    work_epoch          INT NOT NULL,
    clock_in_at         TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    clock_out_at        TIMESTAMP NULL,
    paycheck_earned     BIGINT NOT NULL DEFAULT 0,
    task_earned         BIGINT NOT NULL DEFAULT 0,
    tips_earned         BIGINT NOT NULL DEFAULT 0,
    status              VARCHAR(16) NOT NULL DEFAULT 'active'
);

CREATE TABLE IF NOT EXISTS civjobs_stalls (
    stall_id            VARCHAR(64) PRIMARY KEY,
    owner_key           VARCHAR(128) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    mode                VARCHAR(16) NOT NULL,
    zone_id             VARCHAR(64) NULL,
    shop_name           VARCHAR(64) NOT NULL,
    pos_x               DOUBLE NOT NULL DEFAULT 0,
    pos_y               DOUBLE NOT NULL DEFAULT 0,
    pos_z               DOUBLE NOT NULL DEFAULT 0,
    yaw                 DOUBLE NOT NULL DEFAULT 0,
    is_deployed         TINYINT(1) NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_stall_inventory (
    stall_id            VARCHAR(64) NOT NULL,
    item_type           VARCHAR(16) NOT NULL,
    item_record         VARCHAR(128) NOT NULL,
    quantity            INT NOT NULL DEFAULT 0,
    retail_price        BIGINT NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (stall_id, item_type, item_record)
);

CREATE TABLE IF NOT EXISTS civjobs_supply_orders (
    order_id            VARCHAR(64) PRIMARY KEY,
    stall_id            VARCHAR(64) NOT NULL,
    merchant_key        VARCHAR(128) NOT NULL,
    category            VARCHAR(16) NOT NULL,
    items_json          TEXT NOT NULL,
    wholesale_cost      BIGINT NOT NULL,
    delivery_fee        BIGINT NOT NULL,
    status              VARCHAR(24) NOT NULL,
    depot_id            VARCHAR(64) NULL,
    retriever_key       VARCHAR(128) NULL,
    courier_key         VARCHAR(128) NULL,
    drop_pos_json       TEXT NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_transactions (
    op_id               VARCHAR(64) PRIMARY KEY,
    kind                VARCHAR(32) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    actor_key           VARCHAR(128) NOT NULL,
    counterparty_key    VARCHAR(128) NULL,
    amount              BIGINT NOT NULL,
    tip_amount          BIGINT NOT NULL DEFAULT 0,
    society_cut         BIGINT NOT NULL DEFAULT 0,
    payload_json        TEXT NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_wardrobe_purchases (
    purchase_id         VARCHAR(64) PRIMARY KEY,
    character_key       VARCHAR(128) NOT NULL,
    stylist_key         VARCHAR(128) NULL,
    slot_name           VARCHAR(32) NOT NULL,
    item_record         VARCHAR(128) NOT NULL,
    price_paid          BIGINT NOT NULL,
    purchased_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_ratings (
    rating_id           VARCHAR(64) PRIMARY KEY,
    job_id              VARCHAR(32) NOT NULL,
    target_key          VARCHAR(128) NOT NULL,
    rater_key           VARCHAR(128) NOT NULL,
    score               TINYINT NOT NULL,
    op_id               VARCHAR(64) NOT NULL UNIQUE,
    tag                 VARCHAR(32) NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);
```

### `Open77.kvp` Fallback Layout

When a server runs without SQL configured (`not Open77.database.isReady()`), the persistence bridge transparently stores JSON-encoded equivalents under deterministic keys and uses `Open77.kvp.compareAndSet` for balance, stock, and reputation mutations:
- `civjobs:profile:<character_key>`
- `civjobs:rep:<character_key>:<job_id>`
- `civjobs:stall:<stall_id>`
- `civjobs:stall_inv:<stall_id>`
- `civjobs:supply_order:<order_id>`
- `civjobs:tx:<op_id>` (idempotency receipt check)
- `civjobs:wardrobe:<character_key>`

---

## 7. Security, Anti-Exploit & Serious RP Safeguards

| Threat / Edge Case | Server-Authoritative Mitigation |
| :--- | :--- |
| **Stale Offers / Mid-Action Clock-Out** | Every action, POS offer, and vehicle lease captures the worker's `workEpoch`. Clocking out increments `workEpoch`, immediately invalidating pending animations, offers, and payouts (`stale_job_epoch`). |
| **Duplicate Payout / Replay Attacks** | Every value-moving step generates a unique `opId` checked against `civjobs_transactions` (or `Open77.kvp`). Replayed client calls return the existing receipt without double-paying. |
| **Deployable Tent Griefing & Clutter** | Tents can only deploy inside whitelisted vendor `open77_zones`, enforce minimum inter-tent spacing and a max of 1 active tent per character, and auto-pack after a configurable disconnect/absence timeout while persisting all rack/pantry inventory safely. |
| **Supply Chain Escrow & Self-Farming** | Wholesale + delivery fees are escrowed at order creation; anti-self-deal rules block full courier/hauler payouts and completion credit if a player attempts to retrieve or deliver their own merchant orders; configurable timeouts either convert overdue orders to merchant self-pickup or refund escrow. |
| **Minigame Spoofing** | Server generates a one-shot challenge token/seed per minigame launch and enforces realistic min/max elapsed durations (`>= 3 s`, `<= 25 s`) before granting quality or payout bonuses. |
| **AFK Paycheck Farming** | Periodic shift paychecks only pay out if the worker recorded at least one server-verified job action within the current paycheck window. |
| **P2P Collusion / Rating Boosting** | Food Stand and Boutique prices/markups are clamped to server-configured min/max bands; self-ratings are blocked, each transaction `opId` accepts at most one rating, and repeated ratings between the same two characters are rate-limited (`pairRatingCooldownSec`). |
| **Taxi Meter Teleport Exploits** | The 2-second meter poll uses server vehicle positions (`Open77.vehicles.getPosition`), requires the driver in `seat_front_left`, and ignores any single-tick jump exceeding `120 m`. |
| **Crash / Disconnect / Resource Reload** | Player drop and resource stop hooks release `open77_appearance` temporary uniforms/try-on outfits, cancel open POS offers, free `open77_actions` spot claims, pack up player tents cleanly, and reclaim abandoned fleet vehicles. |
| **RP Identity Privacy & Command Hygiene** | Server payloads respect `jobs_identity` privacy (never leaking raw account GUIDs or stranger names). All chat commands are namespaced under `/civjobs` so they never collide with `/wardrobe`, `/heal`, `/car`, or `/delamain`. |

---

## 8. Proposed Resource Layout & `open77.lua` Manifest

### Directory Structure

```text
open77_civjobs/
├── open77.lua
├── shared/
│   ├── config.lua            -- Per-job toggles, reputation tiers, supply chain & minigame settings
│   ├── uniforms.lua          -- Curated clothing slot tables per job & body family
│   ├── locations.lua         -- Measured vendor zones, docks, depots, stalls, wrecks
│   └── items_catalogue.lua   -- Dishes, wholesale crates, tools, and boutique filter tags
├── server/
│   ├── main.lua              -- Boot sequence, bridge discovery, command registration
│   ├── core/
│   │   ├── duty.lua
│   │   ├── stalls.lua        -- Deployable tents, fixed booths, live rack & pantry stock
│   │   ├── supply_chain.lua  -- Wholesale orders, escrow, depot staging, timeouts
│   │   ├── reputation.lua    -- Uber-like 1-5 star ratings, reliability %, service tiers
│   │   ├── fleet.lua
│   │   ├── dispatcher.lua
│   │   ├── npc_clientele.lua -- Built-in NPC customers/contracts across all 7 jobs
│   │   └── pos.lua
│   ├── bridges/
│   │   ├── economy.lua
│   │   ├── inventory_needs.lua
│   │   ├── jobs_identity.lua
│   │   ├── wardrobe.lua
│   │   └── persistence.lua
│   └── jobs/
│       ├── streetfood.lua
│       ├── stylist.lua
│       ├── retrieval.lua
│       ├── delivery.lua
│       ├── utility.lua
│       ├── cab.lua
│       └── industrial.lua
├── client/
│   ├── main.lua              -- WebUI lifecycle, keybinds, HUD state sync
│   ├── core/
│   │   ├── map_blips.lua
│   │   ├── context.lua
│   │   ├── tent_placement.lua
│   │   ├── minigames.lua
│   │   └── notifications.lua
│   └── jobs/
│       ├── streetfood.lua
│       ├── stylist.lua       -- Batched Lookbook stream & fitting pad zone events
│       ├── retrieval.lua
│       ├── delivery.lua
│       ├── utility.lua
│       ├── cab.lua
│       └── industrial.lua
├── web/
│   ├── index.html
│   ├── styles.css
│   ├── app.js
│   └── minigames/
│       ├── grill.js
│       ├── tailoring.js
│       ├── cargo.js
│       ├── circuit.js
│       └── torch_winch.js
├── sql/
│   └── 001_civjobs.sql
└── tests/
    └── test_civjobs_core.lua
```

### Draft `open77.lua` Manifest

```lua
resource "open77_civjobs"
version "0.1.0"
open77_version "*"
auto_start true
reload_policy "transactional"

dependencies {
    "open77_actions >=0.1.0",
    "open77_appearance >=0.2.0",
    "open77_player_interactions",
    "open77_contextmenu",
    "open77_worldui",
    "open77_containers",
    "open77_devices",
    "open77_uikit",
    "open77_notifications",
    "open77_blips",
    "open77_icons",
    "open77_zones",
    "open77_groundcircle",
    "open77_seating",
    "open77_furniture",
    "open77_helditems",
    "open77_vehicles",
}

permissions {
    "network.events",
    "database.access",
    "state.write",
    "runtime.commands",
    "world.vehicles",
    "world.vehicles.appearance",
    "world.props",
    "world.effects",
    "world.npcs",
    "players.interactions.control",
    "players.attachments.control",
    "map.control",
    "map.read",
    "webui.cursor",
    "webui.modal",
}

shared_scripts {
    "shared/config.lua",
    "shared/uniforms.lua",
    "shared/locations.lua",
    "shared/items_catalogue.lua",
}

server_scripts {
    "server/bridges/*.lua",
    "server/core/*.lua",
    "server/jobs/*.lua",
    "server/main.lua",
}

client_scripts {
    "client/core/*.lua",
    "client/jobs/*.lua",
    "client/main.lua",
}

web_files {
    "web/**",
}

web_ui_page "web/index.html"
web_ui_auto_create false

server_exports {
    "getPlayerShift",
    "getJobReputation",
    "recordJobRating",
    "getActiveNpcClient",
    "spawnNpcClientForWorker",
    "isOnDuty",
    "createSupplyOrder",
    "getSupplyOrders",
    "getStallInventory",
}
```

---

## 9. Phased Implementation Roadmap

| Phase | Scope | Exit Criteria |
| :--- | :--- | :--- |
| **Phase 0: Core, Stalls, Supply Chain & Minigame Engine *(Done)*** | Resource skeleton, `open77.lua`, SQL + KVP persistence, 5 Bridge adapters, `duty`, `stalls`, `supply_chain`, `reputation`, `fleet`, `pos`, Job Agency WebUI + Mini-HUD + reusable Minigame Host. | Player can clock in/out, deploy/pack a tent in a vendor zone, earn an AFK-gated paycheck, and persist profiles/stalls/orders across restarts. |
| **Phase 1: End-to-End Social Commerce & Supply Chain Vertical Slice *(Done)*** | **Street Food Stand** (grill VFX, pass tray, `rp_needs`, `heldItems`, catering fallback) + **Boutique & Stylist** (64-item stocked Lookbook, live `open77_appearance` try-on, tailoring minigame, wardrobe commit) + **Goods Retrieval** & **Last-Mile Delivery** (cargo & hand-off minigames, standing contracts). | Full loop works: Merchant orders SKUs/ingredients -> Retriever hauls Docks to Depot -> Courier delivers to live Tent mat -> Merchant unpacks -> Customer tries on / eats and pays atomically. |
| **Phase 2: City Utility & Passenger Transit *(Done)*** | **Utility Tech Maintenance** (`open77_devices`, `electric.arc` / `electric.industrial_arm` VFX, circuit calibration minigame, co-op substations, merchant service calls) + **Cab / Chauffeur** (server-authoritative 2s meter, anti-teleport guard, atomic settlement & ratings). | Techs diagnose/repair overridden SCSM & substations; Cab drivers accept hails, run the server meter, and receive 1–5 star ratings. |
| **Phase 3: Industrial Operations *(Done)*** | **Sanitation, Salvage & Towing** (`open77_containers`, `open77_fuel`, torch heat & winch tension minigames, tool durability, co-op yard bonus, controlled winch-load vehicle recovery fallback). | Sanitation/Salvage workers haul bins/crates with tool wear; Recovery drivers tow stranded/impounded vehicles to depots. |
| **Phase 4: Hardening, Adapters & Coordinates *(Done)*** | OPX//77 (`opx_infinity`) & `rp_*` (`rp_economy`, `rp_bank`, `rp_jobs`, `rp_inventory`, `rp_needs`, `rp_identity`) adapter verification, walked Night City coordinate pack (`measured = true`), disconnect/crash recovery, `/civjobs diag`, and automated Lua 5.4 unit test suite. | Offline unit suites pass; multiplayer bridge verification, conflict-free toggling alongside `rp_*` resources, and clean disconnect/crash recovery verified. |

---

## 10. Platform Constraints, Technical Risks & Locked Decisions

### Locked-In Design Decisions

- [x] **Separate Supply Chain Careers:** Upstream **Goods Retrieval** (docks to fulfillment depots) and downstream **Last-Mile Delivery** (depots to live storefronts and tents) are distinct jobs.
- [x] **Player-Deployed Tents & Self-Stocked Boutiques:** Players deploy their own street tents/stalls in approved vendor zones, order specific clothing SKUs and ingredients via the **Merchant Stock & Ordering Dashboard**, unpack delivered crates, and sell directly from live rack/pantry inventory.
- [x] **Interactive Cyberpunk WebUI Minigames:** Skill-based `5–10 s` WebUI minigames enhance cooking, tailoring, cargo loading/delivery, utility repairs, salvage torching, and winching (with server token validation and an operator accessibility toggle).
- [x] **Phase 0 + Phase 1 Vertical Slice First:** Proves deployable tents, the Merchant Dashboard, the two-stage supply chain, `social_pos`, and `open77_appearance` live try-on end-to-end early.

### Verified Technical Constraints & Risks

1. **Single Temporary-Outfit Owner (`open77_appearance`):** Customers wearing another resource's temporary outfit (e.g., an active shift uniform) cannot enter a Stylist Try-On session simultaneously. Mitigation: pre-check before starting the session and instruct the customer to clock out first.
2. **Lua-to-WebUI 1,024-Value Limit:** Sending the entire ~1,800-item clothing catalogue in one event will fail. Mitigation: paginate both the Merchant Wholesale Ordering Dashboard and Stylist Lookbook in 64-item batches with server-side slot/search filtering.
3. **Deployable Tent Prop Budget & Zone Enforcement:** Unchecked prop spawning or invalid `.mesh` paths can clutter streets or render white placeholder slabs. Mitigation: validate every tent prop against `Open77.props.catalog()`, restrict deployment to approved `open77_zones` with spacing/per-district caps, and auto-pack tents on disconnect/timeout.
4. **Supply Chain Deadlock Prevention:** If no Retrievers or Couriers are online when a Merchant places a wholesale order, stalls could stall out. Mitigation: configurable `autoStageTimeoutSec` (promoting unretrieved orders to depot), Merchant self-pickup fallback, and an optional `infiniteStock = true` config switch for quiet servers.
5. **Measured Night City Coordinates:** Guessed coordinates frequently float, clip into terrain, or collide with crowd NPCs. Mitigation: author all vendor zones, docks, depots, and wreck anchors by walking them in-game and flagging `measured = true` in `shared/locations.lua`.
6. **Towing Physics Variance & `rp_*` Coexistence:** Flatbed attachment physics can vary across builds (mitigated by the winch-and-load fallback), and servers running `open77-resources/rp` can disable overlapping tracks (`rp_delamain`, `rp_streetfood`, `rp_salvage`) via `shared/config.lua`.
