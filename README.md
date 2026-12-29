# Barvane

**English** | [繁體中文](README.zh-TW.md)

Barvane is a menu bar manager for macOS 27. It sorts app and system icons into three groups: always shown in the menu bar, collected in a bar below the Barvane icon, or always hidden.

[How it works](docs/HOW_IT_WORKS.md) | [Changelog](CHANGELOG.md) | [Issues](https://github.com/jackie30O7/Barvane/issues)

> This project is written and maintained with [Claude Code](https://claude.com/claude-code). See [AI_DISCLOSURE.md](AI_DISCLOSURE.md).

## Features

- Drag apps between the three groups in the settings window
- Hide macOS's own icons as well, such as Wi-Fi, Battery, Bluetooth, Sound and Spotlight
- Show the bar's icons in the menu bar while an external display is connected (optional)
- Show a hidden icon on battery power, once the battery is low, or while a chosen app is open (optional)
- Open an icon's menu from the bar
- Type to search the bar, and press Return to open the result; optionally the search also finds always hidden icons
- Press ⌘1 to ⌘9 to open one of the first nine icons in the bar; hold ⌘ to see the numbers
- Choose which group the icons of newly installed apps go to
- Barvane's own icon stays next to Control Center, so macOS does not fold it away
- Save arrangements as profiles and switch between them, by hand or automatically: when a display or the power adapter is connected or removed, or while a chosen app is open
- Choose the size of the icons in the bar, and show app names under them (optional)
- Hide the icons again 30 seconds after **Show All Icons** (optional)
- Open the bar by resting the pointer on the Barvane icon (optional)
- Choose another look for the Barvane icon, or use your own image
- Export and import all settings as a file
- Control Barvane from Shortcuts, scripts and launchers with `barvane://` links
- Optional global keyboard shortcuts to open the bar and to show or hide all icons
- Localized in 20 languages, following the macOS language

Barvane does not record the screen. It connects to the network only to look for and download new versions from GitHub: when you click **Check for Updates…**, or once a day if you turn that on. Opening at login and hiding new apps are off by default.

## Requirements

- macOS 27.0 or later
- A Mac with Apple silicon

Barvane has been tested on one Apple silicon Mac.

## Installation

With [Homebrew](https://brew.sh):

```bash
brew install --cask jackie30O7/tap/barvane
```

Or without Homebrew:

1. Download `Barvane.dmg` from the [latest release](https://github.com/jackie30O7/Barvane/releases/latest).
2. Open the disk image and drag Barvane to Applications.

With either method, macOS blocks the first launch because the app is signed with a self-signed certificate and is not notarized. Open Barvane once, then go to **System Settings > Privacy & Security** and click **Open Anyway**.

Barvane must stay in `/Applications` or one of its subfolders. Right-click the Barvane icon and choose **Check for Updates…** to install a new version; it is accepted only if it is signed with the same certificate as your copy. New versions are also on the [releases page](https://github.com/jackie30O7/Barvane/releases).

To remove a copy installed with Homebrew, run `brew uninstall --cask barvane`; add `--zap` to remove its settings too. Every hidden icon comes back first.

### Permissions

A window lists them on first launch and asks for each in turn. Open it again from the menu of the Barvane icon: **Permissions…**.

| Permission | Purpose |
|---|---|
| Accessibility | Find menu bar icons and open their menus |
| Access to `group.com.apple.controlcenter.plist` | Change the switches in **System Settings > Menu Bar > Allow in the Menu Bar**. The file is already selected; click **Allow**. |

## Usage

- Click the Barvane icon to show the bar.
- Right-click the icon and choose **Settings…** to sort apps into groups.
- Option-click the icon to show all icons, or hide them again.
- Quit Barvane to bring every hidden icon back.

### Links

In the Shortcuts app, use the **Open URLs** action. In a script, use `open "barvane://show"`.

| Link | Action |
|---|---|
| `barvane://show` | Open the bar |
| `barvane://toggle` | Open or close the bar |
| `barvane://show-all` | Show every icon for now |
| `barvane://hide-again` | Hide the icons again |
| `barvane://settings` | Open the settings window |
| `barvane://permissions`, `barvane://updates`, `barvane://about` | Open that window |
| `barvane://profile?name=Work` | Switch to the profile named "Work" |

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
