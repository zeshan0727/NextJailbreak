# NextWatch 1.1.9 (20) · Discovery Path Trace

For RootHide on iOS 16.0 build 20A362. Pairing with watchOS 26 has not been confirmed.

## What the logs showed

- **1.1.7 (relay answer left OFF):** iOS entered direct Bluetooth. The native scan was active, EP raised `discovererBluetoothMayHaveFailed:` about 10.1 s after the scan started, and the transaction ended at about 60 s. No CoreBluetooth packet, central delegate result or EP discovery callback was recorded.
- **1.1.8 (first relay answer OFF → ON at 0.390 s):** iOS entered the Network Relay transaction. Bluetooth availability, scan start and every delegate layer were not observed.

The relay override does change the transport, but onto a path where nothing in the tweak's scope (Bridge and nanoregistryd) saw discovery start. So 1.1.9 turns **Try Network Relay off by default** and instruments the direct path, the only path that has reached an active scan.

## What changed

- The camera fix (`Bridge.SuppressUHPConfusion` → 0) and the master and relay switches are unchanged. Relay now defaults to off, and settings and logs move to a fresh `NextWatchDiscovery119` folder.
- New **Trace native discovery** switch, on by default. In nanoregistryd it wraps eligible methods of `EPDiscoverer`, `EPDiscovererManager`, `EPCentralManagerManager`, `EPSagaTransactionExtensiblePairing` and discovery-named EP classes from the same image. It records the first call per attempt (`TRACE_FIRST`), the per-method call counts at transaction end (`TRACE_COUNT`, `TRACE_SUMMARY`) and the installed methods that never ran (`TRACE_IDLE`). Arguments and return values pass through unchanged. Only methods with integer or pointer-only signatures and at most six arguments are wrapped.
- Method inventory (`INV_CLASS`, `INV`) lists method names and encodings once per launch, so the next build can target exact selectors.
- The native central's own state is logged (`BT_STATE_*`) from `centralManagerDidUpdateState:`. That makes Bluetooth availability visible even when no scan starts.
- Central creation and delegate class (`CB_CENTRAL_CREATED`), connection attempts (`CB_CONNECT`), the native scan's service filter (`SCAN_FILTER`, `SCAN_UNFILTERED`) and option keys (`SCAN_OPTIONS`) are logged.
- Failure reasons now carry the error domain and code, or the argument class, for `EP_WARNING`, `EP_FAILURE` and `SCAN_REJECTED`.
- Every fixed hook checks that its class and selector exist and that the signature matches. After the third lookup, `HOOK_PROBLEM` and `HOOKS_SUMMARY` say which hooks are missing and why. `ABI_SKIP` now shows the encoding it found.
- The report adds an override-versus-path verdict, the discovery lifecycle, the time of the first delivery at each layer, and the native methods executed.
- Trace safety: a `trace.pending` marker exists while hooks are installed and during a traced transaction. If nanoregistryd dies in that interval, the next launch skips tracing (`TRACE_SAFETY_HOLD`) and clears the marker after 15 s.

Nothing is spoofed or synthesised. There are no added scans, no scan parameter changes, no compatibility-version changes and no pairing-success events. A stage still needs native evidence to show PASS.

## One test

1. Install the DEB with Sileo and restart userspace.
2. Open the Watch app and do normal camera pairing until it fails or times out (about 60 s).
3. Open NextWatch and choose **Copy Entire Log**.

## Rollback

Turn off **Trace native discovery** to keep the 1.1.8 behaviour without tracing. Turn off **Enable NextWatch** to disable everything. Restart userspace after either change.
