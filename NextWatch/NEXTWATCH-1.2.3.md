# NextWatch 1.2.3 (25) · EP Device View

For RootHide on iOS 16.0 build 20A362. Pairing with watchOS 26 has not been confirmed.

## What 1.2.2 showed

- Versions: the Watch's camera code reports `gizmoPairingVersion=26`. The iPhone's NanoRegistry reports min 1, max 99 and current 0.
- After the strongest FE25 broadcaster was passed to EP, EP's device collection recorded it as appeared, displayable and proximate. No 10-second Bluetooth warning appeared. The pairing transaction still never created a device or sent a Bluetooth pair request, and it timed out at 60 s.
- The candidate accepted a connection in 0.7 s. It exposed GAP, GATT, Device Information and two Apple services (`D0611E78-…` with `8667556C-…`, and `9FA480E0-…` with `AF0BADB1-…`). It did not expose the iOS 16 pairing service `9AA4730F-…`.

## What changed

- **Identity check.** The probe reads only Model Number (2A24) and Manufacturer Name (2A29). It never reads the device name.
- **Late services.** The probe subscribes to Service Changed (2A05), keeps the connection open, and lists services again after 8 s (`GATT_SERVICES_AGAIN`). This shows whether the Watch adds a pairing service after a connection.
- **EP device view.** At the first `collection:deviceDidAppear:` of a camera attempt, the EP device object is described by its declared properties: numbers and flags as values, strings and data as lengths, collections as counts (`EP_DEVICE_CLASS`, `EP_DEVICE_PROP`). Displayable events are logged too.

## One test

Install the DEB, restart userspace, put the Watch flat on top of the iPhone, pair with the camera until it fails, then tap **Copy Entire Log**.
