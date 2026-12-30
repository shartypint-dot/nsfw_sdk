/// Reads `json[key]` as a [T], throwing [FormatException] otherwise.
T read<T>(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is T) return value;
  throw FormatException('Expected $T for "$key"');
}

/// Looks up an enum value by name, throwing [FormatException] if unknown.
T readEnum<T extends Enum>(List<T> values, Object? name) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  throw FormatException('Unknown ${T.toString()} value');
}
