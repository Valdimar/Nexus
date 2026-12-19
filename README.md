# Nexus

Nexus is the manager for Valdimar's nui addons for Windower 4 (FFXI): it keeps overlapping addon windows
readable (the lower window is drawn on top, so its title shows), and shows, hides, locks, loads and reloads
the other addons from one panel.

The addon is in [`Nexus/`](Nexus): copy it into `Windower4/addons/`, build its DLL once, `//lua load nexus`.
See [`Nexus/README.md`](Nexus/README.md).

The installer/updater for the whole suite (Nexus-Updater) lives in its own repo now.

Settings (`data/`) and built DLLs are never in the repo.
