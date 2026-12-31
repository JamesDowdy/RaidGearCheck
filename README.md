# Raid Gear Check

![Raid Gear Check](Preview/Header.png)

A World of Warcraft addon for the WoW Forever client. It scans your party's or raid's gear, shows who needs upgrades most, helps decide who a drop is for, and keeps a year of raid loot and attendance.

## Install

1. Download `RaidGearCheck-x.y.z.zip` from the [latest release](../../releases/latest).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so that you have `AddOns\RaidGearCheck\RaidGearCheck.toc`.
3. Fully exit and restart the game, then type `/rgc`.

## What it does

- **Gear:** everyone's gear score, item level, missing enchants and how much they need upgrades. Click a player to see their gear.
- **Stats:** everyone's stamina, armor, power, hit, crit and resistances from gear. Set the resistance you want and see who is short.
- **Loot:** recent drops, who each one is the biggest upgrade for, and by how much. It goes by the stats each player's role needs. The same information shows on item tooltips.
- **History:** who won what in each raid, with a running total for the past year.
- **Attendance:** who came to each raid.

Scanning works in dungeons and raids. History and attendance record raids only. Players have to be close to you to be scanned.

Use the class icons and the Tank, Healer and Damage buttons above the group list to show only some players. Roles come from the group, or else from the gear they wear; if someone's is wrong, click the role at the top right of their gear to change it.

The cog at the top right opens the options. Drag the bottom right corner to resize the window. Its size, position, tab and sorting are remembered.

Click a column title to sort by it, again to reverse it, and a third time to go back to the normal order.

## How upgrades are judged

Every stat has a rough worth for each class and role. A gain of +2.3% means the item adds 2.3% to what that player's whole set is worth to them. Items made for casters are not offered to fighters, and the other way around. Enchants, set bonuses and special effects are not counted, and trinkets and relics are compared by gear score because most of what they do has no numbers. Treat it as advice, not a verdict.

## Commands

| Command | What it does |
| --- | --- |
| `/rgc` | Opens or closes the window |
| `/rgc scan` | Rescans everyone |
| `/rgc report` | Posts the results to group chat |
| `/rgc stats`, `/rgc loot`, `/rgc history`, `/rgc attendance` | Opens that tab |
| `/rgc options` | Opens the settings |
| `/rgc reset` | Puts the window back in the middle at normal size |
| `/rgc alerts` | Turns the chat line for dropped upgrades on or off (only you see it) |
| `/rgc minimap` | Shows or hides the minimap button |
| `/rgc min 55` | Marks items below item level 55 (0 turns it off) |

## Font

The titles use Metamorphous, included under the SIL Open Font License. The license text is in `RaidGearCheck/Media/Fonts`.
