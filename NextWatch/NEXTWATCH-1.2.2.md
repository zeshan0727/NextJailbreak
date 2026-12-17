# NextWatch 1.2.2 (24) · Watch Connection Probe

For RootHide on iOS 16.0 build 20A362. Pairing with watchOS 26 has not been confirmed.

## What 1.2.1 showed

- The camera code decodes on iOS 16: an 8-character pairing name, a 32-byte out-of-band key, and the options `gizmoPairingVersion` and `isAltAccountGizmo`.
- No broadcast carried that name or the old pairing service `9AA4730F-…`.
- With the Watch resting on the phone, the strongest device (−28 dBm, 1,701 broadcasts, connectable) sent FE25 service data (13 bytes, first byte 0x06) plus an Apple Nearby Info tag (type 0x10). This is almost certainly the Watch's watchOS 26 pairing broadcast.

## What changed

- **Pairing versions.** The numeric values of the camera code options are logged (`CAMERA_OPTION`), including the Watch's `gizmoPairingVersion`. Bridge also reads the iPhone's own NanoRegistry pairing versions from `NRPairingCompatibilityVersionInfo` through its zero-argument integer getters (`PHONE_PAIRING_VERSION`). This is read-only.
- **Watch candidate.** During the widened camera scan, the strongest connectable FE25 broadcaster at −45 dBm or better becomes the candidate after 20 sightings (`CANDIDATE_SELECTED`, with the first three bytes of its FE25 data). It is passed to EP's native discovery path (`FORWARD_CANDIDATE`).
- **Connection probe.** A separate central in nanoregistryd connects to the candidate and lists its GATT services and characteristics with their property flags (`GATT_SERVICE`, `GATT_CHAR`, `GATT_DONE`). No values are read or written. It stops after 20 s or once the listing is complete, and it never counts as native discovery.

## One test

1. Install the DEB and restart userspace.
2. Put the Watch flat on top of the iPhone and keep it there.
3. Pair with the camera until it fails, then tap **Copy Entire Log**.

## Rollback

Turn off **Scan filter test** to stop the widened scan, the candidate and the probe. Turn off **Enable NextWatch** to disable everything. Restart userspace after either change.
