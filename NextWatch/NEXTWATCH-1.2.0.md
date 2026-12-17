# NextWatch 1.2.0 (22) · Scan Filter Test

For RootHide on iOS 16.0 build 20A362. Pairing with watchOS 26 has not been confirmed.

## What 1.1.9 showed

On the direct Bluetooth path the phone side worked: Bluetooth was powered, EP created its central and started the native scan 0.13 s after the camera request, using the Watch pairing service filter `9AA4730F-B25C-4CC3-B821-C931559FC196` with duplicates allowed. In 60 s, no advertisement reached even the lowest CoreBluetooth handler in nanoregistryd. The 10 s warning came from EP's own discovery timer (`cancelDiscoveryCounter` → `notifyDelegateOfPossibleBluetoothFailure`). The transaction then cancelled (`cancelWithError:`). The device-appeared callbacks, the Bluetooth pair request and device creation never ran.

So either the Watch does not advertise that service in a form iOS 16's filter matches, or bluetoothd drops it before delivery.

## What changed

- **Scan filter test (new switch, on by default).** It acts only on EP's own camera-pairing scan: the scan must ask for exactly the Watch pairing service, the camera request must be open, and the central's delegate must be `EPCentralManagerManager` with the discovery hook installed. The scan then runs with no service filter. The same options are kept. Inside nanoregistryd, every result is checked for the Watch pairing UUID in the service UUIDs, overflow UUIDs, solicited UUIDs and service data. Only matching results are delivered to EP. All others are dropped, as the native filter would have done.
- Logged per widened scan: `SCAN_FILTER_RELAXED` or `SCAN_FILTER_NATIVE <reason>`, `ADV_FIRST`, `WATCH_ADV_MATCH <fields>`, `ADV_SUMMARY` (counts of all broadcasts, Apple broadcasts, FE25 broadcasts and matches, plus the fields that matched), `ADV_TIMING`, and `ADV_APPLE_TYPES` (a histogram of the Apple manufacturer-data type byte). No addresses, names or payloads are logged.
- On a widened scan, the lowest-layer event is `CB_PACKET_UNFILTERED`. It is not counted as Watch evidence.
- The trace summary is written 3 s after the transaction end, so cleanup methods are counted rather than listed as never executed.
- The `NRDevice.isConnected` hook is removed because that selector doesn't exist on iOS 16.0.
- The installer registers only the NextWatch app (`uicache -p`) instead of rebuilding every icon.
- A crash during the widened scan holds the test (and the trace) off on the next launch.

The camera fix, the relay switch (still off by default) and the discovery trace are unchanged. Nothing is spoofed or synthesised.

## How to read the result

- **Watch pairing ID seen: Not seen, with broadcasts received > 0.** The Watch doesn't advertise the iOS 16 pairing service in any field. The ADV_APPLE_TYPES histogram shows which Apple broadcast types were present.
- **Watch pairing ID seen in a field, followed by an EP discovery callback.** bluetoothd's filter was dropping it. Native discovery can then proceed. Watch the later stages.
- **Broadcasts received 0.** bluetoothd delivered nothing even unfiltered.

## One test

Install with Sileo, restart userspace, pair with the camera until it fails, then use **Copy Entire Log** in NextWatch.

## Rollback

Turn off **Scan filter test** for the 1.1.9 behaviour. Turn off **Enable NextWatch** to disable everything. Restart userspace after either change.
