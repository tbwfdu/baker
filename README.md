# Baker

A native macOS 26 app for creating, managing and running [Tart](https://tart.run) virtual machines, built with SwiftUI and Liquid Glass.

Baker is a front end for the `tart` CLI: every action maps to a tart command, so VMs created in Baker work with `tart` in the terminal and vice versa. Registries (pull/push/login) are intentionally out of scope; Baker builds VMs locally from IPSW restore images and Linux ISOs.

## Screenshots

![Baker main window with Tart found](docs/images/main-window.png)

| | |
|---|---|
| ![New Virtual Machine sheet](docs/images/new-vm-sheet.png) | ![Baker Settings](docs/images/settings.png) |
| Create a macOS VM from an IPSW restore image | Settings: the Tart command line tool is found automatically |

## Requirements

- macOS 26 or later on Apple silicon
- Xcode 26 or later
- Tart: `brew install cirruslabs/cli/tart`
- XcodeGen (to generate the project): `brew install xcodegen`

## Build

```sh
xcodegen generate
open Baker.xcodeproj
```

Or from the command line:

```sh
xcodegen generate
xcodebuild -project Baker.xcodeproj -scheme Baker -configuration Release -derivedDataPath build build
open build/Build/Products/Release/Baker.app
```

## Release build (signed and notarised)

`scripts/build-app.sh` builds Baker.app in Release, signs it with a Developer ID Application identity and the hardened runtime, notarises it and staples the ticket. It writes `build/Baker-<version>.zip`.

```sh
SIGN_ID="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE=your-notarytool-profile \
scripts/build-app.sh
```

Without `SIGN_ID` it makes an ad hoc signed build for local testing only. Create the notary profile once with `xcrun notarytool store-credentials`. Run it in a Terminal on the Mac itself, as signing needs the login keychain.

## Features

| Area | What Baker does | tart command |
| --- | --- | --- |
| Create macOS VM | From a local `.ipsw` or the latest supported image | `tart create <name> --from-ipsw <path or latest>` |
| Create Linux VM | Empty disk plus installer ISO attached read-only | `tart create <name> --linux`, then `tart run --disk=<iso>:ro` |
| Resources | CPU, memory, display, auto-fit, disk growth | `tart set` |
| Run | Window, Screen Sharing, VZ VNC or headless; recovery mode | `tart run` |
| Networking | Shared NAT, bridged (pick host interface), Softnet, host-only | `--net-bridged`, `--net-softnet`, `--net-host` |
| Sharing | Folders (read-only, custom mount tags), extra disks/ISOs, Rosetta for Linux | `--dir`, `--disk`, `--rosetta` |
| Devices | Clipboard, audio, nested virtualization, suspendable, system key capture | `--no-clipboard`, `--no-audio`, `--nested`, `--suspendable`, `--capture-system-keys` |
| Lifecycle | Stop, force stop, suspend, clone, rename, delete | `tart stop`, `suspend`, `clone`, `rename`, `delete` |
| Network info | IP lookup, copy IP, open Screen Sharing | `tart ip` |

Long operations (create, clone) run as **activities** with live output, a progress bar when tart reports a percentage, and cancellation.

### Linux installation flow

1. New VM, Linux, choose an **arm64** ISO, leave "Boot the installer when ready" on.
2. Install the OS in the VM window, then shut the guest down.
3. Click **Detach Installer** on the banner. The next start boots from disk.

### Where things are stored

- VMs: tart's home (`~/.tart` or `TART_HOME`, configurable in Settings).
- Baker's per-VM run options (tart does not persist `tart run` flags): `~/Library/Application Support/Baker/run-options.json`.

## Project layout

```
Baker/
  BakerApp.swift            App entry, commands, Settings scene
  Models/                   VirtualMachine, RunOptions (+ store), Activity, RunSession
  Services/                 ProcessHandle (streaming Process), TartCLI, VMStore
  Views/                    Sidebar, detail cards, create/edit sheets, activity, settings
  Assets.xcassets/AppIcon   Generated app icon
scripts/make-icon.swift     Regenerates the app icon PNGs
project.yml                 XcodeGen spec
```

## Notes

- Baker is not sandboxed because it launches the `tart` binary.
- VMs started by Baker keep running if Baker quits; Baker picks their state back up from `tart list` on relaunch.
- VM state is polled with `tart list`; resources are read from each VM's `config.json` (avoids `tart get`, which bumps the last-accessed time).

## License

Released under the [MIT License](LICENSE). Use is also subject to the Omnissa Flings License Agreement.
