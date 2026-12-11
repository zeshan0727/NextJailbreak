# Nexio — RootHide test 1
Native UIKit package manager prototype targeting iOS 16 and RootHide. Independent package identifier; no Sileo replacement, dependency removal, or separate dpkg database.
 
- Reads installed packages and existing APT sources through jbroot().
- Imports a local Debian package via document picker or registered Open In document association.
- Requires explicit installation approval; validates architecture and uses native APT, without forced dependency overrides or removals.
- Displays APT status percentages when supplied, streams output, copies logs, stores transaction logs and offers respring after successful installation.
 
First device test: import a small known-good RootHide .deb, verify Cancel does not install, install and confirm Sileo sees it, test an invalid file and copy log, then test respring. Do not uninstall Sileo. Test on a backed-up device.
 
Limitations: unverified RootHide root-persona launch and app registration; no dedicated share extension yet (Open In behavior depends on host app), no repository editing, remote package discovery, upgrades or uninstall UI. Device test required before normal use. No fake progress or simulated installs.
