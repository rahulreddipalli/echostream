"""Generation-aware clock for diagnostics only. No capture or playback dependencies."""
from delivery_replay import CausalClock


class EpochClock:
    """Generation supplied by lifecycle owner, never inferred from a measurement.

    Stamp the generation and increasing request number at dispatch, not at callback.
    A delayed callback cannot reactivate prior evidence. Every invalidation requires
    two fresh samples. These methods must be called serially by one observer.
    """
    MAX_PENDING_SAMPLES = 16  # source samples at most once per second, 5 s eligibility

    def __init__(self):
        self.clock = CausalClock()
        self.generation = 0
        self.last_request = -1

    def invalidate(self):
        self.generation += 1
        self.last_request = -1
        self.clock.reset("generation_change")
        return self.generation

    def receive(self, generation, request, sample):
        if generation != self.generation:
            self.clock.reasons["wrong_generation"] += 1
            return
        if request <= self.last_request:
            self.clock.reasons["stale_callback"] += 1
            return
        self.last_request = request
        if len(self.clock.samples) >= self.MAX_PENDING_SAMPLES:
            self.clock.reset("sample_limit")
        self.clock.add(sample)

    def bounds(self, generation, host_ns, client_ns):
        if generation != self.generation:
            return None
        return self.clock.estimate(host_ns, client_ns)
