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
    r'\s*(?:(?<!\d),|,(?!\d)|\+|&|\band\b|\bdan\b|\bdengan\b)\s*',
    caseSensitive: false,
  );

  static final RegExp _gramsRegex = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(kg|kilogram|kilograms|g|gr|gram|grams|ml|mililiter|milliliter|milliliters|liter|litre|l)\b',
    caseSensitive: false,
  );

  static final RegExp _bareLargeUnitRegex = RegExp(
    r'\b(kg|kilogram|kilograms|liter|litre)\b',
    caseSensitive: false,
  );

  static final RegExp _portionRegex = RegExp(
    r'(\d+(?:[.,]\d+)?|a|an|sebuah|seporsi|sepiring|sepotong|segelas|sesendok)\s*'
    r'(piring|mangkuk|mangkok|porsi|potong|lembar|butir|sdm|sdt|spoon|tbsp|tsp|gelas|cup|cups|slice|slices|bowl|piece|pieces|buah|bungkus|biji|keping|saset|sachet|botol|kotak)\b',
    caseSensitive: false,
  );

  static final RegExp _barePortionUnitRegex = RegExp(
    r'\b(piring|mangkuk|mangkok|porsi|potong|lembar|butir|sdm|sdt|spoon|tbsp|tsp|gelas|cup|cups|slice|slices|bowl|piece|pieces|buah|bungkus|biji|keping|saset|sachet|botol|kotak)\b',
    caseSensitive: false,
  );

  static final RegExp _leadingCountRegex = RegExp(
    r'^(\d+(?:[.,]\d+)?)\s+(.+)$',
  );

  // Bare trailing count like "sosis so nice 10" or "telur 3"
  static final RegExp _trailingCountRegex = RegExp(
    r'^(.+?)\s+(\d+(?:[.,]\d+)?)$',
  );

  // Words that indicate a trailing number is part of the product name rather
  // than a quantity (e.g. "teh 2 in 1", "kopi 3 in 1", "mie level 3", "no 1").
  static final RegExp _nonCountBeforeNumberRegex = RegExp(
    r'(?:^|\s)(?:in|of|no\.?|#|level|lvl|grade|type|step|stage|ke|plus|x|v)\s*$',
    caseSensitive: false,
  );

  static final RegExp _slashFractionRegex = RegExp(
    r'(?<!\d)(\d+)\s*/\s*(\d+)(?!\d)',
  );

  static final List<(RegExp, double)> _wordFractions = [
    (RegExp(r'\b(tiga\s+perempat|three[\s-]+quarters?)\b', caseSensitive: false), 0.75),
    (RegExp(r'\b(dua\s+pertiga|two[\s-]+thirds?)\b', caseSensitive: false), 2.0 / 3.0),
    (RegExp(r'\b(seperempat|a\s+quarter|one\s+quarter|quarter)\b', caseSensitive: false), 0.25),
    (RegExp(r'\b(setengah|separuh|separo|a\s+half|one\s+half|half)\b', caseSensitive: false), 0.5),
    (RegExp(r'\b(sepertiga|a\s+third|one\s+third)\b', caseSensitive: false), 1.0 / 3.0),
    (RegExp(r'\b(seperlima|one\s+fifth)\b', caseSensitive: false), 0.2),
    (RegExp(r'\b(seperdelapan|one\s+eighth)\b', caseSensitive: false), 0.125),
    (RegExp(r'¼'), 0.25),
    (RegExp(r'½'), 0.5),
    (RegExp(r'¾'), 0.75),
    (RegExp(r'⅓'), 1.0 / 3.0),
    (RegExp(r'⅔'), 2.0 / 3.0),
  ];

  static final RegExp _leadingFillerRegex = RegExp(
    r'^(?:'
    r'kayaknya|kayanya|sepertinya|rasanya|mungkin|tadi|barusan|baru\s+aja|baru\s+saja|'
    r'aku|saya|gue|gw|habis|abis|udah|sudah|baru|lagi|'
    r'makan|minum|mengkonsumsi|konsumsi|nyemil|ngemil|'
    r'i\s+think\s+i|i\s+just|i\s+ate|i\s+drank|i\s+had|just\s+ate|just\s+drank|just\s+had|'
    r'ate|drank|had|eating|drinking|i'
    r')\b[\s,]*',
    caseSensitive: false,
  );

  static final RegExp _trailingFillerRegex = RegExp(
    r'[\s,]*(?:\b(?:deh|sih|dong|ya|yah|nih|tuh|kok|lah|aja|saja|doang|tadi|barusan|kayaknya|kayanya|please|thanks)\b|[.!?])+$',
    caseSensitive: false,
  );

  static String _stripConversationalFillers(String text) {
    var out = text.trim();
    // Repeatedly strip leading conversational words (e.g. "kayaknya aku baru aja minum ...")
    while (true) {
      final next = out.replaceFirst(_leadingFillerRegex, '').trim();
      if (next == out || next.isEmpty) break;
      out = next;
    }
    // Strip trailing filler particles ("... deh", "... aja", etc.)
    out = out.replaceFirst(_trailingFillerRegex, '').trim();
    return out;
  }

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
    var working = _stripConversationalFillers(segment);
    double? grams;
    double? quantity;
    String? unit;
    double? fraction;

    // 1. Detect fraction words or slash fractions (e.g. "seperempat", "setengah", "1/4", "half")
    for (final (pattern, value) in _wordFractions) {
      final m = pattern.firstMatch(working);
      if (m != null) {
        fraction = value;
        working = working.replaceRange(m.start, m.end, ' ');
        break;
      }
    }
    if (fraction == null) {
      final slashMatch = _slashFractionRegex.firstMatch(working);
      if (slashMatch != null) {
        final numVal = double.tryParse(slashMatch.group(1)!);
        final denVal = double.tryParse(slashMatch.group(2)!);
        if (numVal != null && denVal != null && denVal > 0 && numVal > 0) {
          fraction = numVal / denVal;
          working = working.replaceRange(slashMatch.start, slashMatch.end, ' ');
        }
      }
    }

    // 2. Detect explicit grams / ml / liter / kg
    final gramsMatch = _gramsRegex.firstMatch(working);
    if (gramsMatch != null) {
      final rawNum =
          double.tryParse(gramsMatch.group(1)!.replaceAll(',', '.'));
      final unitStr = gramsMatch.group(2)!.toLowerCase();
      final isThousandUnit = unitStr == 'l' ||
          unitStr == 'liter' ||
          unitStr == 'litre' ||
          unitStr == 'kg' ||
          unitStr == 'kilogram' ||
          unitStr == 'kilograms';
      if (rawNum != null) {
        final baseGrams = isThousandUnit ? rawNum * 1000.0 : rawNum;
        grams = fraction != null ? baseGrams * fraction : baseGrams;
      }
      working = working.replaceRange(gramsMatch.start, gramsMatch.end, ' ');
    } else if (fraction != null && _bareLargeUnitRegex.hasMatch(working)) {
      // e.g. "setengah liter susu" or "1/4 kg ayam"
      final bareUnit = _bareLargeUnitRegex.firstMatch(working)!;
      grams = fraction * 1000.0;
      working = working.replaceRange(bareUnit.start, bareUnit.end, ' ');
    } else {
      final portionMatch = _portionRegex.firstMatch(working);
      if (portionMatch != null) {
        final rawQty = portionMatch.group(1)!.toLowerCase();
        final baseQty = double.tryParse(rawQty.replaceAll(',', '.')) ?? 1.0;
        quantity = fraction != null ? baseQty * fraction : baseQty;
        unit = _normalizeUnit(portionMatch.group(2)!.toLowerCase());
        working =
            working.replaceRange(portionMatch.start, portionMatch.end, ' ');
      } else if (fraction != null && _barePortionUnitRegex.hasMatch(working)) {
        // e.g. "setengah piring nasi" or "seperempat botol susu"
        final barePortion = _barePortionUnitRegex.firstMatch(working)!;
        quantity = fraction;
        unit = _normalizeUnit(barePortion.group(1)!.toLowerCase());
        working = working.replaceRange(barePortion.start, barePortion.end, ' ');
      } else {
        // Bare leading count like "2 roti bondy"
        final leadMatch = _leadingCountRegex.firstMatch(working.trim());
        if (leadMatch != null) {
          final baseQty =
              double.tryParse(leadMatch.group(1)!.replaceAll(',', '.'));
          quantity = (baseQty != null && fraction != null)
              ? baseQty * fraction
              : baseQty;
          working = leadMatch.group(2)!.trim();
        } else {
          // Bare trailing count like "sosis so nice 10" or "telur 3",
          // while preserving product names like "teh 2 in 1", "kopi 3 in 1",
          // "mie level 3", or "7up".
          final trailMatch = _trailingCountRegex.firstMatch(working.trim());
          final trailPrefix = trailMatch?.group(1)?.trim() ?? '';
          final trailQty = trailMatch != null
              ? double.tryParse(trailMatch.group(2)!.replaceAll(',', '.'))
              : null;
          if (trailMatch != null &&
              trailQty != null &&
              trailQty >= 0.25 &&
              trailQty <= 99 &&
              !_nonCountBeforeNumberRegex.hasMatch(trailPrefix)) {
            quantity = fraction != null ? trailQty * fraction : trailQty;
            working = trailPrefix;
          } else if (fraction != null) {
            // Fraction of default portion, e.g. "setengah martabak"
            quantity = fraction;
          }
        }
      }
    }

    working = working
        .replaceAll(RegExp(r'\b(of|a|an|dari)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    working = _stripConversationalFillers(working);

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
