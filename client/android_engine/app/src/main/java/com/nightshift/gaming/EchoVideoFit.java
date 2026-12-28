package com.nightshift.gaming;

/** Pixel-space fit shared with Flutter's DisplayGeometry. */
final class EchoVideoFit {
    private EchoVideoFit() {}

    static double[] fit(double width, double height, double aspect, double[] insets,
                        double[][] cutouts, boolean includeCutout, boolean conservative) {
        double[] full = centered(0, 0, width, height, aspect);
        if (includeCutout || insets[0] + insets[1] + insets[2] + insets[3] == 0) {
            return full;
        }
        if (!conservative && cutouts.length != 0) {
            boolean overlaps = false;
            for (double[] cutout : cutouts) {
                if (full[0] < cutout[2] && cutout[0] < full[2] &&
                    full[1] < cutout[3] && cutout[1] < full[3]) {
                    overlaps = true;
                    break;
                }
            }
            if (!overlaps) return full;
        }
        return centered(insets[0], insets[1], width - insets[2], height - insets[3], aspect);
    }

    private static double[] centered(double left, double top, double right, double bottom, double aspect) {
        double width = Math.min(right - left, (bottom - top) * aspect);
        double height = width / aspect;
        double x = (left + right - width) / 2;
        double y = (top + bottom - height) / 2;
        return new double[] { x, y, x + width, y + height };
    }
}
