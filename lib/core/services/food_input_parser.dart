/// Parses free-form food input (English & Indonesian) into individual item specs.
///
/// Keeps "dengan" as a separator so "2 roti bondy bakar dengan keju" logs as
/// ONE meal card with 2 items, and parses bare leading counts like "2 roti...".
class ParsedFoodItem {
  const ParsedFoodItem({
    required this.rawSegment,
    required this.query,
    this.grams,
    this.quantity,
    this.unit,
  });

  final String rawSegment;
  final String query;
  final double? grams;
  final double? quantity;
  final String? unit;

  bool get hasAmount => grams != null || (quantity != null && unit != null);
}

abstract final class FoodInputParser {
  static final RegExp _splitRegex = RegExp(
    r'\s*(?:,|\+|&|\band\b|\bdan\b|\bdengan\b)\s*',
    caseSensitive: false,
  );

  static final RegExp _gramsRegex = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(?:g|gr|gram|grams|ml|mililiter|milliliter|milliliters|liter|litre)\b',
    caseSensitive: false,
  );

  static final RegExp _portionRegex = RegExp(
    r'(\d+(?:[.,]\d+)?|a|an|sebuah|seporsi|sepiring|sepotong|segelas|sesendok)\s*'
    r'(piring|mangkuk|mangkok|porsi|potong|lembar|butir|sdm|sdt|spoon|tbsp|tsp|gelas|cup|cups|slice|slices|bowl|piece|pieces|buah|bungkus|biji)\b',
    caseSensitive: false,
  );

  static final RegExp _leadingCountRegex = RegExp(
    r'^(\d+(?:[.,]\d+)?)\s+(.+)$',
  );

  static List<ParsedFoodItem> parse(String input) {
    final segments = input
        .split(_splitRegex)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return segments
        .map(_parseSegment)
        .where((i) => i.query.isNotEmpty)
        .toList();
  }

  static ParsedFoodItem _parseSegment(String segment) {
    var working = segment;
    double? grams;
    double? quantity;
    String? unit;

    final gramsMatch = _gramsRegex.firstMatch(working);
    if (gramsMatch != null) {
      final rawNum =
          double.tryParse(gramsMatch.group(1)!.replaceAll(',', '.'));
      final fullUnit = gramsMatch.group(0)!.toLowerCase();
      final isLiter =
          (fullUnit.contains('liter') || fullUnit.contains('litre')) &&
              !fullUnit.contains('mili') &&
              !fullUnit.contains('milli');
      grams = rawNum != null ? (isLiter ? rawNum * 1000.0 : rawNum) : null;
      working = working.replaceRange(gramsMatch.start, gramsMatch.end, ' ');
    } else {
      final portionMatch = _portionRegex.firstMatch(working);
      if (portionMatch != null) {
        final rawQty = portionMatch.group(1)!.toLowerCase();
        quantity = double.tryParse(rawQty.replaceAll(',', '.')) ?? 1.0;
        unit = _normalizeUnit(portionMatch.group(2)!.toLowerCase());
        working =
            working.replaceRange(portionMatch.start, portionMatch.end, ' ');
      } else {
        // Bare leading count like "2 roti bondy"
        final leadMatch = _leadingCountRegex.firstMatch(working.trim());
        if (leadMatch != null) {
          quantity = double.tryParse(leadMatch.group(1)!.replaceAll(',', '.'));
          working = leadMatch.group(2)!.trim();
        }
      }
    }

    working = working
        .replaceAll(RegExp(r'\b(of|a|an)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return ParsedFoodItem(
      rawSegment: segment,
      query: working.isEmpty ? segment.trim() : working,
      grams: grams,
      quantity: quantity,
      unit: unit,
    );
  }

  static String _normalizeUnit(String raw) {
    return switch (raw) {
      'mangkok' => 'mangkuk',
      'spoon' || 'tbsp' => 'sdm',
      'tsp' => 'sdt',
      'cup' || 'cups' => 'gelas',
      'slice' || 'slices' || 'piece' || 'pieces' || 'lembar' => 'potong',
      'bowl' => 'mangkuk',
      _ => raw,
    };
  }
}
