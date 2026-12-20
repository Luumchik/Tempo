<div align="center">

<img src="Tempo/Assets.xcassets/AppIcon.appiconset/icon_256x256@2x.png" width="128" alt="Tempo icon">

# Tempo

**A native macOS app that shows where your time really goes, helps you stay focused, and keeps an eye on your Mac's health.**

![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey?logo=apple)
![Swift](https://img.shields.io/badge/Swift-5-orange?logo=swift)
![UI](https://img.shields.io/badge/UI-SwiftUI-blue)
![Languages](https://img.shields.io/badge/languages-10-brightgreen)

English · [Русский](README.ru.md)

</div>

---

## What is Tempo?

Tempo lives in your menu bar and window and quietly records which apps you use and for how long. It turns that into clear charts, helps you hit a daily productivity goal, blocks distracting apps when you need to concentrate, and shows live system stats, including temperatures and fan control. All data stays on your Mac.

<p align="center">
  <img src="docs/overview.png" width="800" alt="Overview">
</p>

<table>
  <tr>
    <td><img src="docs/focus.png" alt="Focus"></td>
    <td><img src="docs/system.png" alt="System"></td>
  </tr>
</table>

## Features

- **Overview.** Today's productive time against your goal, a category donut chart and an hourly timeline.
- **Apps.** Time per app, automatically sorted into categories (Work, Study, Creative, Communication, Browsing, Entertainment, System, Other). Every app is marked productive, neutral or distracting, and you can override any of them.
- **Focus.** Focus sessions of 25, 50, 90 or 120 minutes. While a session runs, apps on your block list can't be opened. You can block always or only during sessions, include everything Tempo considers distracting, and choose to hide or quit the blocked app. Blocked attempts are counted.
- **History.** Browse previous days and see your streak of days when the goal was reached.
- **System.** Live CPU load, top processes, battery (charge, cycles, health), temperature sensors grouped by component, and **fan speed control** through the SMC.
- **Menu bar mini view.** Today's progress, focus status, a one-click 25-minute focus and quick actions without opening the main window.
- **Idle detection.** Time is not counted while you're away, asleep or while the screen is off.
- **10 interface languages.** English, 中文, हिन्दी, Español, Français, العربية, বাংলা, Português, Русский and اردو, with right-to-left layout for Arabic and Urdu. The language follows the system by default.
- **Light, dark and system themes.**
- **Export to CSV** and quick access to the data folder in Finder.

## Requirements

- macOS 14 (Sonoma) or newer
- Xcode 15 or newer to build from source

## Build and run

```bash
git clone https://github.com/Luumchik/Tempo.git
cd Tempo
open Tempo.xcodeproj
```

Select the **Tempo** scheme and press **⌘R**. The project has no external dependencies, so there is nothing to install.

> The project is configured with ad-hoc signing (`CODE_SIGN_IDENTITY = "-"`) and the placeholder bundle ID `com.example.Tempo`. If you want to distribute your own build, change the bundle ID and signing team under *Signing & Capabilities*.

## Privacy

- Everything is stored locally in a single JSON file in `~/Library/Application Support`. Use **Settings → Show in Finder** to open it.
- Tempo has no network code, no analytics and no accounts.
- Only app names and usage durations are recorded. There are no screenshots, no keystrokes and no window contents.

## Fan control and administrator rights

Reading temperatures and fan speeds works without special rights. Changing fan speed writes to the SMC and requires root, so Tempo asks for your administrator password once and starts a small helper, which is the same executable launched with `--fan-daemon`.

The helper:

- applies only the speeds Tempo sends it;
- returns fans to automatic mode when the app quits or if the app stops responding;
- has a built-in safety limit and falls back to automatic mode when temperatures get too high.

Fan control is optional. If you never use it, Tempo never asks for elevated rights. Use it at your own risk and don't push fans below what your Mac needs.

## Project structure

```
Tempo/
├── TempoApp.swift      App entry point, window and menu bar item, --fan-daemon launcher
├── Model.swift         Categories, productivity types, default app mapping
├── Tracker.swift       Usage tracking, storage, focus sessions, app blocking, CSV export
├── Focus.swift         Focus tab UI
├── System.swift        CPU, processes, battery and temperature monitoring
├── Fan.swift           SMC access, root helper, fan control UI
├── Views.swift         Main window, sidebar, overview, apps, history, settings, menu bar view
├── Theme.swift         Colors and shared styling
├── Lang.swift          Language selection and the tr() helper
├── Translations.swift  Translation tables for all languages
└── Assets.xcassets     App icon
```

## Localization

Russian is the source language: strings in code are Russian, wrapped in `tr("…")`. Other languages live in `Translations.swift` as `[language: [Russian string: translation]]`. If a translation is missing, Tempo falls back to English and then to the Russian original.

To add a language:

1. Add an entry to `Lang.all` in `Lang.swift`.
2. Add a dictionary for its code in `Translations.swift`.

## Author

Made by [@Luumchik](https://github.com/Luumchik).
