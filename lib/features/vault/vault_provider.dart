import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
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
  final int digits;
  final List<VaultItem> items;
  const VaultState({this.loaded = false, this.hasPin = false, this.digits=6, this.items = const []});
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
    final paths=await channel.invokeListMethod<String>('vaultPaths') ?? [];
    final known=items.map((i)=>i.path).toSet();
    items.removeWhere((item)=>!paths.contains(item.path));
    for(final path in paths.where((path)=>!known.contains(path))) {
      final name=path.split('/').last;
      items.add(VaultItem(id:path,title:name.replaceFirst(RegExp(r'^\d+_'),''),path:path,
        audio:RegExp(r'\.(mp3|opus|m4a|ogg|wav|flac|aac)$',caseSensitive:false).hasMatch(path)));
    }
    state = VaultState(loaded: true, digits: p.getInt('vault_digits') ?? ((p.containsKey('vault_hash') || p.containsKey('vault_credential')) ? 4 : 6), hasPin: p.containsKey('vault_credential') || p.containsKey('vault_hash'), items: items);
  }

  Future<void> _saveItems() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('vault_items', jsonEncode(state.items.map((e) => e.toJson()).toList()));
  }

  String _hash(String salt, String pin) => sha256.convert(utf8.encode('$salt:$pin')).toString();

  Future<void> setPin(String pin) async {
    final p = await SharedPreferences.getInstance();
    final salt = base64Encode(List.generate(16, (_) => Random.secure().nextInt(256)));
    final hash = await _derive(salt,pin);
    await p.setString('vault_credential',jsonEncode([salt,hash]));
    await p.setInt('vault_digits',pin.length);
    await p.remove('vault_hash');
    await p.remove('vault_salt');
    state = VaultState(loaded: true, hasPin: true, digits:pin.length, items: state.items);
  }

  static const channel=MethodChannel('vidora/engine');
  Future<String> _derive(String salt,String pin) async => (await channel.invokeMethod<String>('derive',{'salt':salt,'pin':pin}))!;
  Future<bool> check(String pin) async {
    final p = await SharedPreferences.getInstance();
    final salt = p.getString('vault_salt');
    final h = p.getString('vault_hash');
    final now=DateTime.now().millisecondsSinceEpoch;
    if(now < (p.getInt('vault_retry') ?? 0)) return false;
    final credential=p.getString('vault_credential');
    final pair=credential==null ? null : jsonDecode(credential) as List;
    final ok=pair!=null ? await _derive(pair[0] as String,pin)==pair[1] : salt!=null && _hash(salt,pin)==h;
    if(ok) {
      if(pair==null) await setPin(pin);
      await p.remove('vault_failures'); await p.remove('vault_retry');
    } else {
      final failures=(p.getInt('vault_failures') ?? 0)+1;
      await p.setInt('vault_failures',failures);
      if(failures>=5) await p.setInt('vault_retry',now+30000*(1<<min(7,failures-5)));
    }
    return ok;
  }

  Future<void> add(VaultItem item) async {
    state = VaultState(loaded: true, hasPin: state.hasPin, digits:state.digits, items: [item, ...state.items]);
    await _saveItems();
  }

  Future<void> restore(VaultItem item) async {
    await Engine.vaultRestore(item.path);
    state = VaultState(loaded: true, hasPin: state.hasPin, digits:state.digits, items: state.items.where((e) => e.id != item.id).toList());
    await _saveItems();
  }

  Future<void> delete(VaultItem item) async {
    await Engine.vaultDelete(item.path);
    state = VaultState(loaded: true, hasPin: state.hasPin, digits:state.digits, items: state.items.where((e) => e.id != item.id).toList());
    await _saveItems();
  }
}

final vaultProvider = StateNotifierProvider<VaultNotifier, VaultState>((ref) => VaultNotifier());
