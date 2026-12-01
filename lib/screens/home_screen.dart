import 'dart:async';

import 'package:flutter/material.dart';

import '../models/address.dart';
import '../services/schedule_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';
import 'add_address_screen.dart';
import 'address_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _storage = StorageService();
  final _updateService = UpdateService();

  List<SavedAddress> _addresses = [];
  bool _loading = true;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    setState(() => _loading = true);
    try {
      final list = await _storage.loadAddresses();
      if (!mounted) return;
      setState(() {
        _addresses = list;
        _loading = false;
      });
      unawaited(_syncSchedules(list));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _addresses = [];
        _loading = false;
      });
    }
  }

  Future<void> _syncSchedules(List<SavedAddress> addresses) async {
    try {
      final schedules = ScheduleService.instance;
      await schedules.addressesChanged();
      final pinned = addresses.where((address) => address.isPinned).firstOrNull;
      if (pinned != null) await schedules.refresh(pinned);
    } catch (error) {
      debugPrint('Не вдалося оновити графік: $error');
    }
  }

  Future<void> _openAdd() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AddAddressScreen()),
    );
    if (added == true) await _reload();
  }

  Future<void> _openDetail(SavedAddress address) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AddressDetailScreen(address: address)),
    );
  }

  Future<void> _togglePin(SavedAddress address) async {
    await _storage.setPinned(address.id, pinned: !address.isPinned);
    await _reload();
  }

  Future<void> _delete(SavedAddress address) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Видалити адресу?'),
        content: Text(address.displayName),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Видалити'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _storage.removeAddress(address.id);
      await _reload();
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final update = await _updateService.checkForUpdate();
      if (!mounted) return;

      if (update == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('У вас встановлена остання версія.')),
        );
        return;
      }

      final install = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Доступне оновлення ${update.version}'),
          content: SingleChildScrollView(
            child: Text(
              update.body.trim().isEmpty
                  ? 'Доступна нова версія програми.'
                  : update.body.trim(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Пізніше'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Завантажити'),
            ),
          ],
        ),
      );
      if (install != true || !mounted) return;

      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const AlertDialog(
          content: Row(
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 18),
              Expanded(child: Text('Завантаження оновлення…')),
            ],
          ),
        ),
      );
      try {
        await _updateService.downloadAndInstall(update);
      } finally {
        if (mounted) Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не вдалося оновити програму: $error')),
      );
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('ДТЕК · Відключення'),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: 'Перевірити оновлення',
            onPressed: _checkingUpdate ? null : _checkForUpdates,
            icon: _checkingUpdate
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_alt),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAdd,
        icon: const Icon(Icons.add),
        label: const Text('Адреса'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _addresses.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bolt_outlined,
                          size: 64,
                          color: theme.colorScheme.primary.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Немає збережених адрес',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Додайте адресу, щоб бачити графік відключень на сьогодні та завтра',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          onPressed: _openAdd,
                          icon: const Icon(Icons.add),
                          label: const Text('Додати адресу'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
                  itemCount: _addresses.length,
                  itemBuilder: (context, i) {
                    final address = _addresses[i];
                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: address.isPinned
                          ? theme.colorScheme.primaryContainer.withValues(alpha: 0.35)
                          : theme.colorScheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: address.isPinned
                            ? BorderSide(
                                color: theme.colorScheme.primary.withValues(alpha: 0.4),
                              )
                            : BorderSide.none,
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        leading: CircleAvatar(
                          backgroundColor: address.isPinned
                              ? theme.colorScheme.primary
                              : theme.colorScheme.secondaryContainer,
                          child: Icon(
                            address.isPinned ? Icons.push_pin : Icons.home_outlined,
                            color: address.isPinned
                                ? theme.colorScheme.onPrimary
                                : theme.colorScheme.onSecondaryContainer,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          address.shortName,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text([
                          address.city,
                          if (address.group != null) 'Черга ${address.group}',
                        ].join(' · ')),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'pin') _togglePin(address);
                            if (value == 'delete') _delete(address);
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'pin',
                              child: ListTile(
                                dense: true,
                                leading: Icon(
                                  address.isPinned
                                      ? Icons.push_pin_outlined
                                      : Icons.push_pin,
                                ),
                                title: Text(
                                  address.isPinned
                                      ? 'Відкріпити'
                                      : 'Закріпити основною',
                                ),
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: ListTile(
                                dense: true,
                                leading: Icon(Icons.delete_outline),
                                title: Text('Видалити'),
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ],
                        ),
                        onTap: () => _openDetail(address),
                      ),
                    );
                  },
                ),
    );
  }
}
