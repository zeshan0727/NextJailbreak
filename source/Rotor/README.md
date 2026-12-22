# Rotor
A home screen built around a thumb dial. It covers Apple's home screen inside SpringBoard; it never changes it.
`Tweak.m` hooks SpringBoard. `RTHome` is the screen, `RTDial` the wheel, `RTViews` the small parts, `RTTheme` the colors, `RTStock` hides Apple's items, `RTData` holds apps, notifications and reminders, `RTSystem` reads the sensors. `prefs/RTSettings` is the settings page.
Private API goes through `RTGet` and `RTYes`, so a missing method is a nil, not a crash. After two failed starts Rotor turns itself off.
`RTLicense.h` is the one-time license shared with the other Next Jailbreak tweaks; the home screen only starts on an activated iPhone, the Settings preview always works.
Hold an app on the dial to pick it up (`RTDial`, "Moving an app"); `RTData place:from:to:at:` is the one place that changes the order.
`ci/verify.py` checks both DEBs; `ci/simulate.sh` runs the screens in the iOS Simulator.
