package com.echostream.client;

import java.io.StringReader;
import org.xmlpull.v1.XmlPullParser;
import org.xmlpull.v1.XmlPullParserFactory;

/** After a Cyberpunk test, only cancel a benchmark still owned by this paired client. */
final class EchoBenchmarkCleanup {
    private EchoBenchmarkCleanup() {}

    interface Status { String read() throws Exception; }
    interface Cancel { boolean expected(String uuid) throws Exception; }

    static String finish(boolean attempted, Status status, Cancel cancel) {
        if (!attempted) return "not_launched";
        try {
            String decision = inspect(status.read());
            if (!"owned".equals(decision)) return decision;
            return cancel.expected(EchoHostBridge.BENCHMARK_UUID) ? "closed" : "unconfirmed";
        } catch (Exception unavailable) {
            return "unconfirmed";
        }
    }

    // The host emits <EchostreamCyberpunkResult/> for an unfinished owned
    // run. A text-only lookup cannot distinguish this from a missing element.
    private static String inspect(String xml) throws Exception {
        XmlPullParser parser = XmlPullParserFactory.newInstance().newPullParser();
        parser.setInput(new StringReader(xml));
        String uuid = null, state = null;
        boolean owner = false, success = false, closedRoot = false;
        for (int event = parser.getEventType(); event != XmlPullParser.END_DOCUMENT; event = parser.next()) {
            if (event == XmlPullParser.END_TAG && parser.getDepth() == 1 &&
                    "root".equals(parser.getName())) closedRoot = true;
            if (event != XmlPullParser.START_TAG) continue;
            String name = parser.getName();
            if (parser.getDepth() == 1) {
                if (success || !"root".equals(name) ||
                        !"200".equals(parser.getAttributeValue(null, "status_code"))) return "unconfirmed";
                success = true;
            } else if (parser.getDepth() == 2) {
                if ("currentgameuuid".equals(name)) {
                    if (uuid != null) return "unconfirmed";
                    uuid = parser.nextText();
                } else if ("state".equals(name)) {
                    if (state != null) return "unconfirmed";
                    state = parser.nextText();
                } else if ("EchostreamCyberpunkResult".equals(name)) {
                    if (owner) return "unconfirmed";
                    String result = parser.nextText();
                    if (!result.isEmpty() && !"complete".equals(result)) return "unconfirmed";
                    owner = true;
                }
            }
        }
        if (!success || !closedRoot || uuid == null) return "unconfirmed";
        if (uuid.isEmpty()) return "SUNSHINE_SERVER_FREE".equals(state) ? "already_idle" : "unconfirmed";
        if (!EchoHostBridge.BENCHMARK_UUID.equals(uuid)) return "different_app";
        return owner ? "owned" : "unconfirmed";
    }
}
