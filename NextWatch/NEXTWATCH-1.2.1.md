# NextWatch 1.2.1 (23) · Watch Identification Test

For RootHide on iOS 16.0 build 20A362. Pairing with watchOS 26 has not been confirmed.

## What 1.2.0 showed

The widened camera scan received 11,021 broadcasts in 60 s: 4,645 from Apple devices and 1,775 with the FE25 service. None carried the iOS 16 Watch pairing service `9AA4730F-…` in any field. The Watch is broadcasting something else.

## What changed

- **Camera code shape (Bridge).** When the camera reads the Watch, NextWatch logs the length of the pairing name, the length and class of the out-of-band key, and the option keys passed to NanoRegistry (`CAMERA_ARGS`). It does not log the name, key or option values. A 32-bit fingerprint of the name is shared with nanoregistryd for this attempt only.
- **Find the Watch by name (nanoregistryd).** During the widened scan, each broadcast's local name is fingerprinted and compared. The first match is logged with its structure (`NAME_MATCH`) and a summary is written at the end (`NAME_SUMMARY`, `NAME_SHAPE`).
- **Pass the Watch's real broadcast to iOS 16.** A broadcast whose name matches the camera code is delivered to EP's native discovery path even without the old pairing service UUID (`FORWARD_BY_NAME`). This is the genuine Watch peripheral. Nothing is spoofed.
- **Strong-signal fingerprints.** Broadcasts at −50 dBm or stronger are grouped by structure and listed most frequent first (`NEAR_ADV`): connectable flag, name length, service UUIDs, service-data UUIDs with length and first byte, Apple TLV types and lengths, and TX power. No payload bytes, addresses or names are logged.

Everything else is the same as 1.2.0.

## One test

1. Install with Sileo and restart userspace.
2. Put the Watch flat on top of the iPhone and keep it there for the whole attempt.
3. Pair with the camera until it fails or times out (about 60 s).
4. Open NextWatch and tap **Copy Entire Log**.

## Rollback

Turn off **Scan filter test** to stop widening the scan and forwarding by name. Turn off **Enable NextWatch** to disable everything. Restart userspace after either change.
