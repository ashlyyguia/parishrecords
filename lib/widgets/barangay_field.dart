import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/household_provider.dart';

/// "Barangay" input for household forms.
///
/// Offers the admin-managed list (Settings > Barangays, stored in
/// `settings/barangays`) as a dropdown. The chosen name is written into
/// [controller], so forms keep reading `controller.text` as before.
///
/// * A saved value that is no longer on the list stays selectable, so
///   editing an older household never wipes its barangay.
/// * Until the admin sets up a list (or while it can't be loaded) this
///   falls back to a plain text field, so adding a household is never
///   blocked.
class BarangayField extends ConsumerWidget {
  const BarangayField({
    super.key,
    required this.controller,
    this.decoration = const InputDecoration(labelText: 'Barangay'),
    this.required = false,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final bool required;

  String? _validate(String? v) {
    if (!required) return null;
    return (v ?? '').trim().isEmpty ? 'Please select a barangay' : null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final names = ref.watch(barangayListProvider).asData?.value ?? const [];
    if (names.isEmpty) {
      return TextFormField(
        controller: controller,
        decoration: decoration,
        validator: _validate,
      );
    }
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final current = value.text.trim();
        final options = [
          ...names,
          if (current.isNotEmpty && !names.contains(current)) current,
        ];
        return DropdownButtonFormField<String>(
          // Rebuild when the form fills the controller (e.g. edit dialogs).
          key: ValueKey('barangay:$current'),
          initialValue: current.isEmpty ? null : current,
          isExpanded: true,
          decoration: decoration,
          hint: const Text('Select barangay'),
          items: [
            for (final n in options)
              DropdownMenuItem(
                value: n,
                child: Text(n, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => controller.text = v ?? '',
          validator: _validate,
        );
      },
    );
  }
}
