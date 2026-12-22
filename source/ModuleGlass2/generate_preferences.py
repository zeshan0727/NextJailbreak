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
        group("GRID", "Adds a fifth column by narrowing the gaps between modules. Turn off column options in other Control Center tweaks first."),
        switch("5 Columns", "CCModuleFiveColumns", False),
        group("CONNECTIVITY", "When bigger than 2×2, all buttons (Airplane, Cellular, Wi-Fi, Bluetooth, AirDrop, Hotspot) are shown. Turn Off Completely powers Wi-Fi and Bluetooth off instead of only disconnecting until tomorrow."),
        {"cell": "PSLinkListCell", "label": "Size", "detail": "PSListItemsController", "defaults": DOMAIN, "key": "CCModuleConnectivitySize", "default": "2x2",
         "validValues": ['2x2', '3x2', '4x2', '5x2', '2x3', '3x3', '4x3', '5x3', '2x4', '3x4', '4x4', '5x4', '2x5', '3x5', '4x5', '5x5'], "validTitles": ['2×2 (Apple)', '3×2', '4×2', '5×2', '2×3', '3×3', '4×3', '5×3', '2×4', '3×4', '4×4', '5×4', '2×5', '3×5', '4×5', '5×5'], "PostNotification": NOTIFICATION},
        switch("Turn Off Completely", "CCModuleRealToggles", False),
        group("STYLE", "Round Modules turns small modules and sliders into circles and pills (Now Playing and Connectivity keep Apple's shape). Glass Buttons makes the round buttons glossy."),
        switch("Round Modules", "CCModuleRoundModules", False),
        switch("Glass Buttons", "CCModuleGlassButtons", True),
        switch("Slider Percentage", "CCModuleSliderPercent", False),
        switch("Raised Icons", "CCModuleGlassIcons", False),
        group("", "5 Columns, Connectivity size and Turn Off Completely apply after a respring."),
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


# Settings-style row icons (SF Symbol on a coloured square), matched by key, action, page or slot.
PURPLE, TEAL, CORAL, BLUE, AMBER, PINK, GREEN, GRAY = "#534AB7", "#0F6E56", "#D85A30", "#378ADD", "#BA7517", "#D4537E", "#1D9E75", "#878787"
ICONS = {
    "CCModuleFiveColumns": ("square.grid.3x3.fill", PURPLE), "CCModuleConnectivitySize": ("arrow.up.left.and.arrow.down.right", TEAL),
    "CCModuleRealToggles": ("wifi.slash", TEAL), "CCModuleRoundModules": ("circle.grid.2x2.fill", CORAL),
    "CCModuleGlassButtons": ("circle.circle.fill", CORAL), "CCModuleSliderPercent": ("percent", CORAL), "CCModuleGlassIcons": ("square.3.layers.3d", CORAL),
    "CCModuleBackgroundsEnabled": ("photo.fill", PURPLE), "CCModuleRemoveBlur": ("drop.fill", PURPLE), "CCModuleBackgroundOpacity": ("circle.lefthalf.filled", PURPLE),
    "CCModuleControlGlowEnabled": ("sparkles", AMBER), "CCModuleVolumeIconColorEnabled": ("paintpalette.fill", PINK), "CCModuleDebugLogging": ("ladybug.fill", GRAY),
    "respring:": ("arrow.clockwise", GREEN), "applyNow:": ("checkmark.circle.fill", GREEN), "showCompatibility:": ("checkmark.shield.fill", BLUE),
    "removeAllModuleImages:": ("trash.fill", "#E24B4A"), "chooseVolumeIconColor:": ("eyedropper", PINK),
    "buyLicense:": ("cart.fill", GREEN), "checkActivation:": ("checkmark.seal.fill", BLUE), "copyLicenseDeviceID:": ("doc.on.doc.fill", GRAY),
    "ModuleGlassLayout": ("rectangle.3.group.fill", PURPLE), "ModuleGlassCoreModules": ("square.grid.2x2.fill", BLUE),
    "ModuleGlassQuickControls": ("switch.2", GREEN), "ModuleGlassDisplaySystem": ("sun.max.fill", AMBER),
    "ModuleGlassAccessoriesApps": ("app.badge.fill", PINK), "ModuleGlassOtherReset": ("ellipsis.circle.fill", GRAY),
    "connectivity": ("antenna.radiowaves.left.and.right", BLUE), "media": ("music.note", PINK), "brightness": ("sun.max.fill", AMBER), "volume": ("speaker.wave.2.fill", BLUE),
}
PAGE_TINT = {"ModuleGlassCoreModules": BLUE, "ModuleGlassQuickControls": GREEN, "ModuleGlassDisplaySystem": AMBER, "ModuleGlassAccessoriesApps": PINK, "ModuleGlassOtherReset": GRAY}


def decorate(items, page=None):
    out = []
    for item in items:
        if item.get("cell") != "PSGroupCell":
            ref = item.get("key") or item.get("moduleSlot") or item.get("action") or item.get("mgPlist")
            if ref in ICONS:
                item = {**item, "mgSymbol": ICONS[ref][0], "mgTint": ICONS[ref][1]}
            elif "moduleSlot" in item:
                item = {**item, "mgSymbol": "photo.on.rectangle", "mgTint": PAGE_TINT.get(page, BLUE)}
        out.append(item)
    return out


def outputs():
    files = {RESOURCES / "Root.plist": {"title": ROOT[0], "items": decorate(ROOT[1])}, RESOURCES / "Info.plist": INFO, ENTRY: ENTRY_PLIST}
    for name, (title, items) in CATEGORIES.items():
        files[RESOURCES / f"{name}.plist"] = {"title": title, "items": decorate(items, name)}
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
