"""Archive with the team API key and export Mac builds with local Developer ID assets."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile


def load_api_key():
    path = Path(os.environ.get("ASC_API_KEY_PATH", "~/.appstoreconnect/api_key.json")).expanduser()
    try:
        with path.open(encoding="utf-8") as source:
            data = json.load(source)
    except (OSError, ValueError):
        raise SystemExit(f"Cannot read App Store Connect API key JSON at {path}") from None

    fields = ("key_id", "issuer_id", "key")
    if not isinstance(data, dict) or any(
        not isinstance(data.get(field), str) or not data[field].strip() for field in fields
    ):
        raise SystemExit(f"Expected a team API key with key_id, issuer_id, and key in {path}")
    return tuple(data[field] for field in fields)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("project")
    parser.add_argument("scheme")
    parser.add_argument("configuration")
    parser.add_argument("platform", choices=("iOS", "macOS"))
    parser.add_argument("archive_path", type=Path)
    parser.add_argument("export_options", type=Path)
    args = parser.parse_args()

    key_id, issuer_id, private_key = load_api_key()
    output = args.archive_path.parent
    output.mkdir(parents=True, exist_ok=True)
    # Keep the PEM out of the build tree and command line. xcodebuild reads it by path.
    with tempfile.NamedTemporaryFile(prefix="anishelf-asc-", suffix=".p8", dir="/tmp") as key_file:
        key_file.write(private_key.encode("utf-8"))
        key_file.flush()
        auth = [
            "-allowProvisioningUpdates",
            "-authenticationKeyPath", key_file.name,
            "-authenticationKeyID", key_id,
            "-authenticationKeyIssuerID", issuer_id,
        ]
        archive = ["-archivePath", args.archive_path]
        result = subprocess.run([
            "xcodebuild", "-quiet", "-project", args.project, "-scheme", args.scheme,
            "-configuration", args.configuration, "-destination", f"generic/platform={args.platform}",
            *archive, *auth, "archive",
        ])
        if result.returncode:
            return result.returncode

        # Developer ID profile repair queries cloud signing, which the team key cannot access.
        export_auth = auth if args.platform == "iOS" else []
        return subprocess.run([
            "xcodebuild", "-exportArchive", *archive, "-exportOptionsPlist", args.export_options,
            "-exportPath", output / "export", *export_auth,
        ]).returncode


if __name__ == "__main__":
    raise SystemExit(main())
