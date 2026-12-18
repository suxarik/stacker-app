# Development

## Requirements

- macOS 14+ (developed on macOS 27), Xcode 16+ / Swift 6 toolchain.
- Accessibility and Screen Recording permission for the binary you run (your terminal or editor when using `swift run`).

## Layout

```
Package.swift
Sources/
  StackerCore/            Pure logic, unit-tested, no AppKit
    GroupTree.swift         nestable groups, assignment, moves, repair
    GroupStore.swift        observable store + JSON persistence
    ChangeTracker.swift     fingerprint diffing (with bit tolerance, mass-change guard)
    ChangeRateLimiter.swift mutes apps that change too often
    ItemKey.swift           (owner bundle id, title)
  Stacker/                The app
    App/                    main.swift (debug CLI), AppController (the brain), AppModel
    MenuBar/                MenuBarScanner (Accessibility), MenuBarCapture (ScreenCaptureKit),
                            IconProcessing, ItemInteraction, MenuBarVisibility (System Settings switches),
                            StatusItemsManager (the group icons)
    UI/                     DrawerView/Presenter, SettingsView, HelpView
    Support/                Permissions
Tests/StackerCoreTests/
Scripts/                  build_app.sh, make_icon.swift, make_marketing.swift
docs/                     documentation and images
```

## Build, test, run

```sh
swift build                  # debug build
swift test                   # unit tests (StackerCore)
Scripts/build_app.sh         # release build -> build/Stacker.app (ad-hoc signed)
SIGN_IDENTITY="Developer ID Application: …" Scripts/build_app.sh   # real identity
UNIVERSAL=1 Scripts/build_app.sh                                   # arm64 + x86_64
```

The ad-hoc signature carries the designated requirement `identifier "app.stacker.Stacker"` so Screen Recording and
Accessibility grants survive rebuilds.

## Debug helpers

```sh
.build/debug/Stacker --dump-items            # list menu bar items found through Accessibility
.build/debug/Stacker --dump-icons <dir>      # also capture them and write raw + processed PNGs
```

Environment variables (all off by default):

| Variable | Effect |
|---|---|
| `STACKER_GROUPS_FILE=<path>` | Use another groups file – never test against your real one. |
| `STACKER_ALLOW_MULTIPLE=1` | Skip the single-instance guard. |
| `STACKER_DEBUG_FLASH=1` | After 25 s, pretend the first grouped app changed (to see the inset). |

A safe manual test loop:

```sh
echo '{"muted":[],"tree":{"groups":[{"id":"AAAAAAAA-0000-4000-8000-000000000001","name":"Test","symbol":"bolt.fill","members":[{"item":{"_0":{"owner":"com.example.app","title":""}}}]}]}}' > /tmp/test-groups.json
STACKER_GROUPS_FILE=/tmp/test-groups.json STACKER_ALLOW_MULTIPLE=1 .build/debug/Stacker
```

Quit with `kill -TERM <pid>` (not `-9`) so Stacker restores the icons it switched off.

## Regenerating the images

`Scripts/make_marketing.swift docs/images` renders `header.png` and `social-card.png` from code (no screenshots, so
nothing personal ends up in them). The settings screenshots are window captures of the running app.

## Conventions

- Commit with `suxarik <suxarik@gmail.com>`; one concern per commit; `feature/*` → `develop` → `main`.
- Keep pure logic in `StackerCore` with tests; anything AppKit/Accessibility stays in `Stacker`.
