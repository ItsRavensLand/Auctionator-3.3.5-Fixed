# Auctionator 3.3.5 Fixed — FastDB Edition

<p align="center">
  <img src="assets/icon-small.png" alt="Auctionator FastDB Icon" />
</p>

### _Tested on WotLK 3.3.5a (Warmane) • Maintained by Council of Nerds_

Auctionator is designed for casual and power Auction House users alike, making buying, selling, undercutting, and price-checking fast and effortless on WotLK 3.3.5a.

*Original author: `Zirco` • Forked & upgraded with the FastDB engine.*

## Screenshots

<p align="center">
  <img src="assets/ah-window.png" alt="Auctionator Sell Tab with Fast Scan" />
  <br /><br />
  <img src="assets/tooltip-fastdb.png" alt="Instant FastDB Tooltip Pricing" />
</p>

## Installation
- Direct download: [Download ZIP](https://github.com/ItsRavensLand/Auctionator-3.3.5-Fixed/archive/refs/heads/main.zip)
- Extract the `Auctionator` folder directly into `World of Warcraft 3.3.5a/Interface/AddOns/`.
- Launch WoW and make sure *Load out of date AddOns* is enabled if needed.

## FastDB Edition Features
- **FastDB Packed Engine:** Ultra-low-memory `itemID`-keyed price database (stays under ~10 MB RAM instead of heavy bloated tables).
- **Instant `O(1)` Tooltips:** Hover any item in bags, chat, or AH to see live **Auction** lowest buyout (with scan age) + outlier-filtered **Auction Avg** in microseconds.
- **1-Click Bag Scan (Right-Click):** Right-click the **Fast Scan** button (or type `/atr bagscan`) to scan **only tradeable items in your bags** in seconds — no waiting through 2,500+ AH pages!
- **Warmane-Safe Full Scanner (Left-Click):** Throttled page scanner (~0.85s/page) built to prevent server disconnects, plus **Passive Auto-Capture** that automatically saves prices from every normal AH search you do.
- **Slash Commands:**
  - `/atr bagscan` — Scan only tradeable (non-soulbound) items in your bags
  - `/atr fastscan` — Start Warmane-safe whole-AH page scan
  - `/atr stopscan` — Stop an active scan (all scanned pages are already saved)
  - `/atr stats` — Show total indexed items & exact Auctionator RAM usage
- **3.3.5a Fixes & ElvUI Skinning:** Fixed nil global skin errors and cleaned up ElvUI styling.

## Original Fork Improvements
- Modern "Inventory" panel on the Sell tab for quick listing.
- Alt-Right-Click bag listing support.
- Query timeouts to prevent infinite scan hangs.
- Performance fixes when changing zones.
