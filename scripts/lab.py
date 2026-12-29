#!/usr/bin/env python3
"""Opens AniShelf Lab on a fresh copy of the live Mac library, here or in a Tart VM, or
exports the live preferences (docs-ai 043).

  lab.py run <Lab.app> [language]
  lab.py run-vm <Lab.app> <vm> [language] [fixture size]
  lab.py export-defaults <output.plist>
"""

import os
import plistlib
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import NoReturn

LIVE_ID = "com.samuelhe.MyAnimeList"
LAB_ID = "com.samuelhe.MyAnimeList.lab"


def fail(message) -> NoReturn:
    sys.exit(f"AniShelf Lab: {message}")


def is_running(bundle_id):
    result = subprocess.run(["/usr/bin/lsappinfo", "find", f"bundleid={bundle_id}"], capture_output=True, text=True)
    return bool(result.stdout.strip())


def container(bundle_id):
    """The app's sandbox data directory, or None. An app that once ran on the Mac as an
    iPad app keeps a UUID-named container, so match on the registered identifier."""
    for path in (Path.home() / "Library/Containers").iterdir():
        try:
            with open(path / ".com.apple.containermanagerd.metadata.plist", "rb") as file:
                if plistlib.load(file).get("MCMMetadataIdentifier") == bundle_id:
                    return path / "Data"
        except (OSError, plistlib.InvalidFileException):
            continue
    return None


def live_container():
    live = container(LIVE_ID)
    if live is None:
        fail("Cannot find the live AniShelf sandbox. If macOS asked, allow your terminal to access app data.")
    return live


def write_snapshot(store, destination):
    """Writes a consistent copy of the live store. While AniShelf runs, its WAL and shared-memory
    files exist, and a read-only connection can take a snapshot through them. With those files
    gone, SQLite cannot open a WAL store read-only, and no connection can be writing, so the
    store file alone is complete."""
    wal = store.with_name(f"{store.name}-wal")
    shared_memory = store.with_name(f"{store.name}-shm")
    if wal.exists() or shared_memory.exists():
        database = sqlite3.connect(f"{store.as_uri()}?mode=ro", uri=True)
        database.execute("VACUUM INTO ?", (str(destination),))
        database.close()
    else:
        shutil.copyfile(store, destination)


def write_live_snapshot(directory):
    """Writes the live library and preferences where Lab looks for them. Lab ignores the
    iCloud sync state, which holds account identifiers, so it stays behind."""
    live = live_container()
    write_snapshot(live / "Library/Application Support/DataProvider/mal.store", directory / "mal.store")
    preferences = live / f"Library/Preferences/{LIVE_ID}.plist"
    if preferences.exists():
        with open(preferences, "rb") as file:
            values = {key: value for key, value in plistlib.load(file).items() if "Sync" not in key}
        with open(directory / "Preferences.plist", "wb") as file:
            plistlib.dump(values, file)


def run(app, language):
    if is_running(LAB_ID):
        fail("Quit AniShelf Lab first; each launch starts from a fresh copy.")
    live_container()
    lab = container(LAB_ID)
    if lab is None:
        subprocess.run(["/usr/bin/open", "-W", "-g", "-j", app, "--args", "--lab-create-container"], check=True)
        lab = container(LAB_ID) or fail("macOS did not create the Lab sandbox.")

    snapshot = lab / "tmp/AniShelfLab/Snapshot"
    shutil.rmtree(snapshot, ignore_errors=True)
    snapshot.mkdir(parents=True)
    write_live_snapshot(snapshot)

    arguments = ["-AppleLanguages", f"({language})"] if language else []
    subprocess.run(["/usr/bin/open", app, "--args", *arguments], check=True)


# Runs in the VM with the archive already at /tmp/Lab.tgz; its arguments go to Lab.
VM_SCRIPT = f"""
set -e
pkill -x AniShelf && sleep 1
rm -rf ~/AniShelfLab && mkdir ~/AniShelfLab
tar -C ~/AniShelfLab -xzf /tmp/Lab.tgz
rm /tmp/Lab.tgz
cd ~/AniShelfLab
if [ -d Snapshot ]; then
    lab=~/Library/Containers/{LAB_ID}/Data/tmp/AniShelfLab
    [ -d ~/Library/Containers/{LAB_ID}/Data ] || open -W -g -j AniShelf.app --args --lab-create-container
    rm -rf "$lab" && mkdir -p "$lab" && mv Snapshot "$lab/"
fi
open AniShelf.app --args "$@"
"""


def run_in_vm(app, vm, language, fixture):
    ready = ["tart", "exec", vm, "/usr/bin/pgrep", "-qx", "Dock"]
    if subprocess.run(ready, capture_output=True).returncode != 0:
        fail(f"Start the VM first: tart run --no-graphics {vm}")
    app = Path(app)
    with tempfile.TemporaryDirectory() as directory:
        archive = Path(directory) / "Lab.tgz"
        contents = ["-C", app.parent, app.name]
        if not fixture:
            snapshot = Path(directory) / "Snapshot"
            snapshot.mkdir()
            write_live_snapshot(snapshot)
            contents += ["-C", directory, "Snapshot"]
        subprocess.run(["/usr/bin/tar", "-czf", archive, *contents], check=True)
        # tart exec drops the connection when tar unpacks from its stdin, so send a whole file first.
        with open(archive, "rb") as file:
            subprocess.run(["tart", "exec", "-i", vm, "/bin/sh", "-c", "cat > /tmp/Lab.tgz"], stdin=file, check=True)

    arguments = ["-AppleLanguages", f"({language})"] if language else []
    arguments += ["-library-fixture", fixture] if fixture else []
    subprocess.run(["tart", "exec", vm, "/bin/sh", "-c", VM_SCRIPT, "sh", *arguments], check=True)


def export_defaults(output):
    if is_running(LIVE_ID):
        fail("Quit AniShelf first, so its preferences are saved to disk.")
    source = live_container() / f"Library/Preferences/{LIVE_ID}.plist"
    fd = os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "wb") as file, open(source, "rb") as preferences:
        shutil.copyfileobj(preferences, file)
    print(f"Exported the live preferences to {output}. It can contain account state; keep it private.")


if __name__ == "__main__":
    arguments = sys.argv[1:]
    if len(arguments) in (2, 3) and arguments[0] == "run":
        run(arguments[1], arguments[2] or None if len(arguments) == 3 else None)
    elif 3 <= len(arguments) <= 5 and arguments[0] == "run-vm":
        run_in_vm(*arguments[1:], *[""] * (5 - len(arguments)))
    elif len(arguments) == 2 and arguments[0] == "export-defaults":
        export_defaults(arguments[1])
    else:
        sys.exit(__doc__)
