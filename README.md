# Tooltip

Tooltip makes World of Warcraft's tooltips cleaner and more useful. It adds information such as a player's item level and spec, compares gear with what you're wearing, and lets you decide where tooltips appear and how they look. Type `/tooltip` to open the settings. The first page is an overview of every feature, showing whether each one is on or off. Click a line to jump straight to its settings. While the settings are open, a live preview next to the window shows your changes as you make them.

It runs on Retail, WoW Forever and the Classic versions (Classic Era, TBC, Wrath and Mists). Options that a version of the game can't support are greyed out with a short note, rather than silently doing nothing.

## Players and NPCs

- Item level, spec and role for other players, read by inspecting them. You can turn inspecting off if you'd rather not send any inspect requests.
- Their secondary stats. For yourself it shows your real percentages, buffs included. For other players it shows the total crit, haste, mastery and versatility on their gear, highest first, so you can see what they stack.
- Resistances, on Classic and Forever.
- Class icon, title, realm, guild and guild rank, what they're targeting, and their power or mana.
- Each of Blizzard's usual lines can be shown or hidden: level and race, spec and class, faction, PvP, and the right-click hint.
- For NPCs, the subtitle (such as Innkeeper), the level and type line, and their reputation faction.
- Health bars on player and NPC tooltips can be shown or hidden, the tooltip background can be extended to wrap around the bar, and you can pick the bar texture, including any SharedMedia textures your other addons provide.

## Items

- On gear you could wear, how many item levels it is above or below what you have in that slot. Rings, trinkets and one-handed weapons are compared with the lower of your two.
- A list of every stat the item would gain or lose compared with what you're wearing. You can set it to appear only while you hold Shift.
- On Forever, a summary of what swapping the item in would actually do for your character: mana regeneration, mana, attack power, spell damage, healing, hit against the raid cap, health and armour. It takes your talents and racial bonuses into account.
- On Retail, an upgrade or downgrade percentage based on your spec's stat weights.
- On Retail and Forever, extra lines in your character sheet's stat tooltips showing how much each rating is really worth after diminishing returns.

## Position

- Where tooltips appear: the game's default spot, following your mouse, a smart position that avoids the screen edges, or a fixed spot you choose.
- World tooltips (NPCs, players and objects in the game world) can use a different setting from everything else.
- When following the mouse, pick which side of the cursor the tooltip sits on and how far away.
- For the fixed spot, drag a box to wherever you want it, or set the anchor and offsets by hand.
- Some addons place their own tooltips, and you can tell Tooltip to leave those alone.

## Appearance

- Background colour and opacity, with an optional soft fade at the edges.
- Background tinted by your reaction to the unit, or by a player's class.
- A flat border of any width, or Blizzard's rounded one, in any colour.
- Borders coloured by class on players, or by quality on items.
- Text coloured by reaction, and your own class colours if you prefer them to Blizzard's.
- Choice of font, including any SharedMedia fonts your other addons provide, with separate sizes for the name, headings, info lines and descriptions.
- Overall scale and maximum width.
- Tooltips can be hidden in combat, and you can choose whether they vanish the moment your mouse leaves or linger for a short delay.

## Slash commands

| Command | What it does |
|---|---|
| `/tooltip` | Open the settings |
| `/tooltip move` | Drag the tooltip to a fixed spot on screen |
| `/tooltip anchor` | Cycle through the position modes |
| `/tooltip enable`, `/tooltip disable` | Turn the addon on or off |
| `/tooltip status` | Show whether it's on, and which version you have |

## Languages

English, German, Spanish, French, Korean, Russian, and Simplified and Traditional Chinese.

## Installing

Download the latest release and unzip it into your `Interface\AddOns` folder, so that you end up with `Interface\AddOns\Tooltip`. Then restart the game or type `/reload`.

## Licence

All rights reserved. You are welcome to download and use the addon, but please do not copy, change or re-upload it without permission. See the LICENSE file for the details.
