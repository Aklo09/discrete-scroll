# DiscreteScroll (menu bar fork)

This is a fork of [emreyolcu/discrete-scroll](https://github.com/emreyolcu/discrete-scroll)
by Emre Yolcu, a small utility that removes macOS scroll-wheel acceleration
so that each notch of the wheel scrolls a constant number of lines.

See the [original README](https://github.com/emreyolcu/discrete-scroll#readme)
for how the utility works, its configuration through `defaults`, and troubleshooting.
The scrolling behaviour itself is unchanged.

## What this fork adds

<img src="docs/menu.png" alt="DiscreteScroll menu bar menu" width="367">

A menu bar icon (mouse symbol) to control the app without the terminal:

- **Enabled**: turn discrete scrolling on or off without quitting.
- **Lines per Notch**: choose 1–10 lines per notch. The change applies immediately, with no restart.
- **Invert Direction**: reverse the scrolling direction.
- **Accessibility status**: if access is missing, the icon is dimmed and the menu offers
  **Open Accessibility Settings…**. The app starts working as soon as access is granted.
- **Launch at Login**: add or remove the login item (macOS 13 and later).
- **Quit DiscreteScroll**.

It also:

- stops intercepting scroll events as soon as accessibility access is revoked,
  so the mouse no longer freezes,
- turns the event hook back on if macOS switches it off after a timeout,
- adds `build.sh` to build, sign, and install the app.

Settings are stored in the same `com.emreyolcu.DiscreteScroll` defaults domain as the original,
so any existing `lines` value is kept.

Requires macOS 12.0 or later.

## Building and installing

```
./build.sh               # build, sign, install to /Applications and launch
./build.sh --no-install  # build only, into build/Release
```

If a running copy is found (including the original version), it is stopped first.

### Signing

macOS ties the accessibility permission to the app's signature.
If no certificate is found, `build.sh` uses an ad-hoc signature,
and you may have to grant access again after every rebuild.
To avoid this, create a free self-signed certificate once:

1. Open **Keychain Access**, then choose
   **Keychain Access > Certificate Assistant > Create a Certificate…**
2. Name it `DiscreteScroll Local`, set Identity Type to **Self Signed Root**
   and Certificate Type to **Code Signing**, then click **Create**.

`build.sh` finds the certificate and signs the app with it.
To use a different name, run `SIGN_IDENTITY="Your Name" ./build.sh`.

After switching to a new signature, re-grant access once:
in **System Settings > Privacy & Security > Accessibility**,
remove DiscreteScroll with **–** and add `/Applications/DiscreteScroll.app` again with **+**.

A self-signed app only runs on your own Mac.
To distribute it, sign it with an Apple Developer ID and notarize it.

## Notes

- Each "line" is 8 pixels for apps that scroll by pixels (Chrome, Safari, TextEdit…).
- Terminals and VS Code scroll a fixed step for each wheel event and ignore the line count,
  so **Lines per Notch** has no visible effect there.
  VS Code has its own `*.mouseWheelScrollSensitivity` settings.

## License

MIT, as in the original project. See [LICENSE](LICENSE).
