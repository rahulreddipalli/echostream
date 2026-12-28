"""Validate the checked-in Java routes against the shared settings inventory."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

from settings_pages import generate_routes

HERE = Path(__file__).resolve().parent
MAIN = HERE.parent / "android_engine/app/src/main"
ROUTES = MAIN / "java/com/limelight/preferences/EchoSettingsPages.java"


class SettingsRoutesTest(unittest.TestCase):
    def test_routes_match_the_current_inventory(self):
        with tempfile.TemporaryDirectory() as temporary:
            generated = Path(temporary) / ROUTES.name
            generate_routes(MAIN / "res/xml/preferences.xml", generated)
            self.assertEqual(generated.read_text(encoding="utf-8"), ROUTES.read_text(encoding="utf-8"))

    @unittest.skipUnless(shutil.which("javac") and shutil.which("java"), "JDK unavailable")
    def test_native_route_transitions(self):
        with tempfile.TemporaryDirectory() as temporary:
            subprocess.run(["javac", "-d", temporary, ROUTES, HERE / "SettingsPagesTest.java"],
                           check=True)
            subprocess.run(["java", "-cp", temporary, "com.limelight.preferences.SettingsPagesTest"],
                           check=True)
