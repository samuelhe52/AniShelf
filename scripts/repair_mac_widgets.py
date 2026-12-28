"""Repair the missing native WidgetKit descriptor after replacing a local Mac build."""

import plistlib
import sqlite3
import subprocess
import sys
import time
from contextlib import closing
from pathlib import Path

DATABASE = Path.home() / "Library/Group Containers/group.com.apple.chronod/chronod/chrono.sql"
LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
WIDGET_ID = "com.samuelhe.MyAnimeList.Widgets"


def has_local_descriptor(db):
    # macOS 27: local keys are <header>::<bundle>, mirrored keys include a device UUID.
    # A blind force-registration can *remove* a healthy descriptor (docs-ai 054.020).
    count, present = db.execute(
        """SELECT count(*), max(substr(bundleIdentifier, instr(bundleIdentifier, '::') + 2) = ?)
           FROM Descriptors WHERE substr(bundleIdentifier, 1, 2) = char(428, 1)
           AND instr(bundleIdentifier, '::') = 4""",
        (WIDGET_ID,),
    ).fetchone()
    if not count:
        sys.exit("Unrecognized or empty WidgetKit registry. Cannot determine registration state.")
    return bool(present)


def repair(app):
    info = app / "Contents/PlugIns/AniShelfWidgets.appex/Contents/Info.plist"
    if not info.is_file() or plistlib.loads(info.read_bytes()).get("CFBundleIdentifier") != WIDGET_ID:
        sys.exit(f"No release AniShelf widget extension in {app}")

    with closing(sqlite3.connect(DATABASE.as_uri() + "?mode=ro", uri=True)) as db:
        if has_local_descriptor(db):
            print("AniShelf’s local widget registration is present. Nothing changed.")
            return

        subprocess.run([LSREGISTER, "-f", app], check=True)
        # chronod commits descriptors asynchronously. Never issue a second registration.
        deadline = time.monotonic() + 10
        while not has_local_descriptor(db):
            if time.monotonic() >= deadline:
                sys.exit("WidgetKit did not restore AniShelf’s local descriptor within 10 seconds.")
            time.sleep(0.2)
        print("WidgetKit restored AniShelf’s local widget registration.")


if __name__ == "__main__":
    try:
        repair(Path(sys.argv[1]))
    except sqlite3.Error as error:
        sys.exit(f"Cannot read the WidgetKit registry: {error}")
