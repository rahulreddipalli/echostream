import json
from pathlib import Path
import tempfile
import unittest

from game_profile import FLAGS,NUMBERS,GENERATION,graphics,evidence,uncapped_issues
from benchmark_compare import PROFILE,compare


class GameProfileTest(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.folder = Path(root.name)
        self.report = dict.fromkeys(FLAGS,False) | dict.fromkeys(NUMBERS,0) | dict(
            presetName="Ultra",textureQualityPresetLocalizedName="Texture high",
            renderWidth=2560,renderHeight=1440,averageFps=147.25,time=64.5,
            fpsClamp=0,frameGenerationType=0)
        self.game = dict(gameAverageFps=147.25,gameSeconds=64.5,gameFpsCap=0,
                         gameFrameGenerationType=0)
        self.side = self.folder/"game-summary.json"

    def capture(self,settings):
        issues,warnings = [],[]
        game = dict(self.game,gameGraphics=graphics(settings))
        row = evidence(self.folder,game,issues,warnings)
        self.assertEqual(issues,[])
        return dict(row,workload="cyberpunk")

    def test_identity(self):
        a = self.capture(self.report)
        self.assertEqual(a["game_profile_state"],"reported")
        self.assertEqual(uncapped_issues(a),[])
        b = self.capture(self.report|dict(time=40,averageFps=84,cpuName="private",presetLocalizedName="High"))
        self.assertEqual(a,b)
        self.assertNotIn("private",str(graphics(self.report|dict(cpuName="private"))))
        for k,v in (("DRSEnabled",True),("rayTracingEnabled",True),("renderHeight",1200),
                    ("presetName","Low"),("verticalSync",True),("upscalingType",3)):
            c = self.capture(self.report|{k:v})
            self.assertNotEqual(a["game_profile_id"],c["game_profile_id"])
            left = dict.fromkeys(PROFILE,"same")|a|dict(cohort="baseline",issues="",latency=30)
            right = left|c|dict(cohort="current",latency=15)
            values = list(compare([left,right]))
            self.assertTrue(all(r["delta"] is None for r in values))

    def test_strict_screen(self):
        self.assertTrue(uncapped_issues(self.capture(self.report|dict(verticalSync=True))))
        self.assertTrue(uncapped_issues(self.capture(dict(verticalSync=False))))
        for cap in (120,60,-1,False,None,"0"):
            self.game["gameFpsCap"] = cap
            self.assertTrue(uncapped_issues(self.capture(self.report)))

    def test_disabled_limit_requires_matched_game_summary(self):
        self.game["gameFpsCap"] = -1
        self.assertTrue(uncapped_issues(self.capture(self.report)))
        self.side.write_text(json.dumps({"Data":self.report|dict(fpsClamp=-1)}))
        row = self.capture(self.report)
        self.assertEqual(row["game_cap_state"], "disabled_reported")
        self.assertFalse(uncapped_issues(row))
        self.game["gameFpsCap"] = -2
        self.side.write_text(json.dumps({"Data":self.report|dict(fpsClamp=-2)}))
        self.assertTrue(uncapped_issues(self.capture(self.report)))

    def test_archive(self):
        warnings,issues = [],[]
        self.side.write_text(json.dumps({"Data":self.report}))
        old = evidence(self.folder,self.game,issues,warnings)
        self.assertEqual(old["game_profile_state"],"reported")
        fresh = self.game|dict(gameGraphics=graphics(self.report))
        self.assertEqual(old,evidence(self.folder,fresh,issues,warnings))
        self.assertFalse(issues)
        for change in (dict(time=3),dict(averageFps=130),dict(fpsClamp=60),dict(verticalSync=True)):
            self.side.write_text(json.dumps({"Data":self.report|change}))
            issues.clear()
            evidence(self.folder,fresh,issues,warnings)
            self.assertTrue(issues)

    def test_failures_are_explicit(self):
        for change in (dict(renderWidth=True),dict(verticalSync="false"),dict(FSR2Sharpness=float("inf")),
                       dict(presetName="=UNTRUSTED"),*( {k:True} for k in GENERATION)):
            issues = []
            evidence(self.folder,self.game|dict(gameGraphics=graphics(self.report|change)),issues,[])
            self.assertTrue(issues)
        issues = []
        evidence(self.folder,self.game|dict(gameGraphics={"version":2,"fields":{}}),issues,[])
        self.assertTrue(issues)

    def test_partial_and_custom(self):
        issues,warnings = [],[]
        a = evidence(self.folder,self.game,issues,warnings)
        b = evidence(self.folder,self.game|dict(gameGraphics=graphics({"presetName":"Custom"})),
                     issues,warnings)
        self.assertEqual(a["game_profile_state"],"missing")
        self.assertEqual(b["game_profile_state"],"partial")
        self.assertTrue(any("custom" in w for w in warnings))
        self.assertFalse(issues)
