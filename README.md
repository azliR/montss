<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Montss icon">
</p>

<h1 align="center">Montss</h1>

<p align="center">
  A tiny native macOS menu bar monitor for CPU, RAM, memory pressure and network speed,<br>
  with a process list that tells you what that <code>bun</code> or <code>node</code> actually is.
</p>

<p align="center">
  <a href="https://github.com/azliR/montss/releases/latest"><img src="https://img.shields.io/github/v/release/azliR/montss?label=download" alt="Latest release"></a>
  <a href="https://github.com/azliR/montss/actions/workflows/ci.yml"><img src="https://github.com/azliR/montss/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-6-orange" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
</p>

<p align="center">
  <img src="docs/screenshot-list.png" width="400" alt="Process list sorted by CPU">
  &nbsp;
  <img src="docs/screenshot-detail.png" width="400" alt="Process detail page">
</p>

## Why

Activity Monitor is a window you have to open. Montss sits in the menu bar as `CPU 42% · RAM 71%` with upload
and download speed stacked next to it, turns yellow or red when memory pressure climbs, and one click shows
what is eating your machine. It is built
for developer machines, where the top of the list is often a dozen processes all called `bun`, `node` or
`python`: Montss shows which project and script each one runs.

## Features

- **Menu bar readout**: CPU, RAM, download and upload speed every 2 seconds, colored by memory pressure
  (yellow, then red at your threshold).
- **Pressure notifications** when memory pressure turns critical, at most once every 10 minutes.
- **Network per process**: which of your apps are downloading or uploading right now, and how fast. macOS does
  not report system processes, so those show `?`.
- **Process list**: top 50 by CPU, memory or network, search by name or PID, force quit (SIGTERM, then SIGKILL if
  it ignores the request).
- **Runtime hints**: `bun`, `node`, `deno`, `python`, `ruby`, `java` and shells show `folder · script`
  under their name, e.g. `api · test setup.ts`.
- **Process details**: click any row for parent (jump to it), children, user, state, start time, full
  command line, executable and working directory, with Reveal in Finder and Copy Command.
- **Runaway detection**: flags processes above a CPU threshold for several minutes (defaults: 90 % for
  5 min), and orphaned ones whose parent is gone.
- **Docker aware**: when the busy process is a VM host (Docker Desktop, OrbStack, Colima/Lima), Montss
  looks up which container is using the CPU and offers to stop it.
- **Zombie count** with their parents, so you know who forgot to reap them.
- **Sleep blockers**: which apps keep the screen on or the Mac awake, why and for how long. Lock the screen
  while an app still keeps it on and Montss warns you with a notification and an alarm.
- **Settings**: thresholds, lock warning and launch at login.

## Light by design

- Native AppKit + SwiftUI, no dependencies, under 2 MB.
- Reads everything through Mach, `sysctl`, `libproc` and, for traffic per process, Apple's private
  `NetworkStatistics` framework. It never shells out to `ps`, `top` or `vm_stat`.
- Near 0 % CPU and about 18 MB of memory while it sits in the menu bar (around 40 MB once the process
  list has been opened). The process list is only sampled while the popover is open.
- Values it cannot read show as `?`, never as a misleading zero.
- No network access, no analytics.

## Install

1. Download `Montss-vX.Y.Z.zip` from the [latest release](https://github.com/azliR/montss/releases/latest)
   and unzip it.
2. Move `Montss.app` to `/Applications`.
3. The app is ad-hoc signed, not notarized, so macOS blocks the first launch. Either:
   - open it once, then go to **System Settings › Privacy & Security** and click **Open Anyway**, or
   - run `xattr -dr com.apple.quarantine /Applications/Montss.app` and open it normally.

Montss lives only in the menu bar (no Dock icon). Quit it from the popover with **Quit Montss** or `⌘Q`.

## Build from source

Requires macOS 14+ and Xcode 16 (Swift 6).

```sh
git clone https://github.com/azliR/montss.git
cd montss
./scripts/build-app.sh      # builds build/Montss.app (ad-hoc signed)
open build/Montss.app
```

Development:

```sh
swift build
swift test
swift format lint -r Sources Tests   # fix with: swift format -i -r Sources Tests
```

`UNIVERSAL=1 ./scripts/build-app.sh` builds an Apple Silicon + Intel binary. The app icon is drawn in
code by `scripts/make-icon.swift`; rerun it after changing the design.

## Project layout

| Path | What |
| --- | --- |
| `Sources/MontssCore` | Samplers and pure logic (no AppKit): system and process sampling, ranking, runaway detection, Docker lookup, process killing. Unit tested. |
| `Sources/Montss` | The AppKit app: status item, popover UI, notifications, settings. |
| `scripts/` | App bundling and icon generation. |

## Releases

Pushing a tag like `v0.2.0` runs the [release workflow](.github/workflows/release.yml): it tests, builds a
universal `Montss.app`, zips it and publishes a GitHub release with a SHA-256 checksum.

```sh
git tag v0.2.0
git push origin v0.2.0
```

## Notes

Montss is not sandboxed on purpose: reading other processes' details and force quitting them need it.
Command line and working directory are only readable for your own processes; others show as
"Not readable".

## License

[MIT](LICENSE)
