import 'package:shared_preferences/shared_preferences.dart';

import 'resolution_fields.dart';

enum DemoSetting {
  resolution('Resolution', ['1080p', '1440p', '2160p'], '1440p'),
  refreshRate('Refresh rate', ['30 Hz', '60 Hz', '120 Hz'], '60 Hz'),
  bitrate('Bitrate', ['20 Mbps', '50 Mbps', '100 Mbps', '150 Mbps'], '50 Mbps');

  const DemoSetting(this.label, this.options, this.defaultValue);

  final String label;
  final List<String> options;
  final String defaultValue;

  bool accepts(String value) =>
      options.contains(value) ||
      (this == resolution && parseCustomResolution(value) != null) ||
      (this == refreshRate && _positiveValue(value, ' Hz')) ||
      (this == bitrate && _positiveValue(value, ' Mbps'));

  static bool _positiveValue(String value, String unit) {
    if (!value.endsWith(unit)) return false;
    final amount = num.tryParse(value.substring(0, value.length - unit.length));
    return amount != null && amount.isFinite && amount > 0;
  }
}

class DemoSettings {
  Future<String?> read(String key) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return preferences.getString('echo.demo.$key');
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String key, String? value) async {
    final name = 'echo.demo.$key';
    final preferences = await SharedPreferences.getInstance();
    final saved = value == null
        ? await preferences.remove(name)
        : await preferences.setString(name, value);
    if (!saved) throw StateError('Could not write $name');
  }
}
