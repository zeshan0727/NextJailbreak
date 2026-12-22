#!/usr/bin/env python3
"""Generate the Module Glass 1.2 Settings pages, bundle Info.plist and PreferenceLoader entry.

Run from anywhere: python3 generate_preferences.py [--check]
--check fails if the committed files differ from what this script generates.
"""

from pathlib import Path
import plistlib
import re
import sys

PROJECT = Path(__file__).resolve().parent
RESOURCES = PROJECT / "prefs/Resources"
ENTRY = PROJECT / "layout/Library/PreferenceLoader/Preferences/ModuleGlass.plist"

VERSION = re.search(r'#define MG_VERSION "([^"]+)"', (PROJECT / "MGShared.h").read_text()).group(1)
DOMAIN = "com.nextsolution.moduleglass.settings"
NOTIFICATION = "com.nextsolution.moduleglass/settings.changed"
LICENSE_DOMAIN = "com.nextsolution.moduleglass"
CONTROLLER = "MGRootListController"


def group(label, footer=None):
    item = {"cell": "PSGroupCell", "label": label}
    if footer:
        item["footerText"] = footer
    return item


def switch(label, key, default):
    return {"cell": "PSSwitchCell", "label": label, "defaults": DOMAIN, "key": key,
            "default": default, "PostNotification": NOTIFICATION}


def slider(label, key, default, minimum, maximum):
    return {"cell": "PSSliderCell", "label": label, "defaults": DOMAIN, "key": key, "default": default,
            "min": minimum, "max": maximum, "showValue": True, "PostNotification": NOTIFICATION}


def button(label, action, **extra):
    return {"cell": "PSButtonCell", "label": label, "action": action, **extra}


def module(title, slot):
    return button(title, "chooseModuleImage:", moduleSlot=slot, moduleTitle=title)


def link(label, plist):
    return {"cell": "PSLinkCell", "label": label, "detail": CONTROLLER, "isController": True, "mgPlist": plist}


def activation(*items):
    """Items that stay visible before the license is active (everything else is hidden)."""
    return [{**item, "mgSection": "activation"} for item in items]


def value(label, domain, key, default):
    return {"cell": "PSTitleValueCell", "label": label, "defaults": domain, "key": key, "default": default}


CATEGORIES = {
    "ModuleGlassLayout": ("Layout", [
        group("GRID", "Adds a fifth column by narrowing the gaps between modules. Respring after changing. Turn off column options in other Control Center tweaks first."),
        switch("5 Columns", "CCModuleFiveColumns", False),
        group("CONNECTIVITY MODULE", "Size in grid cells (Apple's is 2 wide, 2 tall; respring after changing). Turn Off Completely makes the Wi-Fi and Bluetooth buttons power the radio off instead of only disconnecting until tomorrow (respring after turning on)."),
        {"cell": "PSSegmentCell", "label": "Connectivity Width", "defaults": DOMAIN, "key": "CCModuleConnectivityWidth", "default": 2, "validValues": [2, 3, 4, 5], "validTitles": ["2 wide", "3 wide", "4 wide", "5 wide"], "PostNotification": NOTIFICATION},
        {"cell": "PSSegmentCell", "label": "Connectivity Height", "defaults": DOMAIN, "key": "CCModuleConnectivityHeight", "default": 2, "validValues": [2, 3, 4, 5], "validTitles": ["2 tall", "3 tall", "4 tall", "5 tall"], "PostNotification": NOTIFICATION},
        switch("Turn Off Wi-Fi & Bluetooth Completely", "CCModuleRealToggles", False),
        group("BUTTONS", "Glass Buttons turns Wi-Fi, Bluetooth and other round buttons into glossy bubbles. Hide Toggle Backgrounds removes the circles so only the icons sit on your photo."),
        switch("Glass Buttons", "CCModuleGlassButtons", True),
        switch("Hide Toggle Backgrounds", "CCModuleHideToggleBackgrounds", False),
        group("MODULE SHAPE", "Turns the small modules and sliders into circles and pills. Now Playing and Connectivity keep Apple's shape."),
        switch("Round Modules", "CCModuleRoundModules", False),
        group("ICONS & SLIDERS", "Raised Icons adds a soft shadow under icons. Slider Percentage shows the level on Brightness and Volume."),
        switch("Raised Icons", "CCModuleGlassIcons", False),
        switch("Slider Percentage", "CCModuleSliderPercent", False),
        group("", "Grid, Connectivity size and Turn Off Completely apply after a respring."),
        button("Respring to Apply", "respring:"),
    ]),
    "ModuleGlassCoreModules": ("Core Modules", [
        group("CORE MODULES", "Tap a module to choose or remove its photo. A ✓ means a photo is set."),
        module("Connectivity", "connectivity"),
        module("Now Playing", "media"),
        module("Brightness", "brightness"),
        module("Volume", "volume"),
        group("SLIDERS", "On Brightness and Volume the photo fills with the level, like Apple's white fill. The empty part is see-through."),
        group("VOLUME ICON", "Optionally recolor only the speaker icon on the Volume slider."),
        switch("Custom Volume Icon Color", "CCModuleVolumeIconColorEnabled", False),
        button("Choose Volume Icon Color", "chooseVolumeIconColor:"),
    ]),
    "ModuleGlassQuickControls": ("Quick Controls", [
        group("QUICK CONTROLS", "Tap a module to choose or remove its photo. A ✓ means a photo is set."),
        module("Flashlight", "flashlight"),
        module("Timer", "timer"),
        module("Calculator", "calculator"),
        module("Camera", "camera"),
    ]),
    "ModuleGlassDisplaySystem": ("Display & System", [
        group("DISPLAY & SYSTEM", "Tap a module to choose or remove its photo. A ✓ means a photo is set."),
        module("Screen Mirroring", "screenmirroring"),
        module("Focus", "focus"),
        module("Orientation Lock", "orientation"),
        module("Screen Recording", "screenrecording"),
        module("Low Power Mode", "lowpower"),
        module("Dark Mode", "darkmode"),
    ]),
    "ModuleGlassAccessoriesApps": ("Accessories & Apps", [
        group("ACCESSORIES & APPS", "Tap a module to choose or remove its photo. A ✓ means a photo is set."),
        module("Hearing", "hearing"),
        module("Notes", "notes"),
        module("Home", "home"),
    ]),
    "ModuleGlassOtherReset": ("Other & Reset", [
        group("OTHER MODULES", "One photo used for every module that has no category of its own."),
        module("Other Modules", "other"),
        group("RESET", "Remove every module photo. Your other settings are kept."),
        button("Remove All Module Photos", "removeAllModuleImages:"),
    ]),
}

ROOT = ("Module Glass", [
    *activation(
        group("ACTIVATION", "Module Glass is a $1.99 USD lifetime license for this iPhone. Buy pays with PayPal; this Device ID is attached to the order and the license activates automatically. The other settings appear once it's active."),
        value("Status", LICENSE_DOMAIN, "licenseStatusDisplay", "Unactivated"),
        value("Device ID", LICENSE_DOMAIN, "licenseDeviceID", "Respring to create"),
        button("Buy with PayPal — $1.99", "buyLicense:"),
        button("Check Activation", "checkActivation:"),
        button("Copy Device ID", "copyLicenseDeviceID:"),
    ),
    group("APPEARANCE", "Turning Module Glass off returns Control Center to Apple's exact look."),
    switch("Enable Module Glass", "CCModuleBackgroundsEnabled", False),
    switch("Remove Stock Module Blur", "CCModuleRemoveBlur", True),
    slider("Photo Opacity", "CCModuleBackgroundOpacity", 1.0, 0.25, 1.0),
    group("CONTROL CENTER LAYOUT", "Shape and slider options for Control Center."),
    link("Layout", "ModuleGlassLayout"),
    group("GLOW", "A soft white glow around module icons and text, used when Raised Icons (Layout page) is off."),
    switch("Glow Icons & Labels", "CCModuleControlGlowEnabled", True),
    slider("Glow Brightness", "CCModuleControlGlowIntensity", 0.8, 0.1, 1.0),
    slider("Glow Spread", "CCModuleControlGlowWidth", 1.5, 0.5, 4.0),
    group("MODULE PHOTOS", "Open a category, then tap a module to choose or remove its photo."),
    link("Core Modules", "ModuleGlassCoreModules"),
    link("Quick Controls", "ModuleGlassQuickControls"),
    link("Display & System", "ModuleGlassDisplaySystem"),
    link("Accessories & Apps", "ModuleGlassAccessoriesApps"),
    link("Other & Reset", "ModuleGlassOtherReset"),
    group("COMPATIBILITY", "Module Glass 1.2 is one package. It replaces Module Glass Runtime and Module Glass Preferences Extension."),
    value("Status", DOMAIN, "MGCompatibilityStatus", "Respring to check"),
    button("Compatibility Details", "showCompatibility:"),
    group("DIAGNOSTICS", "Startup, license and error lines always go to /var/mobile/Library/Logs/NextSolution/module-glass.log. Turn on Debug Logging for per-module detail when reporting a problem. No personal data."),
    switch("Debug Logging", "CCModuleDebugLogging", False),
    group("APPLY"),
    button("Apply Now", "applyNow:"),
    button("Respring", "respring:"),
])

INFO = {
    "CFBundleDevelopmentRegion": "English",
    "CFBundleExecutable": "ModuleGlassPrefs",
    "CFBundleIdentifier": "com.nextsolution.moduleglass.preferences",
    "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "Module Glass",
    "CFBundlePackageType": "BNDL",
    "CFBundleShortVersionString": VERSION,
    "CFBundleVersion": VERSION,
    "NSPrincipalClass": CONTROLLER,
}

ENTRY_PLIST = {"entry": {"bundle": "ModuleGlassPrefs", "cell": "PSLinkCell", "detail": CONTROLLER,
                         "isController": True, "icon": "ModuleGlass.png", "label": "Module Glass"}}


def outputs():
    files = {RESOURCES / "Root.plist": {"title": ROOT[0], "items": ROOT[1]}, RESOURCES / "Info.plist": INFO, ENTRY: ENTRY_PLIST}
    for name, (title, items) in CATEGORIES.items():
        files[RESOURCES / f"{name}.plist"] = {"title": title, "items": items}
    return files


def validate():
    slots = [i["moduleSlot"] for _, items in CATEGORIES.values() for i in items if "moduleSlot" in i]
    assert len(slots) == len(set(slots)) == 18, slots
    shared = (PROJECT / "MGShared.h").read_text()
    declared = re.search(r"MGModuleSlots\(void\) \{\s*return @\[(.*?)\];", shared, re.S).group(1)
    assert set(re.findall(r'@"(\w+)"', declared)) == set(slots), "slot list differs from MGShared.h"
    links = [i["mgPlist"] for i in ROOT[1] if i.get("cell") == "PSLinkCell"]
    assert links == list(CATEGORIES), links
    source = (PROJECT / "prefs/MGRootListController.m").read_text()
    pages = [items for _, items in CATEGORIES.values()] + [ROOT[1]]
    for item in (i for items in pages for i in items):
        if "action" in item:
            assert f"- (void){item['action']}" in source, f"missing action {item['action']}"


def main():
    validate()
    check = "--check" in sys.argv
    stale = []
    for path, data in outputs().items():
        payload = plistlib.dumps(data, fmt=plistlib.FMT_XML, sort_keys=False)
        if check:
            if not path.exists() or path.read_bytes() != payload:
                stale.append(str(path.relative_to(PROJECT)))
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(payload)
    if stale:
        raise SystemExit(f"generated files are out of date: {stale}")
    print(f"Module Glass {VERSION} preferences {'verified' if check else 'generated'}")


if __name__ == "__main__":
    main()
