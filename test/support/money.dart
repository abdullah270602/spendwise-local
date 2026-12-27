/// [words] with every code held to its figure, the way the app writes money:
/// `find.text(joined('PKR 5,600'))`.
String joined(String words) => words.replaceAllMapped(
  RegExp(r'\b([A-Z]{3}) (?=\d)'),
  (match) => '${match[1]}\u00A0',
);
