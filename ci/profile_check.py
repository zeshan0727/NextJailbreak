#!/usr/bin/env python3
"""Checks an ad hoc profile for NextWatch Link. Prints counts only, never device IDs."""
import collections, plistlib, re, subprocess, sys

WATCH = {"00008003", "00008004", "00008006", "00008301", "00008302", "00008310", "00008320"}
IPHONE_IPAD = "iPhone or iPad"


def load(path):
    return plistlib.loads(subprocess.check_output(["security", "cms", "-D", "-i", path], stderr=subprocess.DEVNULL))


def kind(udid):
    head = udid.split("-")[0]
    if "-" not in udid:
        return "older device (40-character ID)"
    if head in WATCH or head.startswith("000083"):
        return "Apple Watch"
    return IPHONE_IPAD


def main():
    p = load(sys.argv[1])
    ents = p.get("Entitlements", {})
    app_id = ents.get("application-identifier", "")
    team = (p.get("TeamIdentifier") or ["?"])[0]
    print("Profile:", p.get("Name"), "| platform:", p.get("Platform"), "| expires:", p.get("ExpirationDate"))
    print("App ID wildcard:", app_id == f"{team}.*", "| covers com.nextsolution.*:",
          bool(re.fullmatch(re.escape(app_id).replace(r"\*", ".*"), f"{team}.com.nextsolution.nextwatchlink.watchkitapp")))
    print("Entitlement keys:", ", ".join(sorted(ents)))
    counts = collections.Counter(kind(d) for d in p.get("ProvisionedDevices", []))
    print("Devices by type:", dict(counts))
    print("Chip families:", dict(collections.Counter(d.split("-")[0] if "-" in d else "40-char" for d in p.get("ProvisionedDevices", []))))
    print("WATCH_IN_PROFILE=" + ("yes" if counts.get("Apple Watch") else "no"))


main()
