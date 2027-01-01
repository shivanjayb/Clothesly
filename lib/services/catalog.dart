/// One vocabulary for clothing, shared by the Add sheet, Wardrobe filters,
/// Today's occasions, the sample wardrobe and the outfit pickers.
///
/// Stored on each piece as `category = "<Type> - <Style>"`.
class Catalog {
  static const types = [
    'Top', 'T-shirt', 'Hoodie', 'Outerwear', 'Pants', 'Dress', 'Traditional', 'Shoes', 'Accessory', //
  ];
  static const styles = ['Casual', 'Formal', 'Sporty', 'Minimalist', 'Streetwear'];

  static String typeOf(Map<String, dynamic> item) =>
      (item['category'] ?? '').toString().split(' - ').first.trim(); // "T-shirt" has a hyphen of its own

  static String styleOf(Map<String, dynamic> item) {
    final parts = (item['category'] ?? '').toString().split(' - ');
    return parts.length > 1 ? parts.last.trim() : '';
  }

  /// Older pieces were saved with "Sport"; treat it as "Sporty".
  static String normaliseStyle(String style) => style == 'Sport' ? 'Sporty' : style;

  /// Where a piece comes when an outfit is read from top to toe. Traditional
  /// tops and bottoms share a place, because their type doesn't say which.
  static int wornOrder(Map<String, dynamic> item) => switch (typeOf(item)) {
        'Pants' => 1,
        'Outerwear' => 2,
        'Shoes' => 3,
        'Accessory' => 4,
        _ => 0,
      };

  static List<String> weatherTagsFor(String type) => switch (type) {
        'Hoodie' || 'Outerwear' => ['cold', 'rainy'],
        'Accessory' || 'Traditional' => ['any'],
        _ => ['warm'],
      };
}

/// What someone is dressing for, and the wardrobe style that goes with it.
enum Occasion {
  everyday('Everyday', 'Casual'),
  office('Office', 'Formal'),
  formal('Business', 'Formal'),
  college('College', 'Casual'),
  date('Date', 'Minimalist'),
  party('Party', 'Streetwear'),
  wedding('Wedding', 'Formal'),
  festival('Festival', 'Formal'),
  workout('Workout', 'Sporty'),
  travel('Travel', 'Casual');

  final String label, style;
  const Occasion(this.label, this.style);

  bool get dressy => this == office || this == formal || this == wedding;
  bool get traditional => this == wedding || this == festival;
}
