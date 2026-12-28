# F509 Bar

**Your D-Link F509's signal, battery and data use, in the Mac menu bar.**

The F509 is a pocket 5G router. Its battery level, signal and data use are normally behind a web page and an admin password. F509 Bar signs in for you and keeps them one click away.

<img src="Images/panel.png" width="320" alt="The F509 Bar panel: operator and network type, battery level, signal strength for each band, data speed and totals, and the eSIM profiles with the active one ticked">

*Made-up data.*

## Install

[**Download F509 Bar**](https://dl.salesas.com/f509-bar/latest/f509-bar-latest.dmg) for macOS 15 or later, on Apple silicon or Intel. It is signed and notarised. You can also get it from [Releases](https://github.com/rsalesas/f509-bar/releases).

1. Drag F509 Bar into Applications and open it.
2. Join the router's network. F509 Bar finds the router by itself.
3. Click the menu bar icon and type the router's admin password.

macOS may ask whether F509 Bar can find devices on your local network. It needs that to reach the router.

## What it shows

- **In the menu bar:** signal bars and battery percentage.
- **Connection:** operator, network type, roaming, and how long it has been connected.
- **Signal:** each band in use with its strength (RSRP) and clarity (SINR), and an overall rating from Poor to Excellent.
- **Data:** current speed and the router's running total. If you turn on monthly statistics in the router's settings, it also shows this month and your allowance.
- **Network mode:** which mobile networks the router may use, and a menu to change it.
- **eSIM:** every profile on the router, with the active one ticked.

The router counts data for the whole device. It doesn't report it per eSIM or per session, so neither does F509 Bar.

## Choosing 4G or 5G

Pick a **Network mode** in the panel, such as **4G Only** where 5G keeps dropping in and out. The choices are the router's own. The change can interrupt the connection briefly, and the router keeps the mode until you change it. **Automatic** goes back to using everything.

This is the only setting F509 Bar changes, and only when you choose it. It can't switch eSIMs or send messages.

## Privacy and security

- **Your password** is kept in your Mac's Keychain. It is sent only to your router, over HTTPS.
- **The right router.** The F509 makes its own certificate, so F509 Bar remembers the one it saw when you first signed in. If a device with a different certificate answers later, for example on a hotel network that uses the same address, the password isn't sent.
- **Wrong passwords** you type are never retried, because the router locks sign-in after several. A saved password that worked before gets a second try if the router refuses it, since a router that is starting up can do that. It stays in your Keychain until you choose **Forget Password**.
- **What you see stays on your Mac.** Nothing read from the router is sent anywhere.
- **Update checks.** Once a day, F509 Bar asks `dl.salesas.com` for the latest version. The request says which version of F509 Bar and macOS is asking, and whether it is this copy's first check of the day, week or month, so that copies in use can be counted. It carries no identifier and nothing about you or your router. As with any web request from a Mac, the server also sees your IP address and preferred language. Turn it off with **Check for Updates Daily** in the gear menu.
- **Updates** install only when you choose to, and only if they are signed by the same developer. See [UpdateKit](https://github.com/rsalesas/UpdateKit).

## Good to know

- **One session at a time.** The router appears to allow a single sign-in. If you open its web page, F509 Bar has to sign out. **Open Router Page** in the gear menu does that for you and pauses for 15 minutes, or until you click **Resume Now**. If you open the page another way, F509 Bar steps aside for five minutes once it notices. Quitting F509 Bar signs out.
- **Tested on** one F509, firmware 1.01.01WW. Other firmware, or other routers built on the same software, may differ. Reports are welcome.
- The tick beside an eSIM assumes the second SIM slot is the eSIM. This hasn't been tested with a physical SIM in use.

## The router's API

The F509's web page is a Vue app talking to a JSON API at `https://192.168.125.1/api`. There is no official documentation; this comes from reading that page's code and watching its answers.

**Signing in:** `POST /api/auth/login` with the form field `password`, written as four uppercase hex digits per character (`Ab1` becomes `004100620031`). Send the `data.token` you get back as the `Authorization` header, with no `Bearer`. `POST /api/auth/refresh` with `type=1` every 30 seconds keeps the session open.

**Answers** look like `{"code": 0, "data": …, "message": "…"}`, where code 0 means success.

| `GET` | What it has |
|---|---|
| `/api/auth/first` | Whether the router is set up, and any sign-in lock. Needs no sign-in |
| `/api/mobile/internet` | Operator, network type, SIM state, roaming, signal bars, connection time |
| `/api/mobile/band` | Each band: RSRP, RSRQ, RSSI, SINR, bandwidth, cell |
| `/api/battery` | `remaining_charge` (percent), `status` (`"1"` is charging), power saving |
| `/api/traffic/setting` | Speeds as text, total and monthly bytes, limits |
| `/api/esim/profiles` | Profiles with name, carrier, ICCID and `state` |
| `/api/system/about`, `/api/system/performance` | Model, firmware, identifiers; memory and temperatures |

**Network mode:** `POST /api/mobile/internet` with the form field `network_type`, using a `value` from `internet.networkType_map_list` in the `GET` answer. `internet.network_mode_value` has the mode in use, in different numbers: 31 is automatic, 23 5G SA, 24 5G NSA, 12 4G/3G, 11 4G only and 2 3G.

`tools/probe.py` saves a copy of these answers with identifiers removed, which helps when reporting a problem. Read the file before you share it.

## Build it yourself

You need Xcode 26 or later.

```sh
tools/test.sh                  # all tests, against two fake routers
SIGN_ID=- tools/build.sh       # build/F509 Bar.app, signed to run on this Mac
```

`Sources/F509Kit` talks to the router and `Sources/F509Bar` is the menu bar app. `tools/mock_router.py` is the fake router. `tools/release.sh` makes the signed and notarised release, and needs the maintainer's certificates.

## Licence

[MIT](LICENSE). F509 Bar is an independent project. It is not made, endorsed or supported by D-Link, whose name and product names belong to their owners.
