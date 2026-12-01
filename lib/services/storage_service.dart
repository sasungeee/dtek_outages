import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/address.dart';

class StorageService {
  static const _fileName = 'saved_addresses_v1.json';
  static Future<void> _writes = Future.value();

  Future<File> _file() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, _fileName));
  }

  Future<List<SavedAddress>> loadAddresses() async {
    final file = await _file();
    if (!await file.exists()) return [];
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return [];
    final addresses = (jsonDecode(raw) as List<dynamic>)
        .map((item) => SavedAddress.fromJson(item as Map<String, dynamic>))
        .toList();
    addresses.sort((a, b) {
      if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
      return b.addedAt.compareTo(a.addedAt);
    });
    return addresses;
  }

  Future<T> _edit<T>(T Function(List<SavedAddress>) edit) {
    final operation = _writes.then((_) async {
      final addresses = await loadAddresses();
      final result = edit(addresses);
      final file = await _file();
      final temporary = File('${file.path}.tmp');
      final encoded = jsonEncode(addresses.map((a) => a.toJson()).toList());
      await temporary.writeAsString(encoded, flush: true);
      await temporary.rename(file.path);
      return result;
    });
    _writes = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return operation;
  }

  Future<SavedAddress> addAddress(SavedAddress address) => _edit((addresses) {
    final existing = addresses
        .where(
          (item) =>
              item.city == address.city &&
              item.street == address.street &&
              item.house == address.house,
        )
        .firstOrNull;
    if (existing != null) return existing;
    addresses.add(address);
    return address;
  });

  Future<void> removeAddress(String id) => _edit((addresses) {
    addresses.removeWhere((address) => address.id == id);
  });

  Future<void> setPinned(String id, {bool pinned = true}) => _edit((addresses) {
    if (!addresses.any((address) => address.id == id)) return;
    for (var index = 0; index < addresses.length; index++) {
      final address = addresses[index];
      if (address.id == id) {
        addresses[index] = address.copyWith(isPinned: pinned);
      } else if (pinned && address.isPinned) {
        addresses[index] = address.copyWith(isPinned: false);
      }
    }
  });
}
