"""Validate numeric RTSP budget snapshots. No policy or quality decisions."""
import math
import re
import struct

FIELDS = ("version extension legacy cap capped warp budget after_fec after_audio fec "
          "channels hq audio_ms packet min_parity prefix raw_fps launch_mhz encoding_mhz "
          "limited range chroma csc slices refs intra").split()


def integer(value):
    if not isinstance(value, str) or not re.fullmatch(r"0|[1-9][0-9]{0,9}", value):
        raise ValueError("invalid integer")
    result = int(value)
    if result > 2147483647:
        raise ValueError("outside supported range")
    return result


def f32(value):
    return struct.unpack("<f", struct.pack("<f", value))[0]


def adjusted_budget(budget, fec):
    # rtsp.cpp uses compound division by a float, then truncates to int64_t.
    if fec > 80:
        return budget
    return int(f32(f32(budget) / f32(100.0 / (100 - fec))))


def require(test, reason):
    if not test:
        raise ValueError(reason)


def validate(host):
    require(not host.get("_rate_header_error"), "malformed header")
    r = {key:integer(host["rate_" + key]) for key in FIELDS}
    require(r["version"] == 1, "unknown version")
    require(host.get("clock") == "host_steady_ns", "clock")
    require(integer(host["video_format"]) in (0,1,2), "format")
    require(all(r[key] in (0,1) for key in ("hq","limited","range","chroma","intra")), "flag")
    require(r["csc"] <= 5 and r["slices"] > 0, "video options")
    require(16 < r["packet"] <= 65507 - 16 - r["prefix"] and r["packet"] % 16 == 0
            and r["prefix"] in (0,32) and r["min_parity"] <= 254, "packet options")
    require(0 < r["channels"] <= 8 and r["audio_ms"] > 0 and r["fec"] <= 255, "audio or FEC")
    raw = r["raw_fps"]
    launch = r["launch_mhz"]
    require(launch > 0 and raw > 0, "missing rate")
    fps = math.floor(f32(f32(raw)/1000)+0.5) if raw > 4000 else raw
    require(integer(host["framerate"]) == fps, "frame budget rate")
    encoding = launch if r["limited"] else raw if raw > 1000 else raw * 1000
    require(r["encoding_mhz"] == encoding, "encoding rate")
    warp = math.floor(f32(f32(f32(fps)*1000) / f32(launch))+0.5)
    require(r["warp"] == (max(1,warp) if r["limited"] else 1), "warp")
    requested = r["extension"] or r["legacy"]
    capped = min(requested,r["cap"]) if r["cap"] else requested
    budget = capped * r["warp"]
    require(budget > 0 and r["capped"] == capped and r["budget"] == budget, "cap or budget")
    protected = adjusted_budget(budget, r["fec"])
    require(r["after_fec"] == protected, "FEC reservation")
    audio = min(protected//5, (256 if r["hq"] else 96)*r["channels"])
    remaining = protected - audio
    require(r["after_audio"] == remaining, "audio reservation")
    target = remaining - min(remaining//10, 500)
    require(target > 0 and integer(host["bitrate_kbps"]) == target, "video target")
    return dict(status="consistent", source="extension" if r["extension"] else "legacy",
                requested_kbps=requested, cap_reduction_kbps=requested-capped,
                warp=r["warp"], budget_kbps=budget, fec_reserve_kbps=budget-protected,
                audio_reserve_kbps=audio, overhead_kbps=remaining-target, target_kbps=target,
                video_udp_bytes=r["packet"]+16+r["prefix"], usable_bytes=r["packet"]-16,
                fec_percent_at_setup=r["fec"], min_parity=r["min_parity"])


def rate_manifest(host, client):
    if not any(k.startswith("rate_") for k in host) and not host.get("_rate_header_error"):
        return {"status":"unavailable"}
    try:
        summary = validate(host)
        # The legacy SDP field can be adjusted and clamped on the client.
        if summary["source"] == "extension" and "configured_bitrate_kbps" in client:
            require(not client.get("_rate_header_error"), "ambiguous client rate")
            require(integer(client["configured_bitrate_kbps"]) == summary["requested_kbps"],
                    "client and extension disagree")
            summary["client_check"] = "match"
        else:
            summary["client_check"] = "unavailable"
        return summary
    except (ValueError, KeyError) as exc:
        return {"status":"invalid","reason":str(exc)}


def format_check(host, client):
    """Decoder setup token vs session configuration. Does not inspect decoded frames."""
    tokens = {1:(0,8), 256:(1,8), 512:(1,10), 4096:(2,8), 8192:(2,10)}
    try:
        if host.get("_rate_header_error") or client.get("_rate_header_error"):
            return {"status":"invalid"}
        codec, depth = tokens[integer(client["codec"])]
        offered = integer(host["video_format"])
        if offered not in (0,1,2):
            return {"status":"unavailable"}
        dimensions = []
        for field in ("width","height"):
            a, b = integer(host[field]), integer(client[field])
            if min(a,b) == 0:
                return {"status":"unavailable"}
            dimensions.append(a == b)
    except (KeyError,ValueError):
        return {"status":"unavailable"}
    depth_check = "unavailable"
    if rate_manifest(host,client)["status"] == "consistent":
        depth_check = "match" if (depth == 10) == (host["rate_range"] == "1") else "mismatch"
    match = codec == offered and all(dimensions) and depth_check != "mismatch"
    return dict(status="agree" if match else "mismatch", family_match=codec == offered,
                dimensions_match=all(dimensions), decoder_bits=depth, depth_check=depth_check)
