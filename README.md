# Barvane

**English** | [繁體中文](README.zh-TW.md)

Barvane is a menu bar manager for macOS 27. It sorts app and system icons into three groups: always shown in the menu bar, collected in a bar below the Barvane icon, or always hidden.

[How it works](docs/HOW_IT_WORKS.md) | [Changelog](CHANGELOG.md) | [Issues](https://github.com/jackie30O7/Barvane/issues)

> This project is written and maintained with [Claude Code](https://claude.com/claude-code). See [AI_DISCLOSURE.md](AI_DISCLOSURE.md).

## Features

- Drag apps between the three groups in the settings window
- Hide macOS's own icons as well, such as Wi-Fi, Battery, Bluetooth, Sound and Spotlight
- Show the bar's icons in the menu bar while an external display is connected (optional)
- Show a hidden icon while the Mac runs on battery or while a chosen app is open (optional)
- Open an icon's menu from the bar
- Type to search the bar, and press Return to open the result
- Barvane's own icon stays next to Control Center, so macOS does not fold it away
- Optional global keyboard shortcut
- Localized in 20 languages, following the macOS language

Barvane makes no network requests and does not record the screen. Opening at login and hiding new apps are off by default.

## Requirements

- macOS 27.0 or later
- A Mac with Apple silicon

Barvane has been tested on one Apple silicon Mac.

## Installation

1. Download `Barvane.dmg` from the [latest release](https://github.com/jackie30O7/Barvane/releases/latest).
2. Open the disk image and drag Barvane to Applications.
3. Open Barvane. macOS blocks the first launch because the app is signed with a self-signed certificate and is not notarized. To allow it, go to **System Settings > Privacy & Security** and click **Open Anyway**.

Barvane must stay in `/Applications` or one of its subfolders. It does not check for updates; new versions are listed on the [releases page](https://github.com/jackie30O7/Barvane/releases).

### Permissions

Barvane asks for both on first launch.

| Permission | Purpose |
|---|---|
| Accessibility | Find menu bar icons and open their menus |
| Access to `group.com.apple.controlcenter.plist` | Change the switches in **System Settings > Menu Bar > Allow in the Menu Bar**. The file is already selected; click **Allow**. |

## Usage

- Click the Barvane icon to show the bar.
- Right-click the icon and choose **Settings…** to sort apps into groups.
- Quit Barvane to bring every hidden icon back.

## Limitations

- All icons of an app are hidden together.
- The clock and Control Center cannot be hidden; macOS has no switch for them.
- Opening a hidden system icon shows it in the menu bar until its menu closes.
- Barvane relies on undocumented macOS settings. A macOS update may change them; Barvane then stops hiding icons.
- After a crash, hidden icons stay hidden until Barvane is opened again or they are switched on in **System Settings > Menu Bar**.

## Building from source

Requires the Xcode Command Line Tools.

```bash
git clone https://github.com/jackie30O7/Barvane.git
cd Barvane
BARVANE_INSTALL_DIR=/Applications bash build.sh --install
```

The build script signs with a certificate named "Local Code Signing" if your keychain has one, and ad hoc otherwise. After rebuilding an ad hoc signed copy, macOS may ask for the permissions again.

```bash
swift run BarvaneTests      # run the tests
scripts/check-strings.sh    # check that every text is translated
```

See [How it works](docs/HOW_IT_WORKS.md) and [Reliability](docs/RELIABILITY.md).

## License

Released under the [MIT License](LICENSE), without warranty of any kind. Barvane is based on [CapyBar](https://github.com/stepn1k/CapyBar) by stepn1k; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Barvane is not affiliated with Apple Inc. or Anthropic. macOS is a trademark of Apple Inc.
