"""Package the tracked EchoStream client and its in-repo Android engine for APK recipients."""
from __future__ import annotations

import argparse
import pathlib
import subprocess
import tarfile

CLIENT = pathlib.Path(__file__).resolve().parents[1]
ROOT = CLIENT.parent


def tracked_files(directory: pathlib.Path) -> list[str]:
    result = subprocess.check_output(
        ["git", "ls-files", "-z"], cwd=directory)
    return [entry.decode() for entry in result.split(b"\0") if entry]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=pathlib.Path, required=True)
    args = parser.parse_args()
    paths = tracked_files(ROOT)
    if "client/android_engine/UPSTREAM.md" not in paths:
        parser.error("The Android engine must be tracked before packaging release source.")
    with tarfile.open(args.output, "w:gz", dereference=False) as archive:
        for path in paths:
            if path.startswith("client/") or path in ["README.md", ".github/workflows/check.yml"]:
                archive.add(ROOT / path, arcname=f"echostream/{path}", recursive=False)
        lock = CLIENT / "pubspec.lock"
        if lock.exists() and "client/pubspec.lock" not in paths:
            archive.add(lock, arcname="echostream/client/pubspec.lock", recursive=False)


if __name__ == "__main__":
    main()
