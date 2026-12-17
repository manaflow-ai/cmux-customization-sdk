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

Requires macOS 14 or later to run, and Swift 6.2 (Xcode 26) or later to build.

## Quick start

```swift
// Package.swift
dependencies: [.package(url: "https://github.com/manaflow-ai/cmux-customization-sdk.git", revision: "<sha cmux prints>")],
targets: [.executableTarget(name: "Counter",
    dependencies: [.product(name: "CmuxRemoteLayerKit", package: "cmux-customization-sdk")])]
```

```swift
// main.swift
import AppKit
import CmuxRemoteLayerKit
import SwiftUI

MainActor.assumeIsolated {
    _ = RemoteLayerApplication.shared
    let view = NSHostingView(rootView: ContentView())
    view.sizingOptions = []
    RemoteLayerHelper(name: "Counter", view: view).run()
}
```

Sign it (`codesign --force --sign - --options runtime Counter.app`), then `cmux helper check Counter.app` and
`cmux helper open Counter.app`. The person approves each new helper on a card in cmux. Agents: cmux ships the
full steps as its `cmux-native-pane` skill.

## Which version to use

Ask the cmux you run: `cmux --version` will print a `pane-sdk <version> <revision>` line (planned, not shipped yet); pin that
revision. Until then, cmux's `cmux-native-pane` skill builds against the SDK of the commit the running app was built from. Rules:

- SDK major version = protocol version (`remoteLayerProtocolVersion`). SDK `1.x.y` speaks protocol 1.
- cmux ends a helper whose protocol version differs from its own. Within one protocol version any SDK works with
  any cmux: unknown messages are skipped and unknown keys ignored, on both sides.
- Minor: new optional messages, fields or API. Patch: fixes. A change that breaks an old peer is a new major.

| Protocol | SDK tags | cmux |
| --- | --- | --- |
| 1 | `1.x.y` | from the first cmux NEXT with any-content panes |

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

`swift build`, `swift test`. CI runs both on every pull request plus the protocol conformance tests
(`.github/workflows/ci.yml`). Releases: see `RELEASING.md`. Security reports: see `SECURITY.md`.

Status: extracted from cmux while its pull request for any-content panes is in review. No version is tagged yet;
the first tag will match the tree cmux ships.

## License

GPL-3.0-or-later, as in [cmux](https://github.com/manaflow-ai/cmux), which this code was extracted from with its
history. See `LICENSE`. A helper that links this SDK is a combined work under that license.
