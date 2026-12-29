import 'controller_navigation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

abstract final class SettingsStyle {
  static const inset = 16.0;
  static const touch = 48.0;
  static const toolbar = 56.0;
  static const rowPadding = 10.0;
  static const descriptionGap = 4.0;
  static const headingGap = 8.0;
  static const sectionGap = 20.0;
  static const trailingGap = 12.0;

  static const title = TextStyle(fontSize: 16, fontWeight: FontWeight.w500);
  static const radio = TextStyle(fontSize: 16, fontWeight: FontWeight.w400);
  static const toolbarTitle = TextStyle(fontSize: 20, fontWeight: FontWeight.w600);
  static TextStyle heading(BuildContext context) => TextStyle(
      fontSize: 14, fontWeight: FontWeight.w500,
      color: Theme.of(context).colorScheme.onSurfaceVariant);
  static TextStyle supporting(BuildContext context, {double size = 13}) =>
      TextStyle(fontSize: size, fontWeight: FontWeight.w400,
          color: Theme.of(context).colorScheme.onSurfaceVariant);
  static TextStyle number(BuildContext context) => TextStyle(
      fontSize: 16, fontWeight: FontWeight.w600,
      color: Theme.of(context).colorScheme.primary);
  static ButtonStyle segmented(BuildContext context) => SegmentedButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size(0, touch),
    textStyle: Theme.of(context).textTheme.bodyLarge!.merge(radio),
  );
}

class SettingsDivider extends StatelessWidget {
  const SettingsDivider({super.key});

  @override
  Widget build(BuildContext context) => const Divider(height: 1, thickness: 1);
}

class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key, required this.title, this.description, this.leading,
    this.trailing, this.onTap, this.enabled = true, this.radio = false,
  });

  final String title;
  final String? description;
  final Widget? leading, trailing;
  final VoidCallback? onTap;
  final bool enabled, radio;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ControllerFocusTarget(inset: 4, encloseRow: true, child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SettingsStyle.touch),
          child: Row(children: [
              if (leading != null) ...[
                leading!, const SizedBox(width: SettingsStyle.trailingGap),
              ],
              Expanded(child: Padding(
                padding: const EdgeInsets.symmetric(vertical: SettingsStyle.rowPadding),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: (radio ? SettingsStyle.radio : SettingsStyle.title)
                      .copyWith(color: enabled ? colors.onSurface : Theme.of(context).disabledColor)),
                  if (description?.isNotEmpty == true) ...[
                    const SizedBox(height: SettingsStyle.descriptionGap),
                    Text(description!, style: SettingsStyle.supporting(context)),
                  ],
                ],
              ))),
              if (trailing != null) ...[
                const SizedBox(width: SettingsStyle.trailingGap), trailing!,
              ],
            ]),
        ),
      ),
    ));
  }
}

class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({super.key, required this.title, this.description,
    required this.value, required this.onChanged});

  final String title;
  final String? description;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      toggled: value, enabled: onChanged != null,
      child: SettingsRow(title: title, description: description,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        trailing: ExcludeSemantics(
          child: IgnorePointer(child: Switch(
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            value: value, onChanged: onChanged,
          )),
        ),
      ),
    ),
  );
}

class SettingsRadio extends StatelessWidget {
  const SettingsRadio({super.key, required this.title, this.description,
    required this.selected, required this.onTap});

  final String title;
  final String? description;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      checked: selected, inMutuallyExclusiveGroup: true, enabled: onTap != null,
      child: SettingsRow(title: title, description: description, radio: true,
        onTap: onTap, enabled: onTap != null,
        trailing: Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off,
          color: onTap == null
              ? Theme.of(context).disabledColor
              : selected ? colors.primary : colors.onSurfaceVariant,
          size: 21,
        ),
      ),
    );
  }
}

Iterable<Widget> settingsSeparated(List<Widget> rows) sync* {
  for (var i = 0; i < rows.length; i++) {
    if (i != 0) yield const SettingsDivider();
    yield rows[i];
  }
}

class EchoThemePreference extends InheritedWidget {
  const EchoThemePreference({super.key, required this.light, required this.onChanged,
    required super.child});

  final bool light;
  final ValueChanged<bool> onChanged;

  static EchoThemePreference? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<EchoThemePreference>();

  @override
  bool updateShouldNotify(EchoThemePreference oldWidget) => oldWidget.light != light;
}

class EchoLightModeSetting extends StatelessWidget {
  const EchoLightModeSetting({super.key});

  @override
  Widget build(BuildContext context) {
    final preference = EchoThemePreference.maybeOf(context);
    return SettingsSwitch(title: 'Light mode',
      value: preference?.light ?? false, onChanged: preference?.onChanged);
  }
}

/// Inline number entry used by slider rows, with room for the unit and draft.
class SettingsSliderEntry extends StatelessWidget {
  const SettingsSliderEntry({
    super.key,
    required this.title,
    required this.unit,
    required this.controller,
    required this.focus,
    required this.enabled,
    required this.onSubmitted,
    this.onControllerDismiss,
    this.description,
    this.error,
    this.signed = false,
    this.inputFormatters,
    this.fieldKey,
  });

  final String title, unit;
  final String? description, error;
  final TextEditingController controller;
  final FocusNode focus;
  final bool enabled, signed;
  final VoidCallback onSubmitted;
  final VoidCallback? onControllerDismiss;
  final List<TextInputFormatter>? inputFormatters;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LayoutBuilder(builder: (context, bounds) => Row(children: [
        Expanded(child: Text(title, style: SettingsStyle.title)),
        const SizedBox(width: SettingsStyle.trailingGap),
        SizedBox(
          width: (bounds.maxWidth * .45).clamp(0.0, 118.0).toDouble(),
          child: ControllerTextField(
            shortcut: 'X',
            fieldKey: fieldKey,
            controller: controller,
            focusNode: focus,
            enabled: enabled,
            style: SettingsStyle.number(context),
            keyboardType: TextInputType.numberWithOptions(decimal: true, signed: signed),
            inputFormatters: inputFormatters,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.all(24),
            decoration: InputDecoration(
              constraints: const BoxConstraints(minHeight: SettingsStyle.touch),
              labelText: unit.isEmpty ? 'Value' : unit,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            ),
            onSubmitted: (_) => onSubmitted(),
            onControllerDismiss: onControllerDismiss,
          ),
        ),
      ])),
      if (description?.isNotEmpty == true) ...[
        const SizedBox(height: SettingsStyle.descriptionGap),
        Text(description!, style: SettingsStyle.supporting(context)),
      ],
      if (error != null) ...[
        const SizedBox(height: SettingsStyle.descriptionGap),
        Semantics(
          liveRegion: true,
          child: Text(error!, style: SettingsStyle.supporting(context).copyWith(
            color: Theme.of(context).colorScheme.error,
          )),
        ),
      ],
    ],
  );
}
