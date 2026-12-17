# NextWatch 1.1.7 · Relay Startup Test

For RootHide on iOS 16.0 build 20A362. This experiment tests a timing hypothesis. Pairing with watchOS 26 remains unverified.

## Test once

Install the package with Sileo, restart userspace, then try normal pairing using the Watch camera. Both switches default to on in the new version. NextWatch records startup even if its monitor has never opened. If the attempt fails, open NextWatch and select **Copy Entire Log**.

## What changed

The previous test recorded a NanoRegistry query 344 ms into daemon startup. The normal route observers finished installing at 729 ms. The phone later used direct Bluetooth and the transaction ended about 60 seconds after the camera request. A later query followed the transaction end by 89 ms. Neither query revealed its original value in that version.

During the first five seconds of the daemon process, the new build accepts only the exact NanoRegistry relay query. It checks the method names and signatures of both transport paths and the end callback from Objective-C metadata, independently of the later main queue hooks. If the checks fail, the native answer stands. Bridge keeps the existing camera function. No preference, installation identity, compatibility version, scan parameter or pairing credential is changed.

## How to interpret the result

- **Startup relay** shows the original and returned values from a real query. An OFF → ON response is evidence of a changed answer only.
- **Native path** reports which transaction routine actually ran. Direct Bluetooth after an ON response would mean that the response alone did not select Network Relay on this attempt.
- **Relay after close** records a separate query after the native transaction. The tweak leaves that answer unchanged.
- The event log omits names, packet contents and pairing secrets. No new scanner runs. Pairing requires independent evidence from native discovery or a matched paired device, registry state and completed setup.

## Recovery

Before changing a startup response the daemon reserves a local recovery marker. If startup is interrupted during the first 15 seconds, the next daemon launch holds the experiment off for its lifetime. A stable launch clears the marker. This marker does not affect Watch data.

Turn off **Try Network Relay** for native relay responses with camera support, or disable **Enable NextWatch** to turn off both changes. Restart userspace after changing a switch because iOS may cache a startup decision. To remove the tweak, uninstall it using Sileo and restart userspace.
