"""Use the same cutout placement fixtures as the Flutter tests."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


@unittest.skipUnless(shutil.which("javac") and shutil.which("java"), "JDK unavailable")
class VideoFitTest(unittest.TestCase):
    def test_shared_placement_fixtures(self):
        embedded = Path(__file__).resolve().parent
        fixture = embedded.parent / "test/fixtures/cutout_fit.csv"
        implementation = (embedded.parent / "android_engine/app/src/main/java"
                          / "com/echostream/client/EchoVideoFit.java")
        with tempfile.TemporaryDirectory() as directory:
            runner = Path(directory) / "Fixture.java"
            runner.write_text("""
package com.echostream.client;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.Arrays;
class Fixture {
    static double[] coords(String value) {
        return Arrays.stream(value.split(":")).mapToDouble(Double::parseDouble).toArray();
    }
    public static void main(String[] args) throws Exception {
        for (String line : Files.readAllLines(Paths.get(args[0]))) {
            if (line.startsWith("#")) continue;
            String[] cells = line.split(",");
            double[][] cutouts = cells[6].equals("-") ? new double[0][] :
                Arrays.stream(cells[6].split("/")).map(Fixture::coords).toArray(double[][]::new);
            double[] actual = EchoVideoFit.fit(Double.parseDouble(cells[0]),
                Double.parseDouble(cells[1]), Double.parseDouble(cells[2]), coords(cells[5]),
                cutouts, cells[3].equals("1"), cells[4].equals("1"));
            double[] expected = coords(cells[7]);
            for (int i = 0; i < 4; i++) {
                if (Math.abs(actual[i] - expected[i]) > .001) {
                    throw new AssertionError(line + " got " + Arrays.toString(actual));
                }
            }
        }
    }
}
""", encoding="utf-8")
            subprocess.run(["javac", "-d", directory, implementation, runner],
                           check=True)
            subprocess.run(["java", "-cp", directory, "com.echostream.client.Fixture", fixture],
                           check=True)
