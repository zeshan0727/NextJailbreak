# App Bucket re-sign

Signs an app that is already on the App Bucket with the general signing profile
(NS 2, `com.nextsolution.*`) and the saved Next Signer certificate.

- `general-profile.cms.b64`: the profile, encrypted to the signing certificate.
- `request.json`: which App Bucket entry to sign. A push to this branch runs it.
  Add `source` (url, sha256) to sign another file than the one listed there.
  Add `new` (name, bundleId, originalId, icon) to add an app that is not listed yet;
  a `source.branch` named `signing/inbox-*` is deleted once the app is live.

Apps with their own iCloud profile (Aspire, Next Ledger) are not signed here.
