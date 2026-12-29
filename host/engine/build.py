"""Build and stage the checked-in EchoStream Host engine on Windows."""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parent
SOURCE = ROOT / "native"
FFMPEG_REPO = "https://github.com/LizardByte/build-deps.git"
FFMPEG_REVISION = "cf5dffaf4c62a5e5e2949c37b642cfc5ad962b98"
FFMPEG_DIST = Path("dist/Windows-AMD64")
ENGINE_NAME = "echostream_host_engine.exe"


def prepare_ffmpeg(cache: Path) -> Path:
    checkout = cache / f"ffmpeg-{FFMPEG_REVISION}"
    if not checkout.is_dir():
        cache.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=cache) as temporary:
            source = Path(temporary) / "source"
            source.mkdir()
            git = ["git", "-C", str(source)]
            subprocess.run([*git, "init", "-q"], check=True)
            subprocess.run([*git, "remote", "add", "origin", FFMPEG_REPO], check=True)
            subprocess.run(
                [*git, "fetch", "--depth", "1", "--filter=blob:none", "origin", FFMPEG_REVISION],
                check=True,
            )
            subprocess.run([*git, "sparse-checkout", "set", FFMPEG_DIST.as_posix()], check=True)
            subprocess.run([*git, "checkout", "--detach", "FETCH_HEAD"], check=True)
            revision = subprocess.check_output([*git, "rev-parse", "HEAD"], text=True).strip()
            if revision != FFMPEG_REVISION:
                raise ValueError("The FFmpeg build inputs do not match the pinned revision")
            source.rename(checkout)
    return checkout / FFMPEG_DIST


def copy_runtime_libraries(output: Path, executable: Path):
    objdump = shutil.which("objdump")
    if not objdump:
        raise FileNotFoundError("Run with the MSYS2 UCRT64 binutils on PATH")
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


def build(build_dir: Path, output: Path, ffmpeg: Path, jobs: int):
    subprocess.run(
        ["cmake", "-S", str(SOURCE), "-B", str(build_dir), "-G", "Ninja",
         "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_POLICY_VERSION_MINIMUM=3.5",
         f"-DFFMPEG_PREPARED_BINARIES={ffmpeg.as_posix()}"],
        check=True,
    )
    subprocess.run(["cmake", "--build", str(build_dir), "--parallel", str(jobs)], check=True)

    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temporary:
        stage = Path(temporary) / "engine"
        for component in ("application", "assets"):
            subprocess.run(
                ["cmake", "--install", str(build_dir), "--prefix", str(stage), "--component", component],
                check=True,
            )
        if not (stage / ENGINE_NAME).is_file() or not (stage / "assets" / "shaders").is_dir():
            raise FileNotFoundError("The build did not produce the host engine and shader assets")
        copy_runtime_libraries(stage, stage / ENGINE_NAME)
        for name in ("LICENSE", "NOTICE", "SOURCE-NOTICES.md"):
            shutil.copy2(SOURCE / name, stage)
        for notice in (SOURCE / "third-party").rglob("*"):
            if notice.is_file() and notice.name.lower().startswith(
                ("copying", "copyright", "license", "notice")
            ):
                destination = stage / "licenses" / notice.relative_to(SOURCE / "third-party")
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(notice, destination)
        stage.rename(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", required=True, type=Path, help="New engine directory beside the app")
    parser.add_argument("--build-dir", default=ROOT / "build" / "windows", type=Path)
    parser.add_argument("--ffmpeg-dir", type=Path, help="Reuse an existing Windows FFmpeg distribution")
    parser.add_argument("--jobs", type=int, default=3, help="Parallel compilation jobs")
    args = parser.parse_args()

    output = args.output.resolve()
    if output.exists():
        parser.error("Use a new output folder instead of overwriting an installed engine")
    if args.jobs < 1:
        parser.error("--jobs must be at least 1")
    build_dir = args.build_dir.resolve()
    ffmpeg = args.ffmpeg_dir.resolve() if args.ffmpeg_dir else prepare_ffmpeg(build_dir / "dependencies")
    build(build_dir, output, ffmpeg, args.jobs)


if __name__ == "__main__":
    main()
