"""Only the reported benchmark graphics fields. No settings access or machine IDs."""
import hashlib
import json
from math import isfinite
import re

TEXT = ("presetName","textureQualityPresetLocalizedName")
DIMENSIONS = ("renderWidth","renderHeight")
GENERATION = ("DLSSFrameGenEnabled","DLSSMultiFrameGenEnabled","FSR3FrameGenEnabled",
              "XeSSFrameGenEnabled","MFXFrameGenEnabled")
FLAGS = GENERATION + (
    "verticalSync","DLAAEnabled","DLSSEnabled","DLSSDEnabled","FSR2Enabled","FSR3Enabled",
    "FSR4Enabled","XeSSEnabled","MFXEnabled","DRSEnabled","CASSharpeningEnabled","FSREnabled",
    "rayTracingEnabled","rayTracedReflections","rayTracedSunShadows","rayTracedLocalShadows",
    "rayTracedPathTracingEnabled")
NUMBERS = ("windowMode","upscalingType","DLAASharpness","DLSSPreset","DLSSQuality","DLSSSharpness",
           "DLSSMultiFrameGenFrameToGenerate","FSR2Quality","FSR2Sharpness","FSR3Quality",
           "FSR3Sharpness","FSR4Quality","FSR4Sharpness","XeSSQuality","XeSSSharpness",
           "MFXQuality","MFXSharpness","DRSTargetFPS","DRSMinimalResolutionPercentage",
           "DRSMaximalResolutionPercentage","FSRQuality","rayTracedLightingQuality")
SETTINGS = TEXT + DIMENSIONS + FLAGS + NUMBERS
COLUMNS = ("game_profile_state","game_profile_id","game_preset","game_width","game_height",
           "game_window_mode","game_vsync","game_upscaler","game_drs","game_rt",
           "game_path_tracing","game_cap_state")
JOIN = (("gameAverageFps","averageFps"),("gameSeconds","time"),
        ("gameFrameGenerationType","frameGenerationType"),("gameFpsCap","fpsClamp"))


def numeric(v):
    return type(v) in (int,float) and -1e40 < v < 1e40 and isfinite(v)


def graphics(data):
    """Selected fields from the same report used for scene alignment."""
    fields = {}
    if not isinstance(data,dict):
        return {"version":1,"state":"invalid","fields":{}}
    for key in SETTINGS:
        if key not in data:
            continue
        value = data[key]
        if key in TEXT:
            valid = isinstance(value,str) and re.fullmatch(r"[\w][\w .-]{0,95}",value)
        elif key in FLAGS:
            valid = type(value) is bool
        elif key in DIMENSIONS:
            valid = type(value) is int and 0 < value <= 65536
        else:
            valid = numeric(value)
        if not valid:
            return {"version":1,"state":"invalid","fields":{}}
        fields[key] = value
    state = "reported" if len(fields)==len(SETTINGS) else ("partial" if fields else "missing")
    return {"version":1,"state":state,"fields":fields}


def evidence(folder,game,issues,warnings):
    result = dict.fromkeys(COLUMNS)
    cap = game.get("gameFpsCap")
    if numeric(cap) and cap >= 0:
        result["game_cap_state"] = "positive" if cap else "zero_reported"
    else:
        result["game_cap_state"] = "unknown"
    profile = game.get("gameGraphics")
    archive = folder / "game-summary.json"
    if archive.is_file():
        try:
            summary = json.loads(archive.read_text(encoding="utf-8-sig"))["Data"]
            joined = all(numeric(game.get(a)) and numeric(summary[b])
                         and game[a]==summary[b] for a,b in JOIN)
        except (KeyError,TypeError,ValueError,OSError):
            joined = False
        if not joined:
            issues.append("unmatched game summary")
            return result
        # The uncapped PC benchmark with MaximumFPS_OnOff=false writes -1.
        # Require the game's matching sidecar before accepting this sentinel.
        if cap == -1:
            result["game_cap_state"] = "disabled_reported"
        saved = graphics(summary)
        if profile is None:
            profile = saved
        elif profile != saved:
            issues.append("conflicting game graphics")
            return result
    if result["game_cap_state"] == "unknown":
        warnings.append("unknown game clamp")
    if profile is None:
        profile = graphics({})
    if (not isinstance(profile,dict) or type(profile.get("version")) is not int
            or profile != graphics(profile.get("fields")) or profile["state"]=="invalid"):
        issues.append("invalid game graphics evidence")
        return result
    fields = profile["fields"]
    if profile["state"]!="reported":
        warnings.append("incomplete game graphics evidence")
    if any(fields.get(k) for k in GENERATION):
        issues.append("frame generation setting active")
    if fields.get("presetName","").casefold()=="custom":
        warnings.append("custom graphics require separate settings verification")
    if fields.get("verticalSync"):
        warnings.append("game VSync enabled")
    if fields:
        encoded = json.dumps(profile,sort_keys=True,separators=(",",":"),allow_nan=False).encode()
        result["game_profile_id"] = hashlib.sha256(encoded).hexdigest()
    result["game_profile_state"] = profile["state"]
    for column,key in zip(COLUMNS[2:-1],("presetName","renderWidth","renderHeight","windowMode",
                                        "verticalSync","upscalingType","DRSEnabled","rayTracingEnabled",
                                        "rayTracedPathTracingEnabled"),strict=True):
        result[column] = fields.get(key)
    return result


def uncapped_issues(row):
    """Filter for the uncapped experiment only. Never infer the actual bottleneck."""
    if row.get("workload")!="cyberpunk":
        return ["uncapped screen needs Cyberpunk evidence"]
    issues = []
    if row.get("game_cap_state") not in ("zero_reported", "disabled_reported"):
        issues.append("no verified disabled game clamp")
    if row.get("game_vsync") is not False:
        issues.append("game VSync on or unverified")
    if row.get("game_profile_state")!="reported":
        issues.append("graphics report incomplete")
    return issues
