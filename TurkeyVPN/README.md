# Turkey VPN (iOS 16+)

Native SwiftUI app with two ways to get a Turkish IP:

1. **My Turkey server – one tap.** Uses the iPhone's built-in IPsec client
   (`NEVPNManager`, IKEv1 XAuth / "Cisco IPsec"). Only needs the **Personal VPN**
   entitlement, so there's no packet-tunnel extension.
2. **Free VPN Gate servers.** Downloads the public list from `vpngate.net`,
   shows only Turkey (`TR`) relays and hands the chosen `.ovpn` to
   OpenVPN Connect. Turkish relays are rare, so the list is often empty.

It also has an IP / country check and a copyable diagnostics log.

## Server (one time)

On an Ubuntu or Debian VPS located in Turkey:

```bash
wget https://get.vpnsetup.net -O vpn.sh && sudo sh vpn.sh
```

The script (hwdsl2/setup-ipsec-vpn) prints the server IP, IPsec PSK, username
and password. Enter them in the app under **Server**. Open UDP 500 and 4500 if
the provider has a firewall.

## Build (GitHub Actions)

Workflow: `.github/workflows/build-turkeyvpn-ipa.yml` (runs on pushes that touch
`TurkeyVPN/**`, or manually).

Signing secrets, first match wins:

| What | Secrets |
| --- | --- |
| Certificate | `TURKEYVPN_P12_BASE64` + `TURKEYVPN_P12_PASSWORD`, else `NEXTSIGNER_P12_BASE64` + `NEXTSIGNER_P12_PASSWORD` |
| Profile | `TURKEYVPN_PROFILE_BASE64` (must include Personal VPN), else it's created automatically with an App Store Connect key: `TURKEYVPN_ASC_KEY_ID` / `TURKEYVPN_ASC_ISSUER_ID` / `TURKEYVPN_ASC_KEY_P8_BASE64`, else the `NEXTLEDGER_ASC_*` key |

Automatic profile creation (`ci/signing.py create-profile`):

- registers `com.nextsolution.turkeyvpn` if missing and enables **Personal VPN**
- finds the signing certificate in the team by serial number
- creates (or reuses) `TurkeyVPN CI AdHoc|Dev <hash>` with every enabled
  iPhone/iPad in the account (a new profile is made when devices change)

The key needs the Admin role (or App Manager with access to certificates,
identifiers and profiles).

The IPA is uploaded to `files.nextjailbreak.com` (Cloudflare R2) with an OTA
install page, or to the `turkeyvpn-builds` GitHub pre-release if R2 secrets are
missing. The links are in the run summary.

## Local build

```bash
cd TurkeyVPN
xcodegen generate
open TurkeyVPN.xcodeproj
```

Select your team and enable **Personal VPN** on the App ID.
