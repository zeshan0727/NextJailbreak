# Rotor
A home screen built around a thumb dial. It covers Apple's home screen inside SpringBoard; it never changes it.
`Tweak.m` hooks SpringBoard. `RTHome` is the screen, `RTDial` the three rings and the folders, `RTViews` the small parts, `RTTheme` the colors, `RTStock` hides Apple's items, `RTData` holds apps, notifications and reminders, `RTSystem` reads the sensors. `prefs/RTSettings` is the settings page.
Private API goes through `RTGet` and `RTYes`, so a missing method is a nil, not a crash. After two failed starts Rotor turns itself off.
`RTBoards.m` has four more home styles, track, lines, pads and flaps: `RTBoard` holds what they share (sections, folders, menus, dragging, touches), each style only its own shape and movement. `RTHeads.m` is their top. `RTHome` reaches them and the shelves through the protocols `RTStack` and `RTTop`. Colors for lines and grounds come from `RTTrail`.
`RTLicense.h` is the one-time license shared with the other Next Jailbreak tweaks; the home screen only starts on an activated iPhone, the Settings preview always works.
Apps are arranged and added in Settings (`RTAppsPage`, `RTAddPage`); on the dial they can only be removed. `RTData place:from:to:at:` changes the order.
`ci/spacing.py` proves that icons and names on the rings never touch; run it after changing `kShapes`. `ci/verify.py` checks both DEBs; `ci/simulate.sh` runs the screens in the iOS Simulator.

Frosted, Crystal, Stained and Glass shelf are made of `RTPane` (`RTGlass.m`): small blurred pictures of the wallpaper are made once, and each pane shows its own part, so nothing blurs live. Without a picture of the wallpaper the panes use the blur of iOS. The one Glass of 1.0 to 1.3 is Crystal now.

On the shelves one shelf fills itself: new apps until they are opened (a week at most), then the last apps opened (three, or 1 to 8 in Settings), also from a notification or the app switcher. It is `RTLiveShelf` in the saved order and can be moved or turned off, but nothing can be dropped on it. An open folder blurs everything around it, and a touch there closes it, on every home style.

The safe is what opens behind the clock (`RTHome showSafe`), after Face ID. `safeKeys` holds its shortcuts and apps in order. `RTData take:` leaves its apps out of `apps` and `byID`, so no list of Rotor can show them; `safeApp:` finds them for the safe itself.

The charger in Rotor's status bar: `RTStatus battery:plugged:charging:watts:` draws the cable, and `RTSystem lookAtPower` reads the battery at once when iOS says the charger came or went. Connected without charging (full, or paused by another tweak) keeps the cable still and shows a plug.
