import '../confirmation_policy.dart';
import 'library_entry.dart';

// Kept apart from the entry so the catalog can be read by a plain Dart
// script (`tool/library_check.dart`), which the confirmation policy's logging
// would not allow.
extension LibraryEntryConfirm on LibraryEntry {
  /// The group that decides whether a send asks first: the command's own
  /// group where it has one (a lens memory load asks like the lens home
  /// does), the panel's group otherwise.
  ConfirmGroup get confirm =>
      confirmGroupOf(commands.first) ?? ConfirmGroup.customCommands;
}
