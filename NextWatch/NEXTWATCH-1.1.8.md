# NextWatch 1.1.8 (19) · Relay First Query Test

For RootHide on iOS 16.0 build 20A362. Pairing with watchOS 26 is unconfirmed.

## What changed

Version 1.1.6 saw a relay query 344 ms after NanoRegistry started. In 1.1.7 the first recorded query arrived 33.934 seconds after launch, 132 ms after Bridge opened. The five-second timer had already expired. The native answer stayed OFF. The direct Bluetooth transaction ended after 59.996 seconds without a recorded EP discovery callback.

The daemon now handles its first genuine NanoRegistry relay query before pairing regardless of launch delay. It checks both switches and the signatures of the two pairing routes and completion method. Later idle queries pass through. An active camera session retains its existing time limits. Manual and closed sessions receive native responses. The tweak keeps the camera fix and leaves pairing credentials, Bluetooth scan parameters and system preferences untouched.

Before changing the first OFF response, NextWatch creates a recovery marker. The 15-second stability interval starts at that change. If interrupted, the next daemon launch holds the experiment off for its lifetime and clears the marker after 15 stable seconds.

## One test

Install with Sileo, restart userspace, then try normal camera pairing in Watch. Both switches default to on in the new version. Logging starts automatically. If pairing fails, choose **Copy Entire Log** in NextWatch.

- **FIRST_RELAY_OFF_TO_ON** means NextWatch returned ON for the first eligible daemon query.
- **EP_RELAY_BEGIN** means iOS entered the Network Relay transaction. **EP_DIRECT_BEGIN** means it entered direct Bluetooth. The log can show both if iOS tried both.
- If only direct Bluetooth ran after a changed response, the change alone was insufficient on that attempt. A transport selection or transaction ending alone cannot establish pairing.

## Rollback

Turn off **Try Network Relay** to keep the camera fix, or turn off **Enable NextWatch** to disable both changes. Restart userspace after either change. To remove the package, uninstall through Sileo and restart userspace.
