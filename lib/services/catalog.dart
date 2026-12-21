/// One vocabulary for clothing, shared by the Add sheet, Wardrobe filters,
/// Today's style picker, the sample wardrobe and the outfit picker.
///
/// Stored on each piece as `category = "<Type> - <Style>"`.
class Catalog {
  static const types = ['Top', 'T-shirt', 'Hoodie', 'Outerwear', 'Pants', 'Shoes', 'Accessory'];
  static const styles = ['Casual', 'Formal', 'Sporty', 'Minimalist', 'Streetwear'];

  static String typeOf(Map<String, dynamic> item) =>
      (item['category'] ?? '').toString().split(' - ').first.trim(); // "T-shirt" has a hyphen of its own

  static String styleOf(Map<String, dynamic> item) {
    final parts = (item['category'] ?? '').toString().split(' - ');
    return parts.length > 1 ? parts.last.trim() : '';
  }

  /// Older pieces were saved with "Sport"; treat it as "Sporty".
  static String normaliseStyle(String style) => style == 'Sport' ? 'Sporty' : style;

  static List<String> weatherTagsFor(String type) => switch (type) {
        'Hoodie' || 'Outerwear' => ['cold', 'rainy'],
        'Accessory' => ['any'],
        _ => ['warm'],
      };
}
