# 054.020 — Repairing a missing Mac widget registration

## Context

After a [local Release export](../020-native-macos/009-local-production-export.md) replaced the installed app, `chronod` queued an addition followed by a removal for the same extension and purged its descriptors. Notification Center retained the iPhone descriptors but lost the native Mac ones. `pluginkit` still listed the installed extension. `chronod` accepted 24 From Your Shelf entries, but Notification Center rejected the archive seven milliseconds later with `Widget extension could not be looked up`.

Unlike the [Debug collision](018-mac-debug-registration.md), this reproduced on macOS 27 with just one registered copy. Forcing Launch Services to register the unchanged, healthy app again was enough to lose the native descriptor. A second registration while it was missing restored it. No build, install or change of widget settings was needed. This doesn't establish what happens on a Mac App Store update.

## Decision

Run `make repair-mac-widgets` after replacement if the widget stays blank. Don't force registration at the end of `release-testing-mac`: it runs before installation and can break working widgets. The repair reads `chronod`'s descriptor database read-only, distinguishes native keys from mirrored ones, and runs `lsregister -f` on the installed app only when its native descriptor is missing. It waits for the descriptor to return. This depends on a private macOS database format and belongs in local tooling, not AniShelf.

## Evidence

During a controlled repeat, Notification Center assigned a placeholder, then a live view to the same small widget less than a second later after the guarded repair. Running the target again preserved the PlugInKit registration UUID.
