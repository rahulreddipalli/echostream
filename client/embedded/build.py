"""Build the EchoStream APK using the Android engine checked into this repository."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

CLIENT = Path(__file__).resolve().parents[1]
ENGINE = CLIENT / "android_engine"


def run(*args: str, cwd: Path) -> None:
    executable = shutil.which(args[0])
    if executable is None:
        raise FileNotFoundError(f"Required tool is not on PATH: {args[0]}")
    subprocess.run([executable, *args[1:]], cwd=cwd, check=True)


def prepare_module(module: Path) -> str:
    if module.exists():
        raise ValueError("Use a new directory for the Flutter module")
    run("flutter", "create", "--template=module", "--org=com.echostream",
        "--project-name=echo_module", "--no-pub", str(module), cwd=module.parent)
    generated = (module / "pubspec.yaml").read_text(encoding="utf-8")
    match = re.search(r"(?m)^  module:\s*\n(?:^    .*\n?)+", generated)
    if not match:
        raise ValueError("Flutter did not generate a module configuration")
    pubspec = (CLIENT / "pubspec.yaml").read_text(encoding="utf-8")
    (module / "pubspec.yaml").write_text(pubspec.rstrip() + "\n" + match.group(), encoding="utf-8")
    shutil.copytree(CLIENT / "lib", module / "lib", dirs_exist_ok=True)
    (module / "embedded").mkdir()
    shutil.copyfile(CLIENT / "embedded/settings_pages.json", module / "embedded/settings_pages.json")
    assets = CLIENT / "assets"
    if assets.is_dir():
        shutil.copytree(assets, module / "assets", dirs_exist_ok=True)
    if (CLIENT / "pubspec.lock").is_file():
        shutil.copyfile(CLIENT / "pubspec.lock", module / "pubspec.lock")
    run("flutter", "pub", "get", cwd=module)
    run("flutter", "build", "aar", "--no-debug", "--no-profile",
        "--target-platform=android-arm64", cwd=module)
    repo = module / "build/host/outputs/repo"
    poms = list(repo.rglob("flutter_release-*.pom"))
    if len(poms) != 1:
        raise ValueError("Expected one Flutter release AAR POM")
    pom = ET.parse(poms[0]).getroot()
    def field(name: str) -> str:
        element = pom.find("{*}" + name)
        if element is None or not element.text:
            raise ValueError(f"Missing {name} in Flutter AAR POM")
        return element.text
    return ":".join(field(k) for k in ("groupId", "artifactId", "version"))


def build_apk(module: Path, output: Path) -> None:
    coordinates = prepare_module(module)
    repository = (module / "build/host/outputs/repo").as_uri()
    wrapper = (str(ENGINE / "gradlew.bat"),) if os.name == "nt" else ("bash", "gradlew")
    run(*wrapper,
        f"-PechoFlutterRepository={repository}",
        f"-PechoFlutterDependency={coordinates}",
        ":app:assembleNonRoot_gameRelease", cwd=ENGINE)
    apks = list((ENGINE / "app/build/outputs/apk/nonRoot_game/release")
                .glob("*arm64-v8a*release.apk"))
    if len(apks) != 1:
        raise ValueError(f"Expected one signed ARM64 release APK; found {apks}")
    shutil.copyfile(apks[0], output)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--module", type=Path, help="Keep the generated Flutter module in a new directory")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    output = args.output.resolve()
    if args.module is not None:
        build_apk(args.module.resolve(), output)
    else:
        with tempfile.TemporaryDirectory(prefix="echo-android-") as temporary:
            build_apk(Path(temporary) / "echo_module", output)


if __name__ == "__main__":
    main()
