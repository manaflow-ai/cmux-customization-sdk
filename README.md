# cmux customization SDK

Show a native macOS view (SwiftUI or AppKit) from your own app, live, in a cmux pane. Your app (a helper) runs as
its own process, draws into a layer cmux shows in a tab, and gets the person's clicks, keys, scrolls, gestures,
drops and VoiceOver in that tab. If it crashes or hangs, only its pane says so.

## What is here

| Path | What |
| --- | --- |
| `Sources/CmuxRemoteLayerKit` | The helper SDK: `RemoteLayerHelper` hosts an `NSView`. Link this. |
| `Sources/CmuxRemoteLayerWire` | The wire protocol: messages, framing, resize fences. cmux links this too. |
| `Sources/RemoteLayerSample` | A sample helper (`cmux-remote-layer-sample`) with every kind of input. |
| `PROTOCOL.md` | The protocol, the pane's states, limits, and how to write a helper in another language. |
| `CMUX_SOURCE` | The cmux commit this code is a copy of. |

Requires macOS 14 or later to run, and Swift 6.2 (Xcode 26) or later to build.

## Quick start

`Package.swift` (the revision: see [Which version to use](#which-version-to-use)):

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Counter",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/manaflow-ai/cmux-customization-sdk.git", revision: "<commit SHA>"),
    ],
    targets: [
        .executableTarget(name: "Counter", dependencies: [
            .product(name: "CmuxRemoteLayerKit", package: "cmux-customization-sdk"),
        ]),
    ]
)
```

`Sources/Counter/main.swift`:

```swift
// main.swift
import AppKit
import CmuxRemoteLayerKit
import SwiftUI

struct ContentView: View {
    @State private var count = 0

    var body: some View {
        Button("Clicked \(count) times") { count += 1 }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

MainActor.assumeIsolated {
    _ = RemoteLayerApplication.shared
    let view = NSHostingView(rootView: ContentView())
    view.sizingOptions = []
    RemoteLayerHelper(name: "Counter", view: view).run()
}
```

Put the built executable in a `Counter.app` bundle and sign it (`codesign --force --sign - --options runtime Counter.app`), then `cmux helper check Counter.app` and
`cmux helper open Counter.app`. The person approves each new helper on a card in cmux. Agents: cmux ships the
full steps as its `cmux-native-pane` skill.

## Which version to use

Pin the newest commit of `main`. There are no tags yet.

```sh
git ls-remote https://github.com/manaflow-ai/cmux-customization-sdk refs/heads/main
```

This code is developed in cmux and copied here when it changes there ([Development](#development)).
[`CMUX_SOURCE`](CMUX_SOURCE) names the cmux commit it is, and each sync commit's message lists what changed.

You do not need the exact SDK your cmux was built with, only a protocol version your cmux speaks:

| Your helper uses | Protocol | Works with |
| --- | --- | --- |
| `RemoteLayerHelper(name:view:)`: one pane at a time | 1 | any cmux with any-content panes |
| `RemoteLayerHelper(name:makeSurface:)`: many panes in one process | 2 | cmux built from [`249d6ca281`](https://github.com/manaflow-ai/cmux/commit/249d6ca28151b282cd6069bd37e39aa6683c7e8c) (2026-12-21) or later |

- Within a protocol version, unknown messages are skipped and unknown keys ignored, on both sides. A feature your cmux
  does not have yet does nothing there.
- cmux ends a helper that speaks a version it does not know; the pane says which version each side has.
- In a cmux terminal, `cmux --version` prints an `app <commit>` line: the cmux commit your app was built from. For the
  SDK of exactly that commit, take `Packages/Shared/CmuxRemoteLayerKit` from cmux at it, as cmux's `cmux-native-pane`
  skill does.

When releases are tagged, the major version will be the protocol version (`remoteLayerProtocolVersion`, now 2), a
minor one adds optional messages, fields or API, and a patch fixes.

## Platform notes you should know before shipping a helper

The SDK uses AppKit and QuartzCore calls Apple does not document, as browsers do to show content drawn in another
process. Each is looked up at run time and skipped when missing. A helper built with it is fine for Developer ID
and ad hoc signing; it is not suitable for the Mac App Store. The exact list:

- `-[CALayer context]`, `-[CAContext contextId]`, `-[CAContext createFencePort]`, `-[CAContext setFencePort:]`,
  `-[CAContext invalidateFences]` (`Sources/CmuxRemoteLayerWire/RemoteLayerCoreAnimationContext.swift`)
- `-[NSWindow _startLiveResize]`, `-[NSWindow _endLiveResize]` (`Sources/CmuxRemoteLayerKit/RemoteLayerWindow.swift`)
- `NSEvent`'s `_window` instance variable, set through key-value coding (`.../RemoteLayerInput.swift`)
- `_lastDragDestinationOperation`, answered on the SDK's dragging info (`.../RemoteLayerAccessibility.swift`)
- `bootstrap_check_in` / `bootstrap_look_up` reached through `dlsym` (`Sources/CmuxRemoteLayerWire/RemoteLayerFences.swift`);
  the App Sandbox denies the Mach service name these use, so a sandboxed helper gets no resize fences.

## Development

**Change the code in [cmux](https://github.com/manaflow-ai/cmux), not here.** `Sources`, `Tests`, `Package.swift`,
`PROTOCOL.md` and every other file not listed below are copies of `Packages/Shared/CmuxRemoteLayerKit` on the branch
`CMUX_SOURCE` names. CI refuses a pull request that changes them here, and the sync stops rather than overwrite such a
change. This repository's own files are `README.md`, `LICENSE`, `SECURITY.md`, `RELEASING.md`, `CMUX_SOURCE`, `.github`
and `scripts`; pull requests to those are welcome.

`.github/workflows/sync.yml` looks for a cmux change every ten minutes, builds and tests it, and then moves `main` to it.
`.github/workflows/drift.yml` checks once a day that this worked. If either fails, it opens an issue here.

`swift build`, `swift test`. CI runs both on every pull request, builds the quick start above, and checks the copied
files against cmux (`.github/workflows/ci.yml`). Releases and a failing sync: see `RELEASING.md`. Security reports: see
`SECURITY.md`.

## License

GPL-3.0-or-later, as in [cmux](https://github.com/manaflow-ai/cmux), which this code was extracted from with its
history. See `LICENSE`. A helper that links this SDK is a combined work under that license.
