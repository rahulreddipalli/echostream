"""Generate Flutter's platform scaffolding and install the Android bridge."""
import os
import pathlib
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET

root = pathlib.Path(__file__).resolve().parent
flutter = shutil.which("flutter")
if flutter is None:
    raise SystemExit("Flutter SDK not found in PATH")
with tempfile.TemporaryDirectory() as temp:
    path = pathlib.Path(temp) / "gaming"
    subprocess.run([flutter, "create", "--platforms=android,windows,web",
                    "--org", "com.nightshift", "--project-name", "gaming", str(path)], check=True,
                    shell=os.name == "nt")
    for name in ("android", "windows", "web"):
        shutil.copytree(path / name, root / name, dirs_exist_ok=True)
    web_index = root / "web/index.html"
    raw = web_index.read_text(encoding="utf-8")
    raw = raw.replace("<title>gaming</title>", "<title>Echostream</title>")
    raw = raw.replace('content="gaming"', 'content="Echostream"')
    web_index.write_text(raw, encoding="utf-8")
    manifest_json = root / "web/manifest.json"
    import json
    web_manifest = json.loads(manifest_json.read_text(encoding="utf-8"))
    web_manifest.update(name="Echostream", short_name="Echostream", theme_color="#0d1018", background_color="#0d1018")
    manifest_json.write_text(json.dumps(web_manifest, indent=2), encoding="utf-8")
    windows_rc = root / "windows/runner/Runner.rc"
    rc = windows_rc.read_text(encoding="utf-8")
    rc = rc.replace('VALUE "FileDescription", "gaming"', 'VALUE "FileDescription", "Echostream"').replace('VALUE "ProductName", "gaming"', 'VALUE "ProductName", "Echostream"')
    windows_rc.write_text(rc, encoding="utf-8")
    windows_cpp = root / "windows/runner/main.cpp"
    cpp = windows_cpp.read_text(encoding="utf-8").replace('L"gaming"', 'L"Echostream"')
    windows_cpp.write_text(cpp, encoding="utf-8")
    runner = root / "windows/runner"
    shutil.copyfile(root / "native/echostream_controller.h", runner / "echostream_controller.h")
    header = runner / "flutter_window.h"
    text = header.read_text(encoding="utf-8").replace(
        '#include "win32_window.h"', '#include "win32_window.h"\n#include "echostream_controller.h"'
    )
    text = text.replace('  flutter::DartProject project_;',
                        '  flutter::DartProject project_;\n  std::unique_ptr<EchostreamController> controller_input_;')
    header.write_text(text, encoding="utf-8")
    flutter_window = runner / "flutter_window.cpp"
    text = flutter_window.read_text(encoding="utf-8")
    text = text.replace('  RegisterPlugins(flutter_controller_->engine());', """  RegisterPlugins(flutter_controller_->engine());
  controller_input_ = std::make_unique<EchostreamController>(flutter_controller_->engine()->messenger());
  SetTimer(GetHandle(), EchostreamController::kPollTimer, 16, nullptr);""")
    text = text.replace('void FlutterWindow::OnDestroy() {', """void FlutterWindow::OnDestroy() {
  KillTimer(GetHandle(), EchostreamController::kPollTimer);
  controller_input_.reset();""")
    text = text.replace('  // Give Flutter, including plugins,', """  if (controller_input_ && message == WM_TIMER && wparam == EchostreamController::kPollTimer) {
    controller_input_->Poll(hwnd);
    return 0;
  }
  // Give Flutter, including plugins,""")
    flutter_window.write_text(text, encoding="utf-8")
    with (runner / "CMakeLists.txt").open("a", encoding="utf-8") as cmake:
        cmake.write('\ntarget_link_libraries(${BINARY_NAME} PRIVATE "xinput.lib")\n')

    dest = root / "android/app/src/main/kotlin/com/nightshift/gaming/MainActivity.kt"
    shutil.copyfile(root / "native/MainActivity.kt", dest)
    controller_java = root / "android/app/src/main/java/com/nightshift/gaming"
    controller_java.mkdir(parents=True, exist_ok=True)
    controller_source = root / "android_engine/app/src/main/java/com/nightshift/gaming"
    shutil.copyfile(controller_source / "EchoControllerNavigation.java",
                    controller_java / "EchoControllerNavigation.java")

    manifest = root / "android/app/src/main/AndroidManifest.xml"
    ns = "http://schemas.android.com/apk/res/android"
    ET.register_namespace("android", ns)
    tree = ET.parse(manifest)
    doc = tree.getroot()
    ET.SubElement(doc, "uses-permission", {f"{{{ns}}}name": "android.permission.INTERNET"})
    doc.find("application").set(f"{{{ns}}}label", "Echostream")
    tree.write(manifest, encoding="utf-8", xml_declaration=True)
subprocess.run([flutter, "pub", "get"], cwd=root, check=True, shell=os.name == "nt")
