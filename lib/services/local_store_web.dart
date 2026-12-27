import 'package:shared_preferences/shared_preferences.dart';

Future<String?> readText(String name) async => (await SharedPreferences.getInstance()).getString('store/$name');

Future<void> writeText(String name, String text) async {
  if (!await (await SharedPreferences.getInstance()).setString('store/$name', text)) throw StateError('not stored');
}

Future<void> deleteText(String name) async => (await SharedPreferences.getInstance()).remove('store/$name');
