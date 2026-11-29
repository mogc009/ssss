import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/engine/engine.dart';

class VaultItem {
  final String id, title, path;
  final bool audio;
  final String? thumbnail;
  const VaultItem({required this.id, required this.title, required this.path, required this.audio, this.thumbnail});

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'path': path, 'audio': audio, 'thumbnail': thumbnail};
  factory VaultItem.fromJson(Map<String, dynamic> j) => VaultItem(
        id: j['id'] as String,
        title: j['title'] as String,
        path: j['path'] as String,
        audio: j['audio'] as bool,
        thumbnail: j['thumbnail'] as String?,
      );
}

class VaultState {
  final bool loaded;
  final bool hasPin;
  final List<VaultItem> items;
  const VaultState({this.loaded = false, this.hasPin = false, this.items = const []});
}

class VaultNotifier extends StateNotifier<VaultState> {
  VaultNotifier() : super(const VaultState()) {
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('vault_items');
    final items = raw == null
        ? <VaultItem>[]
        : (jsonDecode(raw) as List).map((e) => VaultItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    state = VaultState(loaded: true, hasPin: p.getString('vault_hash') != null, items: items);
  }

  Future<void> _saveItems() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('vault_items', jsonEncode(state.items.map((e) => e.toJson()).toList()));
  }

  String _hash(String salt, String pin) => sha256.convert(utf8.encode('$salt:$pin')).toString();

  Future<void> setPin(String pin) async {
    final p = await SharedPreferences.getInstance();
    final salt = DateTime.now().microsecondsSinceEpoch.toString();
    await p.setString('vault_salt', salt);
    await p.setString('vault_hash', _hash(salt, pin));
    state = VaultState(loaded: true, hasPin: true, items: state.items);
  }

  Future<bool> check(String pin) async {
    final p = await SharedPreferences.getInstance();
    final salt = p.getString('vault_salt');
    final h = p.getString('vault_hash');
    if (salt == null || h == null) return false;
    return _hash(salt, pin) == h;
  }

  Future<void> add(VaultItem item) async {
    state = VaultState(loaded: true, hasPin: state.hasPin, items: [item, ...state.items]);
    await _saveItems();
  }

  Future<void> restore(VaultItem item) async {
    await Engine.vaultRestore(item.path);
    state = VaultState(loaded: true, hasPin: state.hasPin, items: state.items.where((e) => e.id != item.id).toList());
    await _saveItems();
  }

  Future<void> delete(VaultItem item) async {
    try {
      await Engine.vaultDelete(item.path);
    } catch (_) {}
    state = VaultState(loaded: true, hasPin: state.hasPin, items: state.items.where((e) => e.id != item.id).toList());
    await _saveItems();
  }
}

final vaultProvider = StateNotifierProvider<VaultNotifier, VaultState>((ref) => VaultNotifier());
