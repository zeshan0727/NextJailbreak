#!/usr/bin/env python3
"""Next Jailbreak license automation (runs in GitHub Actions).

live          Reads completed PayPal payments (Transaction Search API), activates
              every verified purchase of a paid tweak (PRODUCTS below) in its
              licenses/<product>.json registry,
              revokes refunded/reversed ones, and writes one event per change to
              licenses/feed.json. NS Admin Helper turns feed events into NS Admin
              notifications on the admin iPhone.
ipn           One payment or refund that PayPal announced instantly. cloudflare/license-ipn
              has already verified it with PayPal; the rules below are the same as live.
test          Runs the exact same path with a simulated payment at the product's
              price (TEST_PRODUCT, default moduleglass) for a throw-away test
              Device ID (NJ-7E57-…). No PayPal call, no money.
cleanup-tests Revokes every made-up NJ-7E57 test Device ID. A real iPhone is never touched.

Nothing personal is published: no payer names or e-mails, PayPal transaction IDs
are stored only as SHA-256 hashes, and the feed shows the last 4 characters.
"""
from __future__ import annotations

import base64
import datetime as dt
import hashlib
import json
import os
import pathlib
import re
import secrets
import sys
import urllib.error
import urllib.parse
import urllib.request
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP

ROOT = pathlib.Path(__file__).resolve().parent.parent
FEED = ROOT / "licenses" / "feed.json"
STATE = ROOT / "licenses" / "state" / "paypal-sync.json"
SUMMARY = pathlib.Path(os.environ.get("LICENSE_SUMMARY_FILE", "/tmp/license-summary.txt"))
SALT = "nextsolution-license-v1"
PAYPAL = "https://api-m.paypal.com"
DEVICE_RE = re.compile(r"(NJ-[A-F0-9]{4}(?:-[A-F0-9]{4}){5}|NS-[A-F0-9]{4}(?:-[A-F0-9]{4}){3})")
TEST_PREFIX = "NJ-7E57-"
FEED_LIMIT = 100
STATE_LIMIT = 5000
LOOKBACK_DAYS = 4  # PayPal can take up to 3 hours to list a payment; also covers missed runs

PRODUCTS = {
    "moduleglass": {
        "name": "Module Glass",
        "markers": {"MODULEGLASS", "MODULEGLASSCC", "CCMODULEBACKGROUNDS"},
        "package": "com.nextsolution.nextaura.cc-module-backgrounds",
        "registry": ROOT / "licenses" / "moduleglass.json",
        "price": Decimal("1.99"),
        "legacy_price": Decimal("1.00"),
        "price_since": dt.datetime(2026, 12, 19, tzinfo=dt.timezone.utc),
    },
    "quickfloat": {
        "name": "QuickFloat Folders",
        "markers": {"QUICKFLOAT", "QUICKFLOATFOLDERS", "QFF"},
        "package": "com.nextsolution.quickfloatfolders",
        "registry": ROOT / "licenses" / "quickfloat.json",
        "price": Decimal("0.99"),
        "legacy_price": Decimal("0.99"),
        "price_since": dt.datetime(2026, 12, 20, tzinfo=dt.timezone.utc),
    },
    "nextnotify": {
        "name": "Next Notify",
        "markers": {"NEXTNOTIFY"},
        "package": "com.nextsolution.nextnotify",
        "registry": ROOT / "licenses" / "nextnotify.json",
        "price": Decimal("2.99"),
        "legacy_price": Decimal("2.99"),
        "price_since": dt.datetime(2026, 12, 21, tzinfo=dt.timezone.utc),
    },
    "nextlock": {
        "name": "NextLock",
        "markers": {"NEXTLOCK", "NSLOCK", "LOCKGLYPHTIME"},
        "package": "com.nextsolution.lockglyphtime",
        "registry": ROOT / "licenses" / "nextlock.json",
        "price": Decimal("1.99"),
        "legacy_price": Decimal("1.00"),
        "price_since": dt.datetime(2026, 12, 23, tzinfo=dt.timezone.utc),  # price rose during 22 Dec; honour 1.00 that day
    },
    "rotor": {
        "name": "Rotor",
        "markers": {"ROTOR"},
        "package": "com.nextsolution.rotor",
        "registry": ROOT / "licenses" / "rotor.json",
        "price": Decimal("1.99"),
        "legacy_price": Decimal("1.99"),
        "price_since": dt.datetime(2026, 12, 22, tzinfo=dt.timezone.utc),
    },
    "nextcontrol": {
        "name": "Next Control",
        "markers": {"NEXTCONTROL"},
        "package": "com.nextsolution.nextcontrol",
        "registry": ROOT / "licenses" / "nextcontrol.json",
        "price": Decimal("1.00"),
        "legacy_price": Decimal("1.00"),
        "price_since": dt.datetime(2026, 12, 28, tzinfo=dt.timezone.utc),
    },
    "nextsettings": {
        "name": "Next Settings",
        "markers": {"NEXTSETTINGS"},
        "package": "com.nextsolution.nextsettings",
        "registry": ROOT / "licenses" / "nextsettings.json",
        "price": Decimal("1.00"),
        "legacy_price": Decimal("1.00"),
        "price_since": dt.datetime(2026, 12, 28, tzinfo=dt.timezone.utc),
    },
    "nextscenes": {
        "name": "Next Scenes",
        "markers": {"NEXTSCENES"},
        "package": "com.nextsolution.nextscenes",
        "registry": ROOT / "licenses" / "nextscenes.json",
        "price": Decimal("1.99"),
        "legacy_price": Decimal("1.99"),
        "price_since": dt.datetime(2026, 12, 30, tzinfo=dt.timezone.utc),
    },
    "nextmessages": {
        "name": "Next Messages",
        "markers": {"NEXTMESSAGES"},
        "package": "com.nextsolution.nextmessages",
        "registry": ROOT / "licenses" / "nextmessages.json",
        "price": Decimal("1.99"),
        "legacy_price": Decimal("1.99"),
        "price_since": dt.datetime(2026, 12, 30, tzinfo=dt.timezone.utc),
    },
    "nextphone": {
        "name": "Next Phone",
        "markers": {"NEXTPHONE"},
        "package": "com.nextsolution.nextphone",
        "registry": ROOT / "licenses" / "nextphone.json",
        "price": Decimal("1.99"),
        "legacy_price": Decimal("1.99"),
        "price_since": dt.datetime(2026, 12, 30, tzinfo=dt.timezone.utc),
    },
    "nextphotos": {
        "name": "Next Photos",
        "markers": {"NEXTPHOTOS"},
        "package": "com.nextsolution.nextphotos",
        "registry": ROOT / "licenses" / "nextphotos.json",
        "price": Decimal("1.99"),
        "legacy_price": Decimal("1.99"),
        "price_since": dt.datetime(2026, 12, 30, tzinfo=dt.timezone.utc),
    },
}

# PayPal transaction event codes (https://developer.paypal.com/docs/transaction-search/transaction-event-codes/)
REFUND_CODES = {"T1106", "T1107", "T1201", "T1202"}  # reversal, refund, chargeback, chargeback reversal fee


def now() -> dt.datetime:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0)


def iso(value: dt.datetime) -> str:
    return value.astimezone(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


def sha(text: str) -> str:
    return hashlib.sha256(text.encode()).hexdigest()


def license_token(device: str, package: str) -> str:
    return sha(f"{device}|{package}|{SALT}")


def masked(device: str) -> str:
    parts = device.split("-")
    if len(parts) < 3:
        return device
    return "-".join([parts[0], parts[1]] + ["••••"] * (len(parts) - 3) + [parts[-1]])


def load_json(path: pathlib.Path, fallback):
    try:
        return json.loads(path.read_text())
    except FileNotFoundError:
        return fallback


def write_json(path: pathlib.Path, data, *, ensure_ascii=True, sort_keys=True, indent=2, separators=None) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(data, indent=indent, sort_keys=sort_keys, ensure_ascii=ensure_ascii, separators=separators) + "\n"
    if not path.exists() or path.read_text() != text:
        path.write_text(text)


class Registry:
    """licenses/<product>.json in the same format NS Admin writes."""

    def __init__(self, product_id: str):
        self.product = PRODUCTS[product_id]
        self.path = self.product["registry"]
        self.data = load_json(self.path, {
            "schema": 1, "product": self.product["name"], "package": self.product["package"],
            "price": str(self.product["price"]), "currency": "USD", "updatedAt": iso(now()), "active": [], "devices": [],
        })
        self.changed = False

    def is_active(self, device: str) -> bool:
        return license_token(device, self.product["package"]) in {t.lower() for t in self.data.get("active", [])}

    def set_active(self, device: str, active: bool, model: str = "", ios: str = "") -> bool:
        token = license_token(device, self.product["package"])
        tokens = {t.lower() for t in self.data.get("active", [])}
        records = [r for r in self.data.get("devices", []) if r.get("token", "").lower() != token]
        if active:
            if token in tokens:
                return False
            tokens.add(token)
            record = {"token": token, "maskedDeviceID": masked(device), "activatedAt": iso(now())}
            if model:
                record["deviceModel"] = model
            if ios:
                record["iosVersion"] = ios
            records.append(record)
        else:
            if token not in tokens:
                return False
            tokens.discard(token)
        self.data["active"] = sorted(tokens)
        self.data["devices"] = sorted(records, key=lambda r: r.get("maskedDeviceID", ""))
        self.data["price"] = str(self.product["price"])
        self.data["updatedAt"] = iso(now())
        self.changed = True
        return True

    def save(self) -> None:
        if self.changed:
            # NS Admin writes with Swift's pretty printer (" : "); keep that style so diffs stay small.
            write_json(self.path, self.data, ensure_ascii=False, separators=(",", " : "))


class Feed:
    def __init__(self):
        self.data = load_json(FEED, {"schema": 1, "updatedAt": iso(now()), "events": []})
        self.added: list[dict] = []

    def add(self, **event) -> None:
        event.setdefault("at", iso(now()))
        event["id"] = event.get("id") or f"{event['kind']}-{secrets.token_hex(6)}"
        self.data["events"] = ([event] + self.data.get("events", []))[:FEED_LIMIT]
        self.data["updatedAt"] = iso(now())
        self.added.append(event)

    def save(self) -> None:
        if self.added:
            write_json(FEED, self.data, ensure_ascii=False)


class State:
    def __init__(self):
        self.data = load_json(STATE, {"schema": 1, "payments": {}, "tests": []})
        self.data.setdefault("payments", {})
        self.data.setdefault("tests", [])
        self.changed = False

    def seen(self, txid: str) -> dict | None:
        return self.data["payments"].get(sha(txid))

    def remember(self, txid: str, **info) -> None:
        payments = self.data["payments"]
        payments[sha(txid)] = {**info, "at": iso(now())}
        if len(payments) > STATE_LIMIT:
            for key in sorted(payments, key=lambda k: payments[k].get("at", ""))[: len(payments) - STATE_LIMIT]:
                del payments[key]
        self.changed = True

    def save(self) -> None:
        if self.changed:
            self.data["updatedAt"] = iso(now())
            write_json(STATE, self.data)


# ---------------------------------------------------------------- PayPal


def paypal_request(url: str, *, token: str | None = None, data: bytes | None = None, basic: str | None = None):
    request = urllib.request.Request(url, data=data)
    request.add_header("Accept", "application/json")
    request.add_header("User-Agent", "NextJailbreak-LicenseSync/1.0")
    if basic:
        request.add_header("Authorization", "Basic " + base64.b64encode(basic.encode()).decode())
        request.add_header("Content-Type", "application/x-www-form-urlencoded")
    if token:
        request.add_header("Authorization", f"Bearer {token}")
        request.add_header("PayPal-Enforce-ISO8601-Format", "true")
    try:
        with urllib.request.urlopen(request, timeout=45) as response:
            return json.loads(response.read().decode())
    except urllib.error.HTTPError as error:
        body = error.read().decode(errors="replace")[:400]
        raise SystemExit(f"PayPal error {error.code}: {body}")


def paypal_transactions(client_id: str, secret: str) -> list[dict]:
    auth = paypal_request(f"{PAYPAL}/v1/oauth2/token", data=b"grant_type=client_credentials", basic=f"{client_id}:{secret}")
    token = auth["access_token"]
    end = now()
    start = end - dt.timedelta(days=LOOKBACK_DAYS)
    details: list[dict] = []
    page, total = 1, 1
    while page <= total and page <= 20:
        query = urllib.parse.urlencode({
            "start_date": iso(start), "end_date": iso(end), "fields": "transaction_info,cart_info",
            "page_size": 500, "page": page,
        })
        result = paypal_request(f"{PAYPAL}/v1/reporting/transactions?{query}", token=token)
        details.extend(result.get("transaction_details") or [])
        total = int(result.get("total_pages") or 1)
        page += 1
    return details


# ---------------------------------------------------------------- matching


def discounted(price: Decimal) -> Decimal:
    """Once an iPhone owns any tweak, every other tweak is 50% off (rounded half up to the cent)."""
    return (price / 2).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)


def owns_another(device: str, product_id: str, registries: dict) -> bool:
    return any(pid != product_id and registry.is_active(device) for pid, registry in registries.items())


def parse_purchase(detail: dict) -> dict | None:
    """Returns the product/device a payment is for, or None if it's not a tweak license."""
    info = detail.get("transaction_info") or {}
    custom = (info.get("custom_field") or "").strip()
    items = [(i.get("item_name") or "") for i in ((detail.get("cart_info") or {}).get("item_details") or [])]
    haystack = " | ".join([custom, info.get("transaction_subject") or "", info.get("transaction_note") or ""] + items)
    parts = custom.split("|")
    marker = re.sub(r"[\s_-]", "", parts[0]).upper() if parts else ""
    product_id = next((pid for pid, p in PRODUCTS.items() if marker in p["markers"]), None)
    if not product_id:
        upper = haystack.upper()
        product_id = next((pid for pid, p in PRODUCTS.items() if p["name"].upper() in upper), None)
    if not product_id:
        return None
    device = parts[1].strip().upper().replace(" ", "") if product_id and len(parts) > 1 and marker in PRODUCTS[product_id]["markers"] else ""
    if not DEVICE_RE.fullmatch(device):
        match = DEVICE_RE.search(haystack.upper())
        device = match.group(1) if match else ""
    return {
        "product": product_id,
        "device": device,
        "model": parts[3].strip()[:40] if len(parts) > 3 else "",
        "ios": parts[4].strip()[:20] if len(parts) > 4 else "",
    }


def amount_of(info: dict) -> tuple[Decimal, str]:
    money = info.get("transaction_amount") or {}
    try:
        return Decimal(str(money.get("value", "0"))), (money.get("currency_code") or "").upper()
    except InvalidOperation:
        return Decimal("0"), ""


def paid_at(info: dict) -> dt.datetime:
    text = info.get("transaction_initiation_date") or info.get("transaction_updated_date") or ""
    try:
        return dt.datetime.fromisoformat(text.replace("Z", "+00:00"))
    except ValueError:
        return now()


def process(details: list[dict], registries: dict, feed: Feed, state: State, *, test: bool = False) -> None:
    payments = []
    refunds = []
    for detail in details:
        info = detail.get("transaction_info") or {}
        code = (info.get("transaction_event_code") or "").upper()
        if code in REFUND_CODES or (info.get("paypal_reference_id") and amount_of(info)[0] < 0):
            refunds.append(info)
        elif code.startswith("T00") and amount_of(info)[0] > 0:
            payments.append(detail)

    payments.sort(key=lambda d: paid_at(d["transaction_info"]))  # oldest first, so a full-price buy unlocks the discount
    for detail in payments:
        info = detail["transaction_info"]
        txid = info.get("transaction_id") or ""
        status = (info.get("transaction_status") or "").upper()
        if not txid or state.seen(txid) or status not in {"S", ""}:
            continue  # pending payments are picked up once PayPal marks them successful
        purchase = parse_purchase(detail)
        if not purchase:
            continue
        product = PRODUCTS[purchase["product"]]
        amount, currency = amount_of(info)
        minimum = product["price"] if paid_at(info) >= product["price_since"] else product["legacy_price"]
        device = purchase["device"]
        if device and owns_another(device, purchase["product"], registries):
            minimum = min(minimum, discounted(product["price"]))
        common = dict(product=purchase["product"], productName=product["name"], package=product["package"],
                      model=purchase["model"], ios=purchase["ios"], amount=str(amount), currency=currency,
                      payment=("TEST-" if test else "…") + txid[-4:], test=test)
        problem = None
        if not device:
            problem = "No valid Device ID in the PayPal order."
        elif currency != "USD" or amount < minimum:
            problem = f"Paid {amount} {currency or '?'}; the license costs {minimum} USD."
        if problem:
            state.remember(txid, product=purchase["product"], device=device, status="review")
            feed.add(kind="review", device=device, activated=False, note=problem, **common)
            continue
        registry = registries[purchase["product"]]
        newly = registry.set_active(device, True, purchase["model"], purchase["ios"])
        state.remember(txid, product=purchase["product"], device=device, status="activated", test=test)
        if test and device not in state.data["tests"]:
            state.data["tests"].append(device)
        feed.add(kind="test" if test else "paid", device=device, activated=True,
                 note=("Activated automatically." if newly else "Already active."), **common)

    for info in refunds:
        ref = info.get("paypal_reference_id") or ""
        record = state.seen(ref) if ref else None
        if not record or record.get("status") != "activated":
            continue
        product_id, device = record["product"], record["device"]
        still_paid = any(r.get("device") == device and r.get("product") == product_id and r.get("status") == "activated"
                         and key != sha(ref) for key, r in state.data["payments"].items())
        record["status"] = "refunded"
        state.changed = True
        if still_paid:
            continue
        if registries[product_id].set_active(device, False):
            product = PRODUCTS[product_id]
            feed.add(kind="revoked", product=product_id, productName=product["name"], package=product["package"],
                     device=device, activated=False, payment="…" + ref[-4:], test=False,
                     note="PayPal refund or reversal; license revoked automatically.")


def ipn_detail(ipn: dict) -> dict:
    """An instant PayPal message (IPN) in the shape of a Transaction Search result."""
    text = lambda key: str(ipn.get(key) or "").strip()
    paid = text("status") == "Completed"
    info = {
        "transaction_id": text("txn"),
        "transaction_event_code": "T0006" if paid else "T1107",
        "transaction_status": "S",
        "transaction_initiation_date": iso(now()),
        "transaction_amount": {"value": text("amount"), "currency_code": text("currency")},
        "custom_field": text("custom"),
    }
    if not paid:
        info["paypal_reference_id"] = text("parent")
    return {"transaction_info": info, "cart_info": {"item_details": [{"item_name": text("item")}]}}


def simulated_payment(device: str, product_id: str = "moduleglass") -> dict:
    product = PRODUCTS[product_id]
    marker = product_id.upper()
    return {
        "transaction_info": {
            "transaction_id": "TEST" + secrets.token_hex(8).upper(),
            "transaction_event_code": "T0006",
            "transaction_status": "S",
            "transaction_initiation_date": iso(now()),
            "transaction_amount": {"value": str(product["price"]), "currency_code": "USD"},
            "custom_field": "|".join([marker, device, product["package"], "TEST-iPhone", "16.0"]),
        },
        "cart_info": {"item_details": [{"item_name": f"{product['name']} License — {device}"}]},
    }


def random_test_device() -> str:
    groups = [secrets.token_hex(2).upper() for _ in range(5)]
    return TEST_PREFIX + "-".join(groups)


def main() -> int:
    mode = (os.environ.get("SYNC_MODE") or "live").strip().lower()
    registries = {pid: Registry(pid) for pid in PRODUCTS}
    feed, state = Feed(), State()

    if mode == "test":
        device = (os.environ.get("TEST_DEVICE") or "").strip().upper()
        if not DEVICE_RE.fullmatch(device):
            device = random_test_device()
        product_id = (os.environ.get("TEST_PRODUCT") or "moduleglass").strip().lower()
        if product_id not in PRODUCTS:
            product_id = "moduleglass"
        print(f"TEST {PRODUCTS[product_id]['name']} purchase for {device} (simulated, no PayPal call)")
        process([simulated_payment(device, product_id)], registries, feed, state, test=True)
    elif mode == "ipn":
        # Read from the event file, not the environment, so payment IDs never appear in the public log.
        event = json.loads(pathlib.Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        ipn = (event.get("client_payload") or {}).get("ipn") or {}
        if ipn.get("status") not in {"Completed", "Refunded", "Reversed"} or not ipn.get("txn"):
            raise SystemExit("The PayPal message is incomplete.")
        print(f"Instant PayPal message: {ipn['status']}")
        process([ipn_detail(ipn)], registries, feed, state)
    elif mode == "cleanup-tests":
        tested = {(r.get("device"), r.get("product")) for r in state.data["payments"].values() if r.get("test")}
        for device in list(state.data["tests"]):
            if not device.startswith(TEST_PREFIX):
                print(f"Kept {masked(device)}: a real iPhone, not a made-up test ID")
                continue
            for product_id, registry in registries.items():
                # Only undo what a test activated; the same iPhone may really own another tweak.
                if (device, product_id) in tested and registry.set_active(device, False):
                    print(f"Revoked test device {masked(device)} ({PRODUCTS[product_id]['name']})")
        state.data["tests"] = []
        state.changed = True
    else:
        client_id = os.environ.get("PAYPAL_CLIENT_ID", "").strip()
        secret = os.environ.get("PAYPAL_CLIENT_SECRET", "").strip()
        if not client_id or not secret:
            print("::notice::PAYPAL_CLIENT_ID / PAYPAL_CLIENT_SECRET secrets are not set yet; live PayPal sync skipped.")
            return 0
        details = paypal_transactions(client_id, secret)
        print(f"PayPal returned {len(details)} transaction(s) from the last {LOOKBACK_DAYS} days")
        process(details, registries, feed, state)

    for registry in registries.values():
        registry.save()
    feed.save()
    state.save()

    summary = ", ".join(f"{e['kind']} {e['productName']} {masked(e['device']) if e.get('device') else '(no device)'}" for e in feed.added)
    if mode == "cleanup-tests":
        summary = "test devices revoked"
    SUMMARY.write_text(summary or "no changes")
    for event in feed.added:
        print(f"{event['kind'].upper()}: {event['productName']} {masked(event['device']) if event.get('device') else ''} — {event.get('note', '')}")
    if not feed.added and mode != "cleanup-tests":
        print("No new license events.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
