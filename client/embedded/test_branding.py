"""Check the resources assembled into the Android app."""
import re
import unittest
from pathlib import Path
import xml.etree.ElementTree as ET

RESOURCES = Path(__file__).resolve().parents[1] / "android_engine/app/src/main/res"


class BrandingTest(unittest.TestCase):
    def test_default_strings_keep_echo_branding(self):
        strings = ET.parse(RESOURCES / "values/strings.xml").getroot()
        values = {element.attrib["name"]: "".join(element.itertext())
                  for element in strings.findall("string")}
        self.assertFalse(any(re.search(r"\bArtemis\b", value, re.IGNORECASE)
                             for value in values.values()))
        self.assertIn("Echostream", values["summary_software_update"])
        self.assertEqual(values["email_recipient"], "")
        self.assertIn("host support", values["summary_custom_refresh_rate"])

    def test_unreviewed_french_strings_fall_back_to_english(self):
        strings = ET.parse(RESOURCES / "values-fr/strings.xml").getroot()
        values = {element.attrib["name"]: "".join(element.itertext())
                  for element in strings.findall("string")}
        self.assertIn("Echostream", values["summary_language_list"])
        self.assertNotIn("summary_software_update", values)
        self.assertNotIn("summary_custom_refresh_rate", values)


if __name__ == "__main__":
    unittest.main()
