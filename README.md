# Nexus

Nexus is the manager for Valdimar's nui addons for Windower 4 (FFXI): it keeps overlapping addon windows
readable (the lower window is drawn on top, so its title shows), and shows, hides, locks, loads and reloads
the other addons from one panel.

This repo holds two things:

| Folder | What |
| --- | --- |
| [`Nexus/`](Nexus) | The addon. Copy it into `Windower4/addons/`, build its DLL once, `//lua load nexus`. See [`Nexus/README.md`](Nexus/README.md). |
| [`Nexus-Updater/`](Nexus-Updater) | A PowerShell tool that runs outside the game: pick which of the addons you want, install them into your Windower folder, and update them later. See [`Nexus-Updater/README.md`](Nexus-Updater/README.md). |

Settings (`data/`), built DLLs and the updater's list (`my-addons.json`) are never in the repo, and the updater
never touches them.
