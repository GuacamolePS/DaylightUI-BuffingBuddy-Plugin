![BuffingBuddy](Media/icon.png)

# BuffingBuddy (DaylightUI Plugin)

**BuffingBuddy** is a lightweight open-world buffing radar plugin for **DaylightUI**. While you travel outside of parties and raids, it scans nearby friendly players (via friendly nameplates, target, mouseover, and focus) who are in range and missing your class buffs, then lists them in a compact floating window for effortless one-click buffing.

---

## Installation

1. Download [**BuffingBuddy.zip**](https://github.com/GuacamolePS/Buffing-Buddy-Daylight-UI-Plugin/releases/latest/download/BuffingBuddy.zip) from the latest release (or browse all versions on the [**Releases**](https://github.com/GuacamolePS/Buffing-Buddy-Daylight-UI-Plugin/releases) page).
2. Extract the `BuffingBuddy` folder into your `Interface\AddOns\` directory.
3. Make sure **DaylightUI** is installed and enabled.

---

## Features

- **Open World Radar**: Automatically detects nearby players outside your party/raid who are in range and missing your class buffs (Mage, Priest, Druid, Paladin) — disabled inside instances.
- **One-Click Buffing**: Click any player in the floating window out of combat to cast the missing buff directly on them.
- **Smart Paladin Blessings**: Automatically picks the best Blessing based on the target's class (Might, Wisdom, or Kings) with fallback if they already have one.
- **Compact & Movable Window**: Appears only when someone nearby needs a buff, stays where you place it, sorts alphabetically, and scrolls smoothly when more than a few players are around.
- **Smart Filtering**: Toggles for rested areas and combat, plus automatic temporary hiding when a target already has a more powerful spell active.
- **Thank-You Whispers**: Optional customizable `/w` thank-you message (with `<name>` placeholder), 5-minute per-player anti-spam cooldown, and combat protection.
- **Look & Feel**: Integrated into DaylightUI's options with adjustable window width, visible row limit, font size, icon size, and a Preview mode.

---

## How Dynamic Buffs Work

### 1. Automatic Rank Selection & Equivalent Buffs
- **Level-Aware Rank Scaling**: When preparing a buff for a nearby player, BuffingBuddy checks the target's level and automatically picks the highest rank you know that they can receive.
- **Group / Greater Buff Awareness**: Players who already have a group or greater version of a buff (such as *Arcane Brilliance*, *Prayer of Fortitude*, *Gift of the Wild*, or *Greater Blessings*) are recognized as already buffed.
- **Stronger Spell Suppression**: If a cast fails because a more powerful spell is already active on the target, BuffingBuddy temporarily hides that buff for that player so it doesn't clutter your list.

### 2. Smart Paladin Blessings
Because a Paladin can only maintain one Blessing per player, BuffingBuddy dynamically selects the single best Blessing for each nearby player based on their class:

| Target Class | Blessing Priority |
| :--- | :--- |
| **Warrior, Rogue** | Blessing of Might → Blessing of Kings |
| **Mage, Priest, Warlock** | Blessing of Wisdom → Blessing of Kings |
| **Hunter, Druid** | Blessing of Kings → Blessing of Might → Blessing of Wisdom |
| **Shaman, Paladin** | Blessing of Kings → Blessing of Wisdom → Blessing of Might |

**How the fallback works:**
1. BuffingBuddy checks the priority list for the target's class and picks the first Blessing you have learned that is in range and missing on the target.
2. If the target already has your top-choice Blessing (e.g., from another Paladin), it automatically falls back to the next Blessing in that class's priority list.
3. If you already have one of your own Blessings active on that player, they won't be suggested again so you don't overwrite your own buff.

---

Designed to fit seamlessly into **DaylightUI**'s look.

Feedback and suggestions are always welcome!
