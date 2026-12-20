# Module Glass 1.2

One self-contained package. It replaces Module Glass 1.1.x, **Module Glass Runtime**
(`com.nextsolution.nextaura.runtime.ccbackgrounds`) and **Module Glass Preferences
Extension** (`com.nextsolution.nextaura.prefsext.moduleglass`).

## What changed from 1.1.29

| 1.1.x problem | 1.2 |
|---|---|
| Runtime package and Module Glass both installed `CCModuleBackgrounds.dylib`; the repo's 1.0.19 still depended on Runtime 1.0.15 | One `ModuleGlass.dylib`; the package `Conflicts`/`Replaces`/`Provides` both old packages, so installing it removes them |
| Settings lived in NextAura's domain (`com.nextsolution.unlockvibrate`), which NextAura's ExtendedSuite also reads | Own domain `com.nextsolution.moduleglass.settings`; existing values are copied once, NextAura's copy is left untouched |
| Shipped a second copy of NextAura's `AuraPrefs` settings binary plus two Preferences-wide injection dylibs | Own `MGRootListController` settings bundle; nothing is injected into Settings |
| Hooked `setText:`/`setAttributedText:`/`setTextColor:` on every `UILabel` in SpringBoard | Only `CCUIContentModuleContainerViewController` is hooked |
| About 30 stacked "recovery"/"quarantine" layers that hid glyph containers (missing Wi‑Fi/Bluetooth icons) | Photo goes directly above Apple's platter; no glyph, label or control is hidden or moved |
| Volume photo sized with its own mask (collapsed to a circle) | Photo sits inside Apple's native slider fill, so it fills with the level in Apple's exact shape |

Photos (`/var/mobile/Library/Preferences/NextSolutionTweaks/CCBackgrounds/<slot>.jpg`),
the license (domain, Device ID formula, registry; now $1.99 with automatic PayPal activation) and the log path are unchanged.

If a leftover `CCModuleBackgrounds.dylib` is still on disk, Module Glass pauses itself
instead of drawing twice, and Settings → Module Glass → Compatibility explains what to remove.

## Build

`TARGET = iphone:clang:16.5:16.0` needs Theos's `iPhoneOS16.5.sdk` (from `theos/sdks`) in `$THEOS/sdks`.
Run `python3 generate_preferences.py` after changing any Settings page; CI runs it with `--check`.

## Safety

* The constructor uses Foundation only; UIKit is touched only after SpringBoard is running.
* Milestones are written to `module-glass.log` synchronously, so a crash report always shows how far it got.
* Launch guard: if SpringBoard didn't survive 12 s after loading Module Glass, or died while Control Center
  was being drawn, the next launch installs **no hooks** and Settings → Compatibility offers **Resume & Respring**.
* Every render is re-entrancy guarded and wrapped in `@try`; an exception leaves only that module native.
