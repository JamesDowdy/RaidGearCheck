# Raid Gear Check

![Raid Gear Check](Preview/Header.png)

A World of Warcraft addon for the WoW Forever client. It scans your party's or raid's gear, shows who needs upgrades most, helps decide who a drop is for, and keeps a year of raid loot and attendance.

## Install

1. Download `RaidGearCheck-x.y.z.zip` from the [latest release](../../releases/latest).
2. Unzip it into `World of Warcraft\_forever_\Interface\AddOns`, so that you have `AddOns\RaidGearCheck\RaidGearCheck.toc`.
3. Fully exit and restart the game, then type `/rgc`.

## What it does

- **Gear:** everyone's gear score, item level, missing enchants and how much they need upgrades. Click a player to see their gear.
- **Loot:** recent drops, who each one is the biggest upgrade for, and by how much. The same information shows on item tooltips.
- **History:** who won what in each raid, with a running total for the past year.
- **Attendance:** who came to each raid.

Scanning works in dungeons and raids. History and attendance record raids only. Players have to be close to you to be scanned.

Click a column title to sort by it, again to reverse it, and a third time to go back to the normal order.

## Commands

| Command | What it does |
| --- | --- |
| `/rgc` | Opens or closes the window |
| `/rgc scan` | Rescans everyone |
| `/rgc report` | Posts the results to group chat |
| `/rgc loot`, `/rgc history`, `/rgc attendance` | Opens that tab |
| `/rgc alerts` | Turns the chat line for dropped upgrades on or off (only you see it) |
| `/rgc minimap` | Shows or hides the minimap button |
| `/rgc min 55` | Marks items below item level 55 (0 turns it off) |

## Fonts

Macondo Swash Caps and Marcellus are included under the SIL Open Font License. The license texts are in `RaidGearCheck/Media/Fonts`.
