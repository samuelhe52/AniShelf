# 043.003 — Lab in a Mac VM

## Context

Agents checking the Mac UI on the host compete with Samuel for the screen.

## Decision

`make run-mac-vm` does what `make run-mac-lab` does, in a running Tart VM: it builds Lab on the
host, takes a fresh read-only snapshot of the live library, and copies both into the VM.
`FIXTURE=800` opens the generated library instead, for checks that need repeatable data. Lab
honours `-library-fixture` by taking the fixture launch path.

| Choice | Reason |
| --- | --- |
| Lab, not the normal Debug app. | The Debug app's iCloud and push entitlements need a provisioning profile that lists the machine. Signed without them, a build that starts sync crashes in `CKContainer`. Lab has neither the entitlements nor sync. |
| Live library by default. | Synthetic data misses real-world cases, the reason Lab exists. An earlier draft allowed only fixtures. |
| Drop preference keys containing `Sync`, on the host too. | They hold iCloud account identifiers, and Lab ignores them. |
| Copy the archive whole, then unpack it. | `tart exec` failed with "Transport became inactive" whenever `tar` unpacked directly from its standard input. |
| One agent at a time. | Each run replaces the previous Lab, and macOS allows two running Mac VMs per host. |

A new VM needs the TMDb key entered once in Lab's own setup screen. An item added with the
`security` tool belongs to that tool, so macOS prompts for the keychain password when Lab reads it.

iCloud sync, push, widgets and performance still need the host or a device.

## Evidence (2026-12-29)

On `macvm` (macOS 27.3), Lab opened the live copy with posters, and the 800-entry fixture
library. The key survived a VM restart and new copies of the app without a prompt.
