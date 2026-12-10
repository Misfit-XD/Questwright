# Changelog

All notable changes to Questwright, newest first.

Version numbers: a feature release raises the third number (1.0.2, 1.0.3). A release with only bug fixes adds a fourth number to the release it fixes (1.0.2.01, 1.0.2.02).

## 1.0.3 (2026-12-09)

**New: exact experience.** Quest experience now follows Forever's own rule: full experience up to five levels above the quest, then 80, 60 and 50 percent, never less than half. The numbers are no longer marked as estimates with "~". Low-level quests used to show far too little experience.

**New: questline totals.** Questline headers, the quest panel and the tree show how much experience the questline gives in total and how much is left, for example "2,100 of 3,400 XP left".

**New: every reward at a glance.** When a quest has more than three rewards, the row shows a "+N" box. Hover it to see all the rewards.

**Fixes: dungeons and zones**
- Dungeon level ranges now match the game's, for example Ruins of Lordaeron 15-22 and Ragefire Chasm 13-18. Raids and battlegrounds are fixed too.
- Zone level ranges are now correct, for example Mulgore 1-10. Capital cities no longer show a range.
- Several dungeon entrances pointed to the wrong place or nowhere. These now lead to the right door: Razorfen Kraul, Razorfen Downs, Naxxramas, Alterac Valley, Wailing Caverns, Zul'Gurub, Dire Maul, Gnomeregan and others.
- A few NPCs no longer appear in a zone called "Existing fail-safe".

**Fixes: which quests you can take**
- A quest that needs two quests that exclude each other no longer stays locked for good. One example is The Ruins of Kel'Theril.
- A quest closes once you take or finish the next quest in its chain.
- Quests are now hidden when the game does not offer them: after a certain quest is done, while another quest is in your log, before a quest that opens them, or once you have learned a spell.
- Quests the game marks done when you turn in another one are now picked up right away.
- Quests with nothing to do but talk to someone or deliver something now show as ready to turn in.
- Quest givers, turn-ins and the next quest of a chain no longer show the other faction's version.

**Fixes: errors and windows**
- Hovering NPCs inside dungeons and during combat no longer causes Lua errors.
- Opening a quest's zone on the world map is skipped during combat, where it could cause blocked-action errors.
- The mini window and bar now use your text size and theme even when opened before the full window.
- Reset window no longer puts the window partly off screen.
- The quest panel no longer goes blank after an objective finishes while scrolled down.
- "Full" in the mini window opens the full window in the mini window's place.
- Map pins no longer flicker every few seconds while you move with the map open.
- An old search no longer stays in the search box when the window opens again.
- Smaller fixes: no empty "Requirements" heading, lines without a place no longer look clickable, and the Browse button keeps its setting in step.

## 1.0.2.01 (2026-12-04)

**Fixes**
- Clicking the resize corner no longer makes the window bigger each time. The window can no longer grow past the screen, and a window that went off screen comes back after /reload. This also applies to the mini window.
- The window fits the screen again after a change of resolution or UI scale.
- The mini window keeps the height you gave it: widening it no longer makes it shorter for good.
- After you drag the bar, the next click on it works the first time.

**Polish**
- In Pick up nearby, each quest giver is now a heading with an icon (someone to talk to, something to find, something to loot), and its quests are indented under it.
- The mini window and the bar no longer update while you stand still.

## 1.0.2 (2026-12-04)

**New: a minimap button.** Click it to open or close Questwright, Shift-click it for the mini window, right-click it for settings, and drag it to move it. It works with button collectors such as Leatrix Plus, and you can hide it in Settings.

**New: a mini window.** It is a small companion to keep open while you play. It shows quests ready to turn in, your quests in progress with their next step, and quests to pick up nearby. Open it with `/qwr mini`, Shift-click on the minimap button, or a key binding (Key Bindings > AddOns).
- Click a section header to fold it away.
- The window shrinks to fit what it shows.
- Click a quest to open it in the full window. Right-click it to set a waypoint.

**New: minimize to a bar.** The _ button collapses either window into a slim bar. The bar shows your turn-in and in-progress counts and the next step. Click + to expand it again.

**Also new**
- Shift-click a quest to put it in chat. Quests in your log become a link, the same as in Blizzard's quest log.
- The mini window and the bar step aside in combat and come back afterwards. To turn this off, go to Settings > Window.

## 1.0.1 (2026-12-03)

**Fixes**
- Pick up nearby, the Next line and quest giver pins no longer suggest quests 5 or more levels above you (red), such as level-60 war effort turn-ins at low level.

## 1.0.0 (2026-12-03)

First release of Questwright for WoW: Forever (game version 1.60.1).
- A home view: quests ready to turn in, quests to pick up near you, questlines you have started, and quests in progress.
- Every zone, dungeon, raid and battleground, plus class, profession and seasonal event quests, with progress bars.
- Questline trees, drawn as a graph.
- Why a quest is locked: level, earlier quests, class or race, profession skill, reputation, or season.
- Quest details: objectives with live progress and where to find each target, quest giver and turn-in, and rewards.
- Search with `/qwr <text>`, NPC and item tooltips, optional map and minimap pins, and waypoints (TomTom or the game's map pin).
