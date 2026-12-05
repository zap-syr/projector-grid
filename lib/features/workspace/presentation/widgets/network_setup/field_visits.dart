import 'package:material_ui/material_ui.dart';

/// Which fields of a Configure dialog the user has visited, so a message
/// about an empty field shows only for a field that was edited or left for
/// another field, or for all of them after an attempt that could not go out.
/// A format message (a colon, too long) shows as soon as there is text.
///
/// Owns the fields' focus nodes, by the name the messages use; the dialog's
/// state calls [dispose] first thing in its own dispose.
class FieldVisits {
  FieldVisits({
    required Iterable<String> fields,
    required this.isActive,
    required this.onChanged,
  }) {
    for (final name in fields) {
      final node = FocusNode();
      focus[name] = node;
      node.addListener(() {
        if (node.hasFocus) {
          _hadFocus.add(name);
          return;
        }
        final lost = _hadFocus.remove(name);
        if (!lost || _disposing || !isActive()) return;
        // Any loss of focus while the fields can be edited leaves the field:
        // a click elsewhere, Tab to a button. [left] is what a message about
        // an unfinished address waits for. A field disabled by a SET loses
        // focus too, which is no visit either.
        var changed = left.add(name);
        // [touched], for a message about an empty field, counts only a move
        // on to another field: focus going to a button, the title bar or the
        // barrier closes or leaves the dialog, and a message flashing during
        // the close fade is noise.
        final next = FocusManager.instance.primaryFocus;
        if (focus.values.contains(next) && touched.add(name)) changed = true;
        if (changed) onChanged();
      });
    }
  }

  /// The focus of each field, by name.
  final Map<String, FocusNode> focus = {};

  /// The fields that have the focus now, so a loss is told from a change
  /// that only notifies.
  final Set<String> _hadFocus = {};

  /// Whether leaving a field counts as a visit (not while a SET is out).
  final bool Function() isActive;

  /// Called when a visit adds a message: the dialog rebuilds.
  final VoidCallback onChanged;

  final Set<String> touched = {};

  /// The fields that were left for another field, as opposed to [touched],
  /// which typing in a field also fills.
  final Set<String> left = {};

  /// A Configure press found something wrong: every message shows.
  bool attempted = false;

  /// Set first thing in dispose: disposing a focused node reports a loss of
  /// focus, which is no visit and must not touch state.
  var _disposing = false;

  /// The user typed in [field].
  void edited(String field) => touched.add(field);

  /// The field that has focus now, if any.
  FocusNode? get focused => focus.values.where((n) => n.hasFocus).firstOrNull;

  /// Whether [field]'s [error] is on screen: a format message as soon as
  /// there is text, an empty-field message only for a visited field or after
  /// an attempt.
  bool messageShows(
    String field,
    String? error,
    TextEditingController controller,
  ) =>
      error != null &&
      (controller.text.isNotEmpty || attempted || touched.contains(field));

  /// [error] when it shows, else null.
  String? shown(
    String field,
    String? error,
    TextEditingController controller,
  ) => messageShows(field, error, controller) ? error : null;

  /// Whether [field]'s [error] is on screen when the message says only that
  /// the field is not finished: not while the field is typed into, but once
  /// it was left, or after an attempt that could not go out.
  bool messageShowsAfterLeave(String field, String? error) =>
      error != null && (attempted || left.contains(field));

  /// The help line under a field or a row of fields.
  static const _messageReserve = 28.0;

  /// Brings [field] into view in the scrolling body, unless it is fully in
  /// view with its message line: scrolling then would only hide what the
  /// user was looking at.
  void scrollIntoView(String field) {
    final context = focus[field]?.context;
    if (context == null) return;
    final box = context.findRenderObject()! as RenderBox;
    final viewport =
        Scrollable.of(context).context.findRenderObject()! as RenderBox;
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    final inView =
        top >= 0 &&
        top + box.size.height + _messageReserve <= viewport.size.height;
    // A little below the top edge, so the message under the field shows too.
    if (!inView) Scrollable.ensureVisible(context, alignment: 0.25);
  }

  void dispose() {
    _disposing = true;
    for (final node in focus.values) {
      node.dispose();
    }
  }
}
