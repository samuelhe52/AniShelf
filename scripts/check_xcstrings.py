#!/usr/bin/env python3
"""Check Localizable.xcstrings for missing ja/zh-Hans translations and CJK–Latin spaces.

By default, checks only keys added or changed in the staged catalog relative to HEAD
(the pre-commit hook runs it this way). Pass --all to check every key in the working tree.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
from typing import Any, Iterator

CATALOG = "MyAnimeList/Resources/Localizable.xcstrings"
LANGUAGES = ("ja", "zh-Hans")

_CJK = "[぀-ヿ㐀-鿿＀-￯]"
_LATIN = "[A-Za-z0-9%]"
CJK_LATIN_SPACE = re.compile(f"{_CJK} +(?={_LATIN})|(?<={_LATIN}) +(?={_CJK})")


def git_show(spec: str) -> dict[str, Any] | None:
    result = subprocess.run(["git", "show", spec], capture_output=True)
    if result.returncode != 0:
        return None
    return json.loads(result.stdout)


def string_values(unit: dict[str, Any]) -> Iterator[str]:
    """Yields every translated value, including plural and device variations."""
    if "stringUnit" in unit:
        yield unit["stringUnit"].get("value", "")
    for variation in unit.get("variations", {}).values():
        for case in variation.values():
            yield from string_values(case)


def check(catalog: dict[str, Any], baseline: dict[str, Any] | None) -> list[str]:
    old_strings = (baseline or {}).get("strings", {})
    problems = []
    for key, entry in catalog.get("strings", {}).items():
        if entry.get("shouldTranslate") is False:
            continue
        old_entry = old_strings.get(key)
        localizations = entry.get("localizations", {})
        old_localizations = (old_entry or {}).get("localizations", {})
        for language in LANGUAGES:
            unit = localizations.get(language)
            changed = baseline is None or old_entry is None or unit != old_localizations.get(language)
            if not changed:
                continue
            values = list(string_values(unit)) if unit else []
            # The empty key legitimately translates to empty strings; stale keys are no longer used.
            if key and (not values or not all(values)) and entry.get("extractionState") != "stale":
                problems.append(f"{key!r} [{language}]: missing translation")
            for value in values:
                if CJK_LATIN_SPACE.search(value):
                    problems.append(f"{key!r} [{language}]: space between CJK and Latin text: {value!r}")
    return problems


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--all", action="store_true", help="check every key in the working-tree catalog")
    args = parser.parse_args()

    if args.all:
        with open(CATALOG, encoding="utf-8") as file:
            problems = check(json.load(file), baseline=None)
    else:
        staged = subprocess.run(["git", "diff", "--cached", "--quiet", "--", CATALOG])
        if staged.returncode == 0:
            return 0
        catalog = git_show(f":{CATALOG}")
        if catalog is None:
            return 0
        problems = check(catalog, baseline=git_show(f"HEAD:{CATALOG}") or {})

    if problems:
        print(f"{CATALOG}:", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        print(
            "Add ja and zh-Hans translations (or mark a developer-only key shouldTranslate: false), "
            "and write CJK text directly next to Latin letters, digits and placeholders.",
            file=sys.stderr,
        )
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
