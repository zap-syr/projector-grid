import 'package:flutter/services.dart';

import '../../../domain/command_library/library_entry.dart';

/// What a field for a number of [kind] lets in: digits, a minus sign only for
/// a range that goes below zero, and a point or a comma only for decimals.
TextInputFormatter valueNumberFormatter(ValueKind kind) {
  final whole = [
    kind.text(kind.min.abs()),
    kind.text(kind.max.abs()),
  ].map((s) => s.split('.').first.length).reduce((a, b) => a > b ? a : b);
  final sign = kind.min < 0 ? '-?' : '';
  final fraction = kind.decimals > 0 ? '([.,]\\d{0,${kind.decimals}})?' : '';
  final allowed = RegExp('^$sign\\d{0,$whole}$fraction\$');
  return TextInputFormatter.withFunction(
    (old, next) => allowed.hasMatch(next.text) ? next : old,
  );
}
