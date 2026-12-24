"""Read-only: says whether a saved App Store Connect key works. Prints no key material or device IDs."""
import base64, json, os, time, urllib.error, urllib.request
import jwt


def get(token, path):
    r = urllib.request.Request("https://api.appstoreconnect.apple.com/v1/" + path, headers={"Authorization": "Bearer " + token})
    try:
        return 200, json.load(urllib.request.urlopen(r, timeout=30))
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


print("store certificate saved:", os.environ["STORE_P12"])
for name, s in (("NEXTLEDGER", ""), ("TURKEYVPN", "2")):
    kid, iss, p8 = (os.environ.get(k + s, "") for k in ("KID", "ISS", "P8"))
    print(f"{name}: key id {bool(kid)}, issuer {bool(iss)}, key file {bool(p8)}")
    if not (kid and iss and p8):
        continue
    now = int(time.time())
    token = jwt.encode({"iss": iss, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}, base64.b64decode(p8), algorithm="ES256", headers={"kid": kid})
    for path in ("apps?limit=50&fields[apps]=bundleId", "bundleIds?limit=200&fields[bundleIds]=identifier", "certificates?limit=50&fields[certificates]=certificateType"):
        code, body = get(token, path)
        rows = body.get("data", [])
        print(" ", path.split("?")[0], code, len(rows), [e.get("code") for e in body.get("errors", [])],
              [r["attributes"].get("bundleId") or r["attributes"].get("identifier") or r["attributes"].get("certificateType") for r in rows
               if "nextsolution" in json.dumps(r) or "certificateType" in json.dumps(r)][:30])
