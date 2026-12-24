# Encore Lite RootHide Fix

Unofficial companion for [Encore Lite](https://github.com/px86-dev/Encore-Lite) on RootHide.

1. `encore-rhfix` puts `_TrollStoreLite` next to apps Encore Lite converted, which RootHide needs before it trusts a re-signed app.
2. `EncoreRHFix.dylib` replaces `vm_remap` in Encore's library, inside converted apps only: from the A12 on, iOS keeps executable
   pages in place and only `vm_protect` with `VM_PROT_COPY` may replace one.

The DEB in `deb/` holds the arm64 build, which is what every converted app runs as.
3. On iOS 16.0 (20A362, iPhone 14 Pro Max) it also mends Regex: an empty quoted literal stops the app there
   (fixed by Apple in fc36828 of swift-experimental-string-processing).

`encore-rhfix report` prints what converted apps found missing at their last launch.
4. On iOS 16.0 it supplies what Encore expects of the system and only 16.1 or later has (`standins/`): ActivityKit, whose Live Activities
   stay off, `fontDesign`, and `_PlatformViewRepresentableLayoutOptions`. Built with Swift 5.8 and the iOS 16.5 SDK. Only imports
   that are NULL are filled.

`encore-rhfix report` now saves to `/var/mobile/Documents/encore-report.txt`, with Swift's own error messages.

5. On iOS 16.0 it names some generic classes itself (`ClassNames.c`): NSStringFromClass stops the app there if a type has an argument
   that this Swift cannot find out. Other classes keep iOS's names.
6. `LimitedAvailabilityWidget` (`standins/SwiftUI160.swift`), without which widget extensions with `if #available` in their bundle stop
   on 16.0. Widgets inside such a check are left out.
7. Giving attributes to an empty part of an AttributedString, or one beyond the text, does nothing (`standins/TextStyle160.swift`): 16.0 can
   stop the app in its search for the paragraph around it. The last 64 such changes are noted by kind of character, never the text
   (`standins/TextNotes.c`), so that `report` tells what a crash there was about.
8. 16.0's search for the paragraph around a text (`_getBlock`) is replaced (`standins/Paragraph.c`): it stops the app if the text begins with a
   line break, for one. Compared with 16.0's own code in an emulator: the same answers, except where 16.0 stops or is wrong, and there
   those of the version Apple published later.
9. A `some View` that this iOS does not have becomes SwiftUI's EmptyView, with its witness table (`Generics.c`). Encore answers it with the
   empty tuple and no table, and the runtime stops at address 0 when it compares two requests for a generic type of which one has no
   table. Tables that are missing in the app's own requests are looked up by type and protocol. The last 64 requests are noted by the
   names of their types, and `report` has the newest crash logs, with the code around the place and what it refers to (`helper/Look.c`).
10. In dark mode a large layer that stayed white gets the dark colour beside it, and a photo picker within an app's view moves below the
    app's own button on top of it (`Screens.m`). `report` has the views (class, place, colours; no text, no pictures) of the last three
    screenshots taken in the app and of the moment it was left.
