# Pulso

A private iPhone app for reading your own WHOOP strap over Bluetooth. Data is stored on the device, with no account or server of ours. Optional features such as the AI Coach send data out only when you set them up.

Pulso is a fork of [NOOP](https://github.com/ryanbr/noop). Internal names (`NOOPiOS`, `Strand`) are unchanged.

## Layout

| Path | Contents |
|---|---|
| `Strand/` | App code shared by iOS and macOS |
| `StrandiOS/`, `StrandiOSShared/`, `StrandiOSWidgets/` | iOS app shell and widgets |
| `Packages/` | Protocol, storage, analytics, import and design packages |
| `StrandTests/` | App tests (run on macOS) |
| `android/app/src/test/resources/` | JSON fixtures the Swift tests read |
| `project.yml` | XcodeGen definition of `Strand.xcodeproj` |

## Build

Needs a Mac with Xcode (iOS 26 SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
xcodegen generate
open Strand.xcodeproj   # scheme: NOOPiOS
```

To use your own bundle ID, copy `Config/BundleIdSecrets.example.xcconfig` to `Config/BundleIdSecrets.xcconfig` and edit it.

Package tests: `swift test` inside `Packages/<name>`.

## Release

A push to `main` that changes the app uploads a build to TestFlight (`.github/workflows/testflight.yml`). The required secrets are listed at the top of that file.

## Credits

- [`ryanbr/noop`](https://github.com/ryanbr/noop), the project this is forked from
- `johnmiddleton12/my-whoop`, the WHOOP 4.0 BLE protocol
- `b-nnett/goose`, the WHOOP 5.0 / MG protocol documentation
- [GRDB.swift](https://github.com/groue/GRDB.swift), [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) and the other Swift packages listed in `project.yml`

## Disclaimer

Unofficial and not affiliated with or endorsed by WHOOP, Inc. Not a medical device: all metrics are approximations and are not medical advice.
