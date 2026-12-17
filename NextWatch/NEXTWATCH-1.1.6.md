# NextWatch 1.1.6 · Native Transport Test

For the iPhone running iOS 16.0 build 20A362 with RootHide and ElleKit. This package has no established watchOS 26 compatibility. It preserves the native camera change from 1.1.5.

## One test

1. Install the Debian package using Sileo and restart userspace to reload the tweak in both processes.
2. Open Watch and try camera pairing normally. NextWatch does not need to be open.
3. If it fails, open NextWatch and use **Copy Entire Log**. The latest attempt and event timeline are in the same report.

## Experiment

Earlier traces showed direct and Network Relay methods on the native pairing transaction class. The 1.1.5 event label combined them, so the earlier transport is unknown. Adding same-service solicitation produced no observed discovery callback. This build passes the original CoreBluetooth services and options through unchanged.

The [PairBack project](https://github.com/RomashkaTea/apple-pairback) documents an iOS 18 experiment with several changes. Those reports do not establish which change mattered or whether iOS 16 implements the necessary protocol. This test uses only the named NanoRegistry transport option. It never changes installation identity, compatibility versions, system preference files or authentication rules.

NextWatch responds only to genuine OS queries for the exact option during the native camera preview (up to two minutes) or the camera request (up to 90 seconds). A live daemon must have resolved the two native transaction paths and the end method against the expected signatures. A closed, manual, missing or stale window leaves the original result intact. iOS may cache the option before the window, ignore it or never ask. Apple starts each pairing routine and controls the scan lifecycle.

## Reading the report

- **RELAY_SELECTED** records an option response. **EP_RELAY_BEGIN** records entry into the native Network Relay path. **EP_DIRECT_BEGIN** records direct Bluetooth. Both can occur in one attempt.
- **CB_PACKET**, **CENTRAL_RESULT**, **DAEMON_RESULT** and **EP_RESULT** show delivery at different native handlers. These events alone cannot identify a Watch. Some transports may skip one or more handlers.
- **EP_TRANSACTION_ENDED** can accompany a timeout. Pairing success requires corroborating native outcome, matched registry and setup signals. Object replacement or unavailable native getters can leave a stage unconfirmed even when the user interface proceeds.
- Logs contain event labels and timing only. No pairing keys, Bluetooth addresses, names, packet contents or user messages are recorded.

## Rollback

Turn off **Try Network Relay** to keep the camera and observations. To remove the experiment, uninstall NextWatch in Sileo and restart userspace. Settings and diagnostic history for each version are kept separately. Clear Logs affects local 1.1.6 reports only. Existing Watch and NanoRegistry data are untouched by the controls.
