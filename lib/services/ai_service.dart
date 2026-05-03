import '../services/weather_service.dart';

class RecommendationResult {
  final List<Map<String, dynamic>> items;
  final String reasoning;

  RecommendationResult({required this.items, required this.reasoning});
}

class AIService {
  Future<RecommendationResult> predictClothes({
    required WeatherData weather,
    required List<Map<String, dynamic>> wardrobe,
    String style = 'Casual',
    double sensitivity = 0.5,
  }) async {
    // Simulate real LLM API call
    await Future.delayed(const Duration(milliseconds: 1000));

    if (wardrobe.isEmpty) {
      return RecommendationResult(
        items: [],
        reasoning: "I'd love to help, but your wardrobe is empty! Add some clothes so I can style you.",
      );
    }

    final perceivedTemp = weather.temp + (sensitivity - 0.5) * 10;
    final isCold = perceivedTemp < 18;
    final isRainy = weather.condition.toLowerCase().contains('rain') || weather.rainChance > 40;

    List<Map<String, dynamic>> selected = [];

    // Base Category filtering
    final tops = wardrobe.where((e) => e['category'].toString().toLowerCase().contains('top') || 
                                     e['category'].toString().toLowerCase().contains('t-shirt') ||
                                     e['category'].toString().toLowerCase().contains('hoodie') ||
                                     e['category'].toString().toLowerCase().contains('jacket')).toList();
    final bottoms = wardrobe.where((e) => e['category'].toString().toLowerCase().contains('pants') || 
                                        e['category'].toString().toLowerCase().contains('jeans') ||
                                        e['category'].toString().toLowerCase().contains('shorts')).toList();
    final shoes = wardrobe.where((e) => e['category'].toString().toLowerCase().contains('shoes')).toList();
    final accessories = wardrobe.where((e) => e['category'].toString().toLowerCase().contains('accessory') || 
                                             e['category'].toString().toLowerCase().contains('umbrella')).toList();

    // Style Specific pools
    final filteredTops = tops.where((e) => e['category'].toString().toLowerCase().contains(style.toLowerCase())).toList();
    final filteredBottoms = bottoms.where((e) => e['category'].toString().toLowerCase().contains(style.toLowerCase())).toList();
    final filteredShoes = shoes.where((e) => e['category'].toString().toLowerCase().contains(style.toLowerCase())).toList();

    // Use filtered lists if they exist, otherwise fallback
    final topPool = filteredTops.isNotEmpty ? filteredTops : tops;
    final bottomPool = filteredBottoms.isNotEmpty ? filteredBottoms : bottoms;
    final shoePool = filteredShoes.isNotEmpty ? filteredShoes : shoes;

    // Helper to get random item from list
    Map<String, dynamic>? getRandom(List<Map<String, dynamic>> list) {
      if (list.isEmpty) return null;
      final copy = List<Map<String, dynamic>>.from(list);
      copy.shuffle();
      return copy.first;
    }

    // Pick top based on temp
    if (topPool.isNotEmpty) {
      if (isCold) {
        final warmTops = topPool.where((e) => e['name'].toString().toLowerCase().contains('hoodie') || 
                                              e['name'].toString().toLowerCase().contains('jacket') ||
                                              e['name'].toString().toLowerCase().contains('flannel')).toList();
        final picked = getRandom(warmTops.isNotEmpty ? warmTops : topPool);
        if (picked != null) selected.add(picked);
      } else {
        final lightTops = topPool.where((e) => e['name'].toString().toLowerCase().contains('t-shirt') || 
                                               e['name'].toString().toLowerCase().contains('shirt') ||
                                               e['name'].toString().toLowerCase().contains('vest')).toList();
        final picked = getRandom(lightTops.isNotEmpty ? lightTops : topPool);
        if (picked != null) selected.add(picked);
      }
    }

    // Pick bottom
    final pickedBottom = getRandom(bottomPool);
    if (pickedBottom != null) selected.add(pickedBottom);

    // Pick shoes
    final pickedShoe = getRandom(shoePool);
    if (pickedShoe != null) selected.add(pickedShoe);

    // RAIN LOGIC
    if (isRainy) {
      final rainGear = accessories.where((e) => e['name'].toString().toLowerCase().contains('umbrella') || 
                                               e['name'].toString().toLowerCase().contains('rain')).toList();
      final pickedRain = getRandom(rainGear);
      if (pickedRain != null) selected.add(pickedRain);
    }

    String reasoning = "As your AI Stylist, I've selected a **$style** outfit for you. ";
    reasoning += "Today in ${weather.cityName}, it's ${weather.condition} (${weather.temp}°C). ";
    
    if (isRainy) {
      reasoning += "With a ${weather.rainChance.toStringAsFixed(0)}% chance of rain, I've included an umbrella. ";
    }
    
    if (isCold) {
      reasoning += "Since you're sensitive to cold, I picked a warmer **$style** layering option. ";
    } else {
      reasoning += "It's warm out, so I went with breathable **$style** fabrics. ";
    }

    return RecommendationResult(items: selected, reasoning: reasoning);
  }
}
