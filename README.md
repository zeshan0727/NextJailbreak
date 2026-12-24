# Encore Lite RootHide Fix

Unofficial companion for [Encore Lite](https://github.com/px86-dev/Encore-Lite) on RootHide.

1. `encore-rhfix` puts `_TrollStoreLite` next to apps Encore Lite converted, which RootHide needs before it trusts a re-signed app.
2. `EncoreRHFix.dylib` replaces `vm_remap` in Encore's library, inside converted apps only: from the A12 on, iOS keeps executable
   pages in place and only `vm_protect` with `VM_PROT_COPY` may replace one.

The DEB in `deb/` holds the arm64 build, which is what every converted app runs as.
