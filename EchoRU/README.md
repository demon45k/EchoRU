# EchoRU — Pure Russian Voiceover for English WoW (Interface 16001)

<p align="center">
  <img src="https://raw.githubusercontent.com/demon45k/EchoRU/main/assets/EchoRU-Logo-400x400.png" alt="EchoRU Logo" width="220" />
</p>

**EchoRU** adds full Russian voiceover to World of Warcraft (WoW Forever `1.60.1`) while keeping **100% of the game text, UI, quests, tooltips, and chat in English**.

Created by **Tauren_Crazy** — no Talking Head clutter, no Russian subtitles, no font overrides, no minimap buttons, no extra bloat — just clean, zero-delay Russian audio.

---

## Features

- **Quests (5,929 quests / 14,412 audio files):** Russian voiceover for quest descriptions and turn-ins, matching player gender (`_m`/`_f`) and NPC-specific voices, with an automatic queue.
- **Speaker Button Next to Every Quest:** Clickable speaker icon next to voiced quests in the Quest Tracker (supports Blizzard default tracker, **Questie**, **EllesmereUI**, and **DaylightUI**) plus `Play / Stop` buttons on Quest, Quest Log, and Book windows.
- **World NPCs, Mobs & City Guards (5,358 audio files):** Full English-client matching for monster/NPC speech and city guard directions.
- **Classic Dungeon & Raid Bosses (94 official Blizzard `ruRU` studio lines):** Russian studio dubbing for iconic Classic bosses (VanCleef, Mr. Smite, Arugal, Whitemane, Mograine, Herod, Doan, Vishas, Thalnos, Ragnaros, Nefarian, Hakkar, Kel'Thuzad, Patchwerk, and more), verified by both boss name and quote.
- **Player Character Voices (Official Blizzard `ruRU` studio actors — all 24 race/gender combinations, including Skyborne):**
  - Combat & gameplay error speech (`Out of range`, `Not enough mana/rage/energy`, `Ability is not ready`, `You are dead`, `Nothing to attack`, etc.) — automatically yields while a quest/book/world voice is playing so combat spam never talks over quests.
  - Voice emotes (`/hello`, `/bye`, `/thanks`, `/charge`, `/flee`, `/healme`, `/oom`, `/laugh`, `/cry`, `/silly`, `/flirt`, `/moo`, `/train`, etc.).
- **NPC Greetings & Farewells (Official Blizzard `ruRU` studio actors):** Authentic Russian race/gender greetings and farewells for vendors, trainers, bankers, guards, and gossip NPCs.
- **Books, Letters, Plaques & Dungeon Narrator (3,474 audio files):** Multi-page book narration with automatic page flipping, plus Dungeon & Boss narration (Zone Lore narration is OFF by default and optional via `/eru lore on`).
- **Zero Overlap With English Audio:** Uses authoritative `1.60.1` DB2 SoundFileDataID muting (`MuteSoundFile`) for `NPCSounds`, `VocalUISounds`, `EmotesTextSound`, and Classic bosses so English voices do not play over Russian voices.
- **Zero Delay & Lightweight:** ~1.3 MB total Lua footprint; instant playback with no artificial greeting delays.

---

## Modular Addon Structure & Downloads

Download all release packages from **[GitHub Releases (Latest)](https://github.com/demon45k/EchoRU/releases/latest)**.

**EchoRU** is split into 5 independent, modular addon folders so you can install only the voice packs you want (or all of them together) without relying on any third-party addon:

| Folder / Release ZIP | Contents | Audio Files | Size |
|---|---|---|---|
| **`EchoRU`** ([EchoRU-1.0.0.zip](https://github.com/demon45k/EchoRU/releases/download/v1.0.0/EchoRU-1.0.0.zip)) | **Core Engine (Required)** — playback engine, quest tracker speaker buttons, UI controls, settings & DB2 mute tables | Engine only | 0.14 MB |
| **`EchoRU_Quests`** ([EchoRU_Quests-1.0.0.zip](https://github.com/demon45k/EchoRU/releases/download/v1.0.0/EchoRU_Quests-1.0.0.zip)) | Quest descriptions & turn-in Russian voiceover (`Sounds\q\`) | 14,412 `.ogg` | 1.53 GB |
| **`EchoRU_World`** ([EchoRU_World-1.0.0.zip](https://github.com/demon45k/EchoRU/releases/download/v1.0.0/EchoRU_World-1.0.0.zip)) | World NPCs, mobs & city guard directions (`Sounds\w\`) | 5,358 `.ogg` | 166 MB |
| **`EchoRU_Books`** ([EchoRU_Books-1.0.0.zip](https://github.com/demon45k/EchoRU/releases/download/v1.0.0/EchoRU_Books-1.0.0.zip)) | Books, letters, plaques, dungeon narrator & optional zone lore (`Sounds\b\`) | 3,474 `.ogg` | 437 MB |
| **`EchoRU_Voices`** ([EchoRU_Voices-1.0.0.zip](https://github.com/demon45k/EchoRU/releases/download/v1.0.0/EchoRU_Voices-1.0.0.zip)) | Official Blizzard `ruRU` player errors, emotes, NPC greetings (24 race/gender combos incl. Skyborne) & Classic boss lines (`Sounds\{p,e,g,boss}\`) | 1,919 `.ogg` | 34 MB |

### How to Install
1. Extract **`EchoRU`** (required) plus whichever `EchoRU_*` voice packs you want directly into your `Interface\AddOns\` folder so that:
   - `Interface\AddOns\EchoRU\EchoRU.toc`
   - `Interface\AddOns\EchoRU_Quests\EchoRU_Quests.toc`
   - `Interface\AddOns\EchoRU_World\EchoRU_World.toc`
   - `Interface\AddOns\EchoRU_Books\EchoRU_Books.toc`
   - `Interface\AddOns\EchoRU_Voices\EchoRU_Voices.toc`
2. **Completely restart the game** (`/reload` is not enough for newly added `.ogg` audio files).
3. Test in-game with `/eru test`.

> **Note:** If you install `EchoRU` without `EchoRU_Voices`, English player/NPC/boss voices are **not** muted — muting only activates for categories whose Russian voice pack is installed.

---

## Slash Commands & Settings

Open native WoW settings at **`Esc → Options → AddOns → EchoRU`**, or use `/eru` (`/echoru`):

| Command | Action |
|---|---|
| `/eru` | Show status and command list |
| `/eru on` / `/eru off` | Master enable / disable |
| `/eru stop` | Stop current audio & clear queue |
| `/eru play` | Replay last quest / book voiceover |
| `/eru test` | Play a short test voiceover |
| `/eru quests [on\|off]` | Toggle quest voiceover |
| `/eru world [on\|off]` | Toggle world NPC & mob voiceover |
| `/eru guards [on\|off]` | Toggle city guard directions |
| `/eru bosses [on\|off]` | Toggle Classic boss Russian dub |
| `/eru player [on\|off]` | Toggle player combat error speech |
| `/eru emotes [on\|off]` | Toggle player voice emotes |
| `/eru greetings [on\|off]` | Toggle NPC greetings & farewells |
| `/eru books [on\|off]` | Toggle books, letters & plaques |
| `/eru dungeon [on\|off]` | Toggle dungeon & boss narrator |
| `/eru lore [on\|off\|reset]` | Toggle or reset optional zone lore narrator |
| `/eru tracker [on\|off]` | Toggle Quest Tracker speaker icons |
| `/eru buttons [on\|off]` | Toggle Quest/Book window Play buttons |
| `/eru channel dialog\|master` | Switch audio channel |
| `/eru options` | Open Settings panel |

Keybindings are available under **`Esc → Options → Keybindings → AddOns → EchoRU`**.

---

## Краткая инструкция (RU)

**EchoRU** добавляет полную русскую озвучку в английский клиент WoW Forever (`1.60.1`), оставляя весь текст игры на английском языке — без субтитров, без «говорящей головы» и без лишних модулей.

1. Распакуйте обязательную папку `EchoRU` и нужные голосовые пакеты (`EchoRU_Quests`, `EchoRU_World`, `EchoRU_Books`, `EchoRU_Voices`) в `Interface\AddOns\`.
2. **Полностью перезапустите игру** (`/reload` не видит новые `.ogg` файлы).
3. Проверка звука: `/eru test`. Настройки: `Esc → Options → AddOns → EchoRU` или `/eru`.

---

## License & Credits

Addon code is released under the **MIT License** (see `LICENSE`). See `CREDITS.txt` for full third-party and Blizzard Entertainment attribution.
