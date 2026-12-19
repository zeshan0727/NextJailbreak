#!/usr/bin/env python3
"""Signing helper for the Turkey VPN GitHub Actions build.

Subcommands
  create-profile  Uses the App Store Connect API to make sure the bundle ID
                  exists with the Personal VPN capability, then creates (or
                  reuses) an Ad Hoc / Development profile for the signing
                  certificate and all enabled iPhone/iPad devices.
                  Needs: pip install "pyjwt[crypto]"  and env ASC_KEY_ID,
                  ASC_ISSUER_ID, ASC_KEY_P8_BASE64.
  inspect         Checks a provisioning profile against the bundle ID and the
                  imported signing identity, writes the entitlements to sign
                  with, and exports TEAM_ID / SIGN_SHA1 / PROFILE_* values.

Never prints private keys, passwords or certificate contents.
"""
import argparse
import base64
import hashlib
import json
import os
import plistlib
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone

API = "https://api.appstoreconnect.apple.com"
VPN_KEY = "com.apple.developer.networking.vpn.api"


def fail(message):
    print(f"::error::{message}")
    sys.exit(1)


def read_identities(path):
    """Parse `security find-identity -v -p codesigning` output."""
    identities = []
    with open(path, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            match = re.search(r"\)\s+([0-9A-F]{40})\s+\"(.+)\"", line)
            if match:
                identities.append((match.group(1), match.group(2)))
    if not identities:
        fail("No valid code-signing identity was imported. Check the P12 secret and its password.")
    return identities


# --------------------------------------------------------------------------
# App Store Connect API
# --------------------------------------------------------------------------

class ASC:
    def __init__(self, key_id, issuer_id, p8_pem):
        import jwt  # pyjwt[crypto]

        now = int(time.time())
        self.token = jwt.encode(
            {"iss": issuer_id, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
            p8_pem,
            algorithm="ES256",
            headers={"kid": key_id, "typ": "JWT"},
        )

    def call(self, method, path, body=None, params=None):
        url = API + path
        if params:
            url += "?" + urllib.parse.urlencode(params)
        data = json.dumps(body).encode() if body is not None else None
        request = urllib.request.Request(url, data=data, method=method, headers={
            "Authorization": f"Bearer {self.token}",
            "Content-Type": "application/json",
        })
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                raw = response.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as error:
            detail = error.read().decode("utf-8", "replace")
            try:
                errors = json.loads(detail).get("errors", [])
                detail = "; ".join(f"{e.get('title', '')}: {e.get('detail', '')}" for e in errors) or detail
            except ValueError:
                pass
            hint = ""
            if error.code in (401, 403):
                hint = (" The App Store Connect key needs the Admin role (or App Manager with access to"
                        " Certificates, Identifiers & Profiles). Otherwise add a TURKEYVPN_PROFILE_BASE64 secret.")
            fail(f"App Store Connect {method} {path} failed with HTTP {error.code}: {detail[:400]}{hint}")


def certificate_serials(pem_path):
    """Return {SHA1: (serial_int, common_name)} for certificates in a PEM bundle."""
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes
    from cryptography.x509.oid import NameOID

    text = open(pem_path, encoding="utf-8", errors="replace").read()
    blocks = re.findall(r"-----BEGIN CERTIFICATE-----.+?-----END CERTIFICATE-----", text, re.S)
    result = {}
    for block in blocks:
        cert = x509.load_pem_x509_certificate(block.encode())
        sha1 = cert.fingerprint(hashes.SHA1()).hex().upper()
        names = cert.subject.get_attributes_for_oid(NameOID.COMMON_NAME)
        result[sha1] = (cert.serial_number, names[0].value if names else "")
    return result


def create_profile(args):
    key_id = os.environ.get("ASC_KEY_ID", "").strip()
    issuer = os.environ.get("ASC_ISSUER_ID", "").strip()
    p8_b64 = os.environ.get("ASC_KEY_P8_BASE64", "").strip()
    if not (key_id and issuer and p8_b64):
        fail("App Store Connect key secrets are missing.")
    p8 = base64.b64decode(p8_b64).decode("utf-8")
    asc = ASC(key_id, issuer, p8)

    identities = read_identities(args.identities)
    serials = certificate_serials(args.certs_pem)

    # 1. Find the signing certificate in the developer account.
    certs = asc.call("GET", "/v1/certificates", params={"limit": 200}).get("data", [])
    chosen = None
    for sha1, name in identities:
        if sha1 not in serials:
            continue
        serial = serials[sha1][0]
        for cert in certs:
            attrs = cert.get("attributes", {})
            try:
                if int(attrs.get("serialNumber", "0"), 16) == serial:
                    chosen = (cert, sha1, name)
                    break
            except ValueError:
                continue
        if chosen:
            break
    if not chosen:
        fail("The imported signing certificate wasn't found in this App Store Connect team "
             "(revoked, or the key belongs to another team).")
    cert, sign_sha1, cert_name = chosen
    cert_type = cert["attributes"].get("certificateType", "")
    if cert_type in ("DEVELOPMENT", "IOS_DEVELOPMENT"):
        profile_type, short = "IOS_APP_DEVELOPMENT", "Dev"
    elif cert_type in ("DISTRIBUTION", "IOS_DISTRIBUTION"):
        profile_type, short = "IOS_APP_ADHOC", "AdHoc"
    else:
        fail(f"Certificate type {cert_type} can't make an installable iPhone profile.")
    print(f"Signing certificate: {cert_name} ({cert_type})")

    # 2. Bundle ID with the Personal VPN capability.
    found = asc.call("GET", "/v1/bundleIds", params={
        "filter[identifier]": args.bundle_id, "limit": 200,
    }).get("data", [])
    bundle = next((b for b in found if b["attributes"].get("identifier") == args.bundle_id), None)
    if bundle is None:
        bundle = asc.call("POST", "/v1/bundleIds", body={"data": {
            "type": "bundleIds",
            "attributes": {"identifier": args.bundle_id, "name": args.app_name, "platform": "IOS"},
        }})["data"]
        print(f"Registered bundle ID {args.bundle_id}")
    bundle_id = bundle["id"]

    caps = asc.call("GET", f"/v1/bundleIds/{bundle_id}/bundleIdCapabilities", params={"limit": 200}).get("data", [])
    if not any(c.get("attributes", {}).get("capabilityType") == "PERSONAL_VPN" for c in caps):
        asc.call("POST", "/v1/bundleIdCapabilities", body={"data": {
            "type": "bundleIdCapabilities",
            "attributes": {"capabilityType": "PERSONAL_VPN"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle_id}}},
        }})
        print("Enabled the Personal VPN capability")

    # 3. Devices (iPhone / iPad / iPod) that are enabled in the account.
    devices = asc.call("GET", "/v1/devices", params={
        "filter[status]": "ENABLED", "limit": 200,
    }).get("data", [])
    devices = [d for d in devices
               if d.get("attributes", {}).get("platform") in ("IOS", "UNIVERSAL")
               and d.get("attributes", {}).get("deviceClass") in ("IPHONE", "IPAD", "IPOD")]
    if not devices:
        fail("No enabled iPhone or iPad devices are registered in the developer account.")
    device_ids = sorted(d["id"] for d in devices)

    # 4. Reuse a matching active profile, or create a new one.
    fingerprint = hashlib.sha1((cert["id"] + "|" + ",".join(device_ids)).encode()).hexdigest()[:8]
    profile_name = f"TurkeyVPN CI {short} {fingerprint}"
    existing = asc.call("GET", f"/v1/bundleIds/{bundle_id}/profiles", params={"limit": 200}).get("data", [])
    profile = None
    for item in existing:
        attrs = item.get("attributes", {})
        if attrs.get("name") != profile_name:
            continue
        if attrs.get("profileState") == "ACTIVE":
            if not attrs.get("profileContent"):
                item = asc.call("GET", f"/v1/profiles/{item['id']}")["data"]
            profile = item
            print(f"Reusing profile '{profile_name}'")
        else:
            asc.call("DELETE", f"/v1/profiles/{item['id']}")
            print(f"Replaced inactive profile '{profile_name}'")
        break
    if profile is None:
        profile = asc.call("POST", "/v1/profiles", body={"data": {
            "type": "profiles",
            "attributes": {"name": profile_name, "profileType": profile_type},
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
                "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]},
                "devices": {"data": [{"type": "devices", "id": d} for d in device_ids]},
            },
        }})["data"]
        print(f"Created profile '{profile_name}' with {len(device_ids)} device(s)")

    content = profile["attributes"].get("profileContent")
    if not content:
        fail("App Store Connect returned a profile without content.")
    with open(args.out, "wb") as handle:
        handle.write(base64.b64decode(content))


# --------------------------------------------------------------------------
# Profile inspection
# --------------------------------------------------------------------------

def decode_profile(path):
    payload = subprocess.check_output(["security", "cms", "-D", "-i", path], stderr=subprocess.DEVNULL)
    return plistlib.loads(payload)


def inspect(args):
    profile = decode_profile(args.profile)
    ents = profile.get("Entitlements", {})
    team = (profile.get("TeamIdentifier") or [""])[0]
    app_id = ents.get("application-identifier", "")
    wanted = f"{team}.{args.bundle_id}"

    if not (app_id == wanted or (app_id.endswith("*") and wanted.startswith(app_id[:-1]))):
        fail(f"Profile is for {app_id}, not {wanted}.")
    has_vpn = VPN_KEY in ents
    if not has_vpn:
        message = ("The provisioning profile doesn't include the Personal VPN capability. Enable Personal VPN "
                   f"on the App ID {args.bundle_id}, regenerate the profile and update the secret.")
        if not args.allow_missing_vpn:
            fail(message)
        print(f"::warning::Test build without Personal VPN: one-tap connect to your own server won't work. {message}")

    expires = profile.get("ExpirationDate")
    if isinstance(expires, datetime):
        if expires.tzinfo is None:
            expires = expires.replace(tzinfo=timezone.utc)
        if expires <= datetime.now(timezone.utc):
            fail(f"The provisioning profile expired on {expires:%Y-%m-%d}.")

    profile_certs = {hashlib.sha1(der).hexdigest().upper() for der in profile.get("DeveloperCertificates", [])}
    identities = read_identities(args.identities)
    match = next(((sha1, name) for sha1, name in identities if sha1 in profile_certs), None)
    if not match:
        fail("The imported certificate isn't one of the certificates in the provisioning profile.")

    if profile.get("ProvisionsAllDevices"):
        kind = "enterprise"
    elif profile.get("ProvisionedDevices"):
        kind = "development" if ents.get("get-task-allow") else "ad-hoc"
    else:
        kind = "app-store"
        print("::warning::This is an App Store profile; the IPA can't be installed directly on a device.")

    signing = {
        "application-identifier": wanted,
        "com.apple.developer.team-identifier": team,
        "keychain-access-groups": [wanted],
    }
    if has_vpn:
        signing[VPN_KEY] = ents[VPN_KEY]
    if "get-task-allow" in ents:
        signing["get-task-allow"] = bool(ents["get-task-allow"])
    with open(args.entitlements_out, "wb") as handle:
        plistlib.dump(signing, handle)

    values = {
        "TEAM_ID": team,
        "SIGN_SHA1": match[0],
        "PROFILE_NAME": profile.get("Name", ""),
        "PROFILE_KIND": kind,
        "PROFILE_DEVICES": str(len(profile.get("ProvisionedDevices", []))),
        "PROFILE_EXPIRES": expires.strftime("%Y-%m-%d") if isinstance(expires, datetime) else "unknown",
        "PROFILE_HAS_VPN": "yes" if has_vpn else "no",
    }
    with open(args.github_env, "a", encoding="utf-8") as handle:
        for key, value in values.items():
            handle.write(f"{key}={value}\n")
    print(f"Profile '{values['PROFILE_NAME']}' ({kind}, {values['PROFILE_DEVICES']} devices, "
          f"expires {values['PROFILE_EXPIRES']}) signed by {match[1]}")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)

    create = sub.add_parser("create-profile")
    create.add_argument("--bundle-id", required=True)
    create.add_argument("--app-name", default="Turkey VPN")
    create.add_argument("--identities", required=True)
    create.add_argument("--certs-pem", required=True)
    create.add_argument("--out", required=True)

    check = sub.add_parser("inspect")
    check.add_argument("--profile", required=True)
    check.add_argument("--bundle-id", required=True)
    check.add_argument("--identities", required=True)
    check.add_argument("--entitlements-out", required=True)
    check.add_argument("--github-env", required=True)
    check.add_argument("--allow-missing-vpn", action="store_true",
                       help="Sign a test build even if the profile lacks Personal VPN")

    args = parser.parse_args()
    if args.command == "create-profile":
        create_profile(args)
    else:
        inspect(args)


if __name__ == "__main__":
    main()
