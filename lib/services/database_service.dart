import 'package:supabase_flutter/supabase_flutter.dart';

import 'style_profile.dart';

/// Thrown when a write needs an account but nobody is signed in.
class NotSignedInException implements Exception {
  const NotSignedInException();
  @override
  String toString() => 'Sign in to save your changes.';
}

class DatabaseService {
  /// True when a real account is signed in (guests can browse but not save).
  static bool get isSignedIn => client.auth.currentUser != null;

  static final client = Supabase.instance.client;

  // ─── Profile Logic ─────────────────────────────────────────────────────────

  /// A guest's own settings, kept in memory until the app closes.
  static final _guest = <String, dynamic>{};

  /// Fetch user profile
  Future<Map<String, dynamic>?> getProfile() async {
    final user = client.auth.currentUser;
    if (user == null) return {..._guest};

    final response = await client
        .from('profiles')
        .select()
        .eq('id', user.id)
        .maybeSingle();
    // The database fills this in for new accounts; nobody chose it.
    if (response?['location'] == 'Seattle, WA') return {...response!, 'location': null};
    return response;
  }

  /// Update user profile settings
  Future<void> updateProfile({
    String? fullName,
    double? tempSensitivity,
    String? tempUnit,
    String? location,
  }) async {
    final updates = {
      if (fullName != null) 'full_name': fullName,
      if (tempSensitivity != null) 'temp_sensitivity': tempSensitivity,
      if (tempUnit != null) 'temp_unit': tempUnit,
      if (location != null) 'location': location,
      'updated_at': DateTime.now().toIso8601String(),
    };

    final user = client.auth.currentUser;
    if (user == null) return _guest.addAll(updates);
    await client.from('profiles').update(updates).eq('id', user.id);
  }

  Future<StyleProfile?> getStyle() async => StyleProfile.fromRow(await getProfile());

  /// Moves a style made as a guest to the account just signed in to, unless the
  /// account has its own. True when the account ends up with one.
  Future<bool> bringGuestStyle() async {
    if (await getStyle() != null) return true;
    final mine = StyleProfile.fromRow(_guest);
    if (mine == null) return false;
    await saveStyle(mine);
    _guest.clear();
    return true;
  }

  /// Saves the style words (never a photo); null forgets them. Throws when
  /// nothing was stored.
  Future<void> saveStyle(StyleProfile? style) async {
    final user = client.auth.currentUser;
    if (user == null) return _guest.addAll(style?.toRow() ?? StyleProfile.emptyRow);
    final saved = await client
        .from('profiles')
        .update({...(style?.toRow() ?? StyleProfile.emptyRow), 'updated_at': DateTime.now().toIso8601String()})
        .eq('id', user.id)
        .select('id');
    if (saved.isEmpty) throw StateError('no profile row');
  }

  // ─── Clothes Logic ─────────────────────────────────────────────────────────

  /// Fetch all clothes for the current user
  Future<List<Map<String, dynamic>>> getClothes() async {
    final user = client.auth.currentUser;
    if (user == null) return [];

    final response = await client
        .from('clothes')
        .select()
        .eq('user_id', user.id)
        .order('created_at', ascending: false);
    
    return List<Map<String, dynamic>>.from(response);
  }

  /// Add a new clothing item
  Future<void> addCloth({
    required String name,
    required String category,
    String? imageUrl,
    String? imageCredit,
    String? imageSource,
    List<String> weatherTags = const [],
  }) async {
    final user = client.auth.currentUser;
    if (user == null) throw const NotSignedInException();

    await client.from('clothes').insert({
      'user_id': user.id,
      'name': name,
      'category': category,
      'image_url': imageUrl,
      'image_credit': ?imageCredit,
      'image_source': ?imageSource,
      'weather_tags': weatherTags,
    });
  }

  /// Delete a clothing item
  Future<void> deleteCloth(String id) async {
    if (client.auth.currentUser == null) throw const NotSignedInException();
    await client.from('clothes').delete().eq('id', id);
  }

  /// Seed initial wardrobe with 30+ varied items
  Future<void> seedWardrobe() async {
    final user = client.auth.currentUser;
    if (user == null) throw const NotSignedInException();

    final items = [
      // TOPS
      {'name': 'Classic White T-shirt', 'category': 'Top - Minimalist', 'url': 'https://images.unsplash.com/photo-1521572163474-6864f9cf17ab?q=80&w=800'},
      {'name': 'Black Crewneck Sweater', 'category': 'Top - Minimalist', 'url': 'https://images.unsplash.com/photo-1614676471928-2ed0ad1061a4?q=80&w=800'},
      {'name': 'Denim Jacket', 'category': 'Top - Casual', 'url': 'https://images.unsplash.com/photo-1576871333020-2219bc04ad84?q=80&w=800'},
      {'name': 'Grey Hoodie', 'category': 'Top - Sporty', 'url': 'https://images.unsplash.com/photo-1556821840-3a63f95609a7?q=80&w=800'},
      {'name': 'Navy Polo Shirt', 'category': 'Top - Casual', 'url': 'https://images.unsplash.com/photo-1581655353564-df123a1eb820?q=80&w=800'},
      {'name': 'White Linen Shirt', 'category': 'Top - Formal', 'url': 'https://images.unsplash.com/photo-1598033129183-c4f50c7176c8?q=80&w=800'},
      {'name': 'Rain Jacket', 'category': 'Top - Sporty', 'url': 'https://images.unsplash.com/photo-1544923246-77307dd654ca?q=80&w=800'},
      {'name': 'Leather Jacket', 'category': 'Top - Streetwear', 'url': 'https://images.unsplash.com/photo-1551028719-00167b16eac5?q=80&w=800'},
      {'name': 'Flannel Shirt', 'category': 'Top - Casual', 'url': 'https://images.unsplash.com/photo-1578932750294-f5075e85f44a?q=80&w=800'},
      {'name': 'Graphic Oversized Tee', 'category': 'Top - Streetwear', 'url': 'https://images.unsplash.com/photo-1503342217505-b0a15ec3261c?q=80&w=800'},

      // PANTS COLLECTION (EXAPNDED)
      {'name': 'Slim Fit Chinos', 'category': 'Pants - Minimalist', 'url': 'https://images.unsplash.com/photo-1473966968600-fa804b868cca?q=80&w=800'},
      {'name': 'Classic Blue Jeans', 'category': 'Pants - Casual', 'url': 'https://images.unsplash.com/photo-1542272604-787c3835535d?q=80&w=800'},
      {'name': 'Black Cargo Pants', 'category': 'Pants - Streetwear', 'url': 'https://images.unsplash.com/photo-1624378439575-d8705ad7ae80?q=80&w=800'},
      {'name': 'Grey Joggers', 'category': 'Pants - Sporty', 'url': 'https://images.unsplash.com/photo-1552902865-b72c031ac5ea?q=80&w=800'},
      {'name': 'Khaki Shorts', 'category': 'Pants - Casual', 'url': 'https://images.unsplash.com/photo-1591195853828-11db59a44f6b?q=80&w=800'},
      {'name': 'Formal Trousers', 'category': 'Pants - Formal', 'url': 'https://images.unsplash.com/photo-1594932224828-b4b05a832974?q=80&w=800'},
      {'name': 'Linen Summer Pants', 'category': 'Pants - Minimalist', 'url': 'https://images.unsplash.com/photo-1506630448388-4e683c67ddb0?q=80&w=800'},
      {'name': 'Raw Denim Jeans', 'category': 'Pants - Minimalist', 'url': 'https://images.unsplash.com/photo-1541099649105-f69ad21f3246?q=80&w=800'},
      {'name': 'Techwear Joggers', 'category': 'Pants - Streetwear', 'url': 'https://images.unsplash.com/photo-1621236300299-c3429a9dd659?q=80&w=800'},
      {'name': 'Corduroy Trousers', 'category': 'Pants - Casual', 'url': 'https://images.unsplash.com/photo-1582552938357-32b906df40cb?q=80&w=800'},

      // SHOES
      {'name': 'White Sneakers', 'category': 'Shoes - Minimalist', 'url': 'https://images.unsplash.com/photo-1560769629-975ec94e6a86?q=80&w=800'},
      {'name': 'Brown Leather Boots', 'category': 'Shoes - Casual', 'url': 'https://images.unsplash.com/photo-1638247025967-b4e38f787b76?q=80&w=800'},
      {'name': 'Black Running Shoes', 'category': 'Shoes - Sporty', 'url': 'https://images.unsplash.com/photo-1542291026-7eec264c27ff?q=80&w=800'},
      {'name': 'Casual Loafers', 'category': 'Shoes - Formal', 'url': 'https://images.unsplash.com/photo-1533867617858-e7b97e060509?q=80&w=800'},
      {'name': 'Summer Sandals', 'category': 'Shoes - Casual', 'url': 'https://images.unsplash.com/photo-1603487742131-4160ec999306?q=80&w=800'},

      // ACCESSORIES
      {'name': 'Black Umbrella', 'category': 'Accessory', 'url': 'https://images.unsplash.com/photo-1517677208171-0bc6725a3e60?q=80&w=800'},
      {'name': 'Sunglasses', 'category': 'Accessory', 'url': 'https://images.unsplash.com/photo-1511499767390-a73359580bc1?q=80&w=800'},
      {'name': 'Knitted Beanie', 'category': 'Accessory', 'url': 'https://images.unsplash.com/photo-1576871333020-2219bc04ad84?q=80&w=800'},
      {'name': 'Winter Scarf', 'category': 'Accessory', 'url': 'https://images.unsplash.com/photo-1520903920243-00d872a2d1c9?q=80&w=800'},
      {'name': 'Baseball Cap', 'category': 'Accessory', 'url': 'https://images.unsplash.com/photo-1588850561407-ed78c282e89b?q=80&w=800'},
    ];

    // One batched insert instead of 30 round trips.
    await client.from('clothes').insert([
      for (final item in items)
        {
          'user_id': user.id,
          'name': item['name'],
          'category': item['category'],
          'image_url': item['url'],
          'weather_tags': [item['category']!.toLowerCase()],
        },
    ]);
  }
}
