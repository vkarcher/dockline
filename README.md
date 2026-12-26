<p align="center">
  <img src="docs/hero.svg" width="100%" alt="Dockline, widgets on both sides of the macOS Dock: a weather widget on its left, a batteries widget on its right with its drawer open.">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-27%2B-111111?logo=apple&logoColor=white" alt="macOS 27 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/interface-French-4C8DFF" alt="Interface in French">
  <img src="https://img.shields.io/badge/status-early%20development-E8A400" alt="Early development">
  <img src="https://img.shields.io/badge/license-MIT-30D158" alt="MIT license">
</p>

<p align="center">
  <a href="#the-widgets">Widgets</a> ·
  <a href="#dockline-and-omnivolt">Dockline and OmniVolt</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="#permissions">Permissions</a> ·
  <a href="#use-the-widgets-in-your-app">Package</a>
</p>

Dockline puts widgets in the empty space at both ends of the macOS Dock. They follow its size, come and go with it, and each one opens a drawer above it.

## The widgets

![The five widgets in a row: weather, metrics, calendar, batteries and music.](docs/widgets.png)

| Widget | Beside the Dock | In its drawer |
| --- | --- | --- |
| **Weather** | The temperature and the next hours | Now, hour by hour, the week |
| **Metrics** | Processor, memory or disk | Graphs, history, the apps that use the most |
| **Calendar** | The next event, with a countdown | The day's summary, the month, a button to join a call |
| **Batteries** | The Mac and the devices around it | Every device, each AirPod and the case |
| **Music** | The current track and its controls, for Music and Spotify | The queue, playlists, artists, search |

Each widget has a compact and a full form, and sits on the side you choose.

![Four drawers with sample data: weather, metrics, calendar and batteries.](docs/drawers.png)

## Dockline and OmniVolt

[OmniVolt](https://github.com/vkarcher/omnivolt) is a menu bar app that shows the battery of every device you own. Dockline's **Batteries** widget reads them with the same code: a Swift package named `BatterySources`, which lives in OmniVolt's repository.

```mermaid
flowchart LR
  readers["<b>BatterySources</b><br>package in OmniVolt's repository"]
  readers --> omnivolt["<b>OmniVolt</b><br>app in the menu bar"]
  readers --> kit["<b>DocklineKit</b><br>package in Dockline's repository"]
  kit --> dockline["<b>Dockline</b><br>app beside the Dock"]
```

- **You do not need both.** Dockline downloads the package when it is built and never looks for the OmniVolt app.
- **Batteries only, in the menu bar, with detailed notifications?** Take OmniVolt.
- **Batteries next to the weather, the calendar and the music, by the Dock?** Take Dockline.
- **Both at once** works too: they share code, not settings, so a device renamed in one keeps its name in the other.

A reader fixed or added in OmniVolt reaches Dockline when the version in [`Package.swift`](Package.swift) is raised.

## Status

Dockline is in early development. The widgets are used every day inside a private app of mine, which they come from. The standalone app builds and passes its checks, but it has not been used beside a real Dock yet. There is no download for now.

## Build from source

You need macOS 27, Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). Signing uses the team set in `project.yml`: change `DEVELOPMENT_TEAM` to yours first.

```sh
scripts/install.sh   # Release build, installed in /Applications
```

Dockline has no icon in the Dock or the menu bar. Open it again, or right-click a widget, to reach its settings.

`NOTARY_PROFILE=<profile> scripts/package_release.sh` builds a notarized disk image. Its Developer ID team is set at the top of the script.

## Permissions

A button opens the right list of System Settings, and a card stays beside its window and says what to turn on, until the access is given.

| Permission | Why | Without it |
| --- | --- | --- |
| **Accessibility** | Find the Dock and follow its size | No widget at all |
| **Calendars** | Next event, summary, month | The calendar widget says what is missing |
| **Automation, Media & Apple Music** | Control the player, read the playlists | The music widget says what is missing |
| **Location** | Weather where you are | Choose a city instead |
| **Notifications** | Alerts on batteries and metrics | No alert |

What leaves your Mac:

- the position, rounded to about ten kilometres, and the city names you search, to [Open-Meteo](https://open-meteo.com);
- the title, artist, album and length of the current track, to [LRCLIB](https://lrclib.net), only if you turn the lyrics on.

Some readings go through private macOS interfaces, so Dockline cannot be on the Mac App Store and a macOS update could break one of them. It never asks you to disable System Integrity Protection.

## Use the widgets in your app

```swift
.package(url: "https://github.com/vkarcher/dockline.git", exact: "0.2.9")   // product: DocklineKit
```

The library holds:

- `DockWidgets(monitor:historyFolder:)`, with `start()`, `stop()`, `hasBatteries`, `openSettings` and an optional `openCleaner`;
- `ActivityView(widgets:isVisible:)`, a large activity monitor for a window of yours, which `openActivity` shows from the metrics drawer, and `ActivityOverview`, its summary in five tiles;
- `HostedWidget`, for a widget your app draws itself, through `widgets.vpn`;
- `DockWidgetsSections`, `BatteryAlertsSection` and `BatteryDevicesSection`, the settings to place in a form, or `DockWidgetsStage` and `BatteryDevicesTable` to set them on a picture of the Dock and in a table;
- `Monitor`, which samples the Mac once for the widgets and for the app around them;
- `PrivacySettings.open()` and `PermissionGuide`, the card beside System Settings; `widgets.request(_:)` asks for one access of the widgets.

Texts are looked up in the catalogue of the app that carries the widgets, and permissions use its name. Run one such app at a time: two would draw their widgets at the same place.

<details>
<summary>Development</summary>

```sh
xcodegen generate
xcodebuild build -project Dockline.xcodeproj -scheme Dockline -configuration Debug -derivedDataPath build -allowProvisioningUpdates
build/Build/Products/Debug/Dockline.app/Contents/MacOS/Dockline --self-check
```

Debug builds also take `--render-dock <folder>`, `--render-media <folder>` and `--render-settings <folder>`, which write the views as images without opening a window, and `--bench-dock <seconds>`, which prints what the widgets cost.

After a change to a displayed text, bring the catalogue up to date:

```sh
xcrun xcstringstool sync DocklineApp/Localizable.xcstrings --stringsdata $(find build/Build/Intermediates.noindex/Dockline.build/Debug -name "*.stringsdata")
```

The design decisions are in [`docs/DESIGN.md`](docs/DESIGN.md).

</details>

## Credits and license

Dockline is inspired by docktor, whose look and motion it follows closely. It is written from scratch, shares none of its code and is not affiliated with it. Weather data by [Open-Meteo](https://open-meteo.com), lyrics by [LRCLIB](https://lrclib.net). The card beside System Settings takes its idea from [PermissionFlow](https://github.com/jaywcjlove/PermissionFlow).

By the same author: [OmniVolt](https://github.com/vkarcher/omnivolt), every battery in the menu bar, and [Cue](https://github.com/vkarcher/cue), steady Wi-Fi for GeForce NOW.

Dockline is released under the MIT license. See [LICENSE](LICENSE).
