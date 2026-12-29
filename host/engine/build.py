"""Prepare the pinned Apollo source and stage Echostream's catalog engine."""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import subprocess


ROOT = Path(__file__).resolve().parent
APOLLO = "https://github.com/ClassicOldSong/Apollo.git"
REVISION = "0cd32abaaa141d262477d039ac447b38fe99c394"  # v0.4.6
WINDOWS_SUBMODULES = [
    f"third-party/{name}"
    for name in (
        "build-deps", "libdisplaydevice", "nanors", "nv-codec-headers",
        "nvapi-open-source-sdk", "Simple-Web-Server", "ViGEmClient",
        "moonlight-common-c", "tray",
    )
]


def git(source: Path, *arguments: str, capture: bool = False):
    return subprocess.run(
        ["git", "-C", str(source), *arguments],
        check=True,
        text=True,
        capture_output=capture,
    )


def prepare(source: Path):
    """Use an isolated checkout so the patch cannot change an existing host."""
    source.mkdir(parents=True, exist_ok=False)
    git(source, "init")
    git(source, "config", "core.autocrlf", "false")
    git(source, "remote", "add", "origin", APOLLO)
    git(source, "fetch", "--depth", "1", "origin", REVISION)
    git(source, "checkout", "--detach", "FETCH_HEAD")
    if git(source, "rev-parse", "HEAD", capture=True).stdout.strip() != REVISION:
        raise ValueError("The Apollo source revision does not match the pinned revision")
    patch = str(ROOT / "catalog-profile.patch")
    git(source, "apply", "--check", patch)
    git(source, "apply", patch)


def verify_prepared(source: Path):
    if git(source, "rev-parse", "HEAD", capture=True).stdout.strip() != REVISION:
        raise ValueError("The existing checkout does not match the pinned Apollo revision")
    git(source, "apply", "--reverse", "--check", str(ROOT / "catalog-profile.patch"))


def copy_runtime_libraries(output: Path, executable: Path):
    objdump = shutil.which("objdump")
    if not objdump:
        raise FileNotFoundError("Run from the MSYS2 UCRT64 shell with binutils on PATH")
    toolchain = Path(objdump).parent
    pending = [executable, *output.glob("*.dll")]
    counted = set()
    while pending:
        binary = pending.pop()
        if binary.name.lower() in counted:
            continue
        counted.add(binary.name.lower())
        imports = subprocess.check_output([objdump, "-p", str(binary)], text=True)
        for name in re.findall(r"DLL Name:\s*(\S+)", imports):
            packaged = output / name
            compiler_dll = toolchain / name
            if not packaged.is_file() and compiler_dll.is_file():
                shutil.copy2(compiler_dll, packaged)
                pending.append(packaged)


def build(source: Path, output: Path, jobs: int):
    """Use the Apollo Windows toolchain from an MSYS2 UCRT64 shell."""
    git(source, "submodule", "update", "--init", "--recursive", "--depth", "1",
        "--jobs", "6", "--", *WINDOWS_SUBMODULES)
    build_dir = source / "build"
    prefix = source / "staging"
    subprocess.run(
        ["cmake", "-S", str(source), "-B", str(build_dir), "-G", "Ninja",
         "-DCMAKE_BUILD_TYPE=Release", "-DSUNSHINE_ENABLE_TRAY=ON", "-DBUILD_TESTS=OFF",
         "-DECHOSTREAM_CATALOG_BUILD=ON", "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"],
        cwd=source,
        check=True,
    )
    subprocess.run(["cmake", "--build", str(build_dir), "--parallel", str(jobs)], check=True)
    for component in ("application", "assets"):
        subprocess.run(
            ["cmake", "--install", str(build_dir), "--prefix", str(prefix),
             "--component", component],
            check=True,
        )
    exe = prefix / "sunshine.exe"
    assets = prefix / "assets"
    if not exe.is_file() or not assets.is_dir():
        raise FileNotFoundError("The Apollo build did not produce the Windows engine and assets")
    output.mkdir(parents=True, exist_ok=False)
    shutil.copy2(exe, output)
    for dll in prefix.glob("*.dll"):
        shutil.copy2(dll, output)
    copy_runtime_libraries(output, output / exe.name)
    shutil.copytree(assets, output / "assets")
    for license_file in source.glob("LICENSE*"):
        if license_file.is_file():
            shutil.copy2(license_file, output)
    shutil.copy2(ROOT / "catalog-profile.patch", output)
    (output / "source-revision.txt").write_text(
        f"{APOLLO}\n{REVISION}\n", encoding="utf-8"
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", required=True, type=Path, help="New source checkout directory")
    parser.add_argument("--output", type=Path, help="New engine directory beside the Windows app")
    parser.add_argument("--reuse-source", action="store_true",
                        help="Resume using a previously prepared pinned checkout")
    parser.add_argument("--jobs", type=int, default=3, help="Parallel compilation jobs")
    args = parser.parse_args()
    source = args.source.resolve()
    output = args.output.resolve() if args.output else None
    if output and output.exists():
        parser.error("Use a new output folder instead of overwriting an installed engine")
    if args.jobs < 1:
        parser.error("--jobs must be at least 1")
    if args.reuse_source:
        verify_prepared(source)
    else:
        prepare(source)
    if output:
        build(source, output, args.jobs)


if __name__ == "__main__":
    main()
