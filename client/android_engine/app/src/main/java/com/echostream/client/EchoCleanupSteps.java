package com.echostream.client;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Supplier;

/** Owned by one stop operation, passed between workers in sequence. */
final class EchoCleanupSteps {
    interface Step { void execute() throws Exception; }
    final List<String> failures = new ArrayList<>();

    boolean run(String name, Step action) {
        try {
            action.execute();
            return true;
        } catch (Exception | UnsatisfiedLinkError failure) {
            failures.add(name);
            return false;
        }
    }

    Map<String, Object> report(String runId, Supplier<Map<String, Object>> summary) {
        Map<String, Object> result = new HashMap<>();
        if (!run("summary", () -> result.putAll(summary.get()))) {
            result.clear();
            result.put("presentationRunId", runId);
            result.put("frameSummaryStatus", "unavailable");
            result.put("frameTracePublished", false);
        }
        return result;
    }

    void annotate(Map<String, Object> report) {
        if (report != null && !failures.isEmpty()) report.put("cleanupFailures", new ArrayList<>(failures));
    }
}
