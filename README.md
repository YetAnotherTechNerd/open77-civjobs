# open77_civjobs — Night City Civilian Jobs & Social Commerce

Modular civilian careers, player-deployed street tents, merchant wholesale ordering, two-stage supply chain, and WebUI skill minigames for **OPEN//77** (*Cyberpunk 2077* multiplayer, Lua 5.4).

## Status

- **Phase 0 (Implemented):** Core resource skeleton, `open77.lua` manifest, SQL (`001_civjobs.sql`) + `Open77.kvp` fallback persistence, 5 framework bridge adapters (`persistence`, `jobs_identity`, `economy`, `inventory_needs`, `wardrobe`), server core engines (`reputation`, `duty`, `stalls`, `supply_chain`, `fleet`, `dispatcher`, `npc_clientele`, `pos`, `minigames`), client core controllers, offline-bundled WebUI SPA (Job Agency, Merchant Stock & Tent Dashboard, Active Shift Mini-HUD, Minigame Host), and unit test suite (`tests/test_civjobs_core.lua`).
- **Built-In NPC Clientele (All 7 Jobs):** Every job track automatically spawns Night City NPC customers, shoppers, dock foremen, parcel recipients, SCSM callers, cab hails, and breakdown motorists (`Open77.npcs`) whenever no live players are using your service—respecting real stall inventory and paying out with minigame-scaled tips (only live players affect 1–5★ reputation ratings).
- **Phases 1–4:** Job-track gameplay extensions (`streetfood`, `stylist`, `retrieval`, `delivery`, `utility`, `cab`, `industrial`), live `open77_appearance` fitting sessions, and walked Night City coordinates.

## Reputation (Uber-Style, No XP)

There are no XP levels. Each worker has a per-job reputation made of customer star ratings (1–5, optional short tag) and reliability (completed vs. cancelled jobs). Tiers are computed dynamically:

| Tier | Requirement | Paycheck | Perks |
| :--- | :--- | :---: | :--- |
| Low Rated | `>= 5` ratings, avg `< 3.50★` | `0.85x` | Entry vehicles only, smaller rack |
| New | `< 3` ratings | `1.00x` | Entry vehicles |
| Verified | `>= 3` ratings | `1.00x` | Standard vehicles |
| Top Rated | `>= 5` ratings, `>= 4.50★`, `>= 85%` reliability | `1.15x` | Vans, executive sedans, bigger rack, higher stylist commission cap |
| Premier | `>= 15` ratings, `>= 4.80★`, `>= 92%` reliability | `1.25x` | Chauffeur limo, heavy haulers, largest rack |

Ratings are limited to one per transaction, self-ratings are blocked, and repeat ratings between the same two characters are rate-limited. Tiers are tunable in `open77_civjobs/shared/config.lua` under `reputation`.

## Installation

1. Copy `open77_civjobs/` into your OPEN//77 server's `resources/` directory.
2. Ensure required platform resources (`open77_appearance`, `open77_player_interactions`, `open77_contextmenu`, `open77_worldui`, `open77_uikit`, `open77_notifications`, `open77_zones`, `open77_groundcircle`, `open77_vehicles`) are available, or run standalone with automatic bridge fallbacks.
3. Add `"open77_civjobs"` to your `server.jsonc` resource list (`auto_start true` is enabled in `open77.lua`).
4. Optional SQL setup: configure an OPEN//77 database in `server.jsonc`; `open77_civjobs` creates its tables automatically inside `Open77.database.ready(...)` and falls back to `Open77.kvp` if no SQL database is active.

## Commands & Keybinds

- `/civjobs agency` (or `F6` / `/civjobs_ui`) — Open the Job Agency & Shift Terminal.
- `/civjobs merchant` (or `F7` / `/civjobs_merchant`) — Open the Merchant Stock & Tent Dashboard.
- `/civjobs clockin <jobId>` — Clock into a civilian track (`streetfood`, `stylist`, `retrieval`, `delivery`, `utility`, `cab`, `industrial`).
- `/civjobs clockout` — Clock out of your active shift.
- `/civjobs tent deploy [shopName]` — Deploy a street tent inside an approved vendor zone.
- `/civjobs tent pack` — Pack up your active street tent (preserving all rack/pantry inventory).
- `/civjobs rate <playerId> <1-5> [opId] [jobId] [tag]` — Submit an Uber-style 1–5 star rating for a completed service.
- `/civjobs npc [spawn|serve|dismiss]` — Request, serve, or dismiss an NPC client for your active shift.
- `/civjobs status` — Print current shift, work epoch, active tent, and persistence backend.

## Verification

Run the Lua 5.4 core test suite (requires `lua` 5.4 in PATH):

```powershell
Set-Location C:\Users\pashk\.gemini\antigravity\scratch\open77-civilian-jobs\open77_civjobs
lua tests/test_civjobs_core.lua
```
