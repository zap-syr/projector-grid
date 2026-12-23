class CustomCommand {
  final String id;
  final String name;
  final String command;

  const CustomCommand({
    required this.id,
    required this.name,
    required this.command,
  });

  /// OSC-safe slug derived from name.
  /// "House Lights!" → "house-lights"
  String get oscSlug => slugOf(name);

  /// The slug rule on its own, for a name still being typed.
  static String slugOf(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'-+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');

  static final RegExp _hidden = RegExp(
    r'[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]',
    unicode: true,
  );

  /// Whether the name or the command has a character a reader does not see: a
  /// control character, a line or paragraph separator, or one that only steers
  /// how text is drawn. A carriage return ends a command on the wire, so what
  /// comes after it would be a second one.
  bool get hasHiddenCharacters =>
      _hidden.hasMatch(name) || _hidden.hasMatch(command);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'command': command};

  factory CustomCommand.fromJson(Map<String, dynamic> json) => CustomCommand(
    id: json['id'] as String,
    name: json['name'] as String,
    command: json['command'] as String,
  );
}
