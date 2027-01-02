"""Decode the optional whole-session Android AudioTrack observer. No latency inference."""

from rate_manifest import integer, rate_manifest, require


def audio_evidence(host, client):
    def number(field):
        return integer(client["audio_" + field])

    try:
        state = client.get("audio_evidence")
        if state is None:
            return {"status":"unavailable"}
        require(not client.get("_audio_header_error"), "ambiguous audio header")
        if state in ("no_setup", "incomplete", "invalid", "no_callbacks"):
            return {"status":state}
        require(state == "complete", "unknown audio status")
        hz, channels, frames = map(number, ("sample_hz","channels","frames_per_packet"))
        require(hz and channels in (2,4,6,8) and frames, "invalid setup")
        requested = number("requested_frames")
        require(requested >= frames*2 and requested % frames == 0, "requested buffer")
        require(client["audio_requested_low_latency"] in ("true","false"), "latency flag")
        callbacks, skipped, bursts, longest, trailing, partial, errors, written, peak = map(number, (
            "callbacks","skipped","skip_bursts","longest_skip","trailing_skips","partial_writes",
            "write_errors","written_frames","pending_peak_ms"))
        require(callbacks > 0 and partial + errors + skipped <= callbacks, "callback count")
        require((skipped > 0) == (peak >= 40), "pending threshold")
        require(trailing <= longest <= skipped, "skip sequence")
        if skipped:
            require(1 <= bursts <= callbacks-skipped+1 and longest + bursts - 1 <= skipped <= longest*bursts,
                    "skip burst count")
            require(bursts <= callbacks-skipped+int(trailing>0), "missing burst recovery")
            if trailing:
                require(bursts-1 <= skipped-trailing <= (bursts-1)*longest, "trailing burst")
        else:
            require(bursts == 0, "phantom burst")
        full = callbacks - skipped - partial - errors
        require(full*frames <= written <= full*frames + partial*(frames-1), "written PCM frames")
        summary = dict(status="complete",scope="session",callbacks=callbacks,channels=channels,
                       packet_ms=frames*1000/hz, requested_buffer_ms=requested*1000/hz,
                       requested_low_latency=client["audio_requested_low_latency"] == "true",
                       peak_pending_ms=peak, skipped=skipped, bursts=bursts, trailing=trailing,
                       longest_skipped_pcm_ms=longest*frames*1000/hz, errors=errors, partial=partial,
                       unwritten_pcm_ms=(callbacks*frames-written)*1000/hz,
                       host_config_check="unavailable")
        if "audio_buffer_frames" in client:
            observed = number("buffer_frames")
            require(observed > 0, "invalid track buffer")
            summary["track_buffer_ms"] = observed*1000/hz
        if "audio_performance_mode" in client:
            summary["performance_mode"] = number("performance_mode")
        if "audio_underruns_end" in client:
            summary["underruns_end"] = number("underruns_end")
        if "audio_underruns_delta" in client:
            delta = number("underruns_delta")
            require(delta <= number("underruns_end"), "invalid underrun delta")
            summary["underruns_delta"] = delta
        if rate_manifest(host,client)["status"] == "consistent":
            match = (integer(host["rate_channels"]) == channels and
                     integer(host["rate_audio_ms"])*hz == frames*1000)
            summary["host_config_check"] = "match" if match else "mismatch"
        return summary
    except (ValueError, KeyError) as exc:
        return {"status":"invalid","reason":str(exc)}
