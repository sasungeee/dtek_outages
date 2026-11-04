import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  final String version;
  final String tag;
  final String apkUrl;
  final String releaseUrl;
  final String body;
  final String? sha256;

  const AppUpdateInfo({
    required this.version,
    required this.tag,
    required this.apkUrl,
    required this.releaseUrl,
    required this.body,
    this.sha256,
  });
}

class UpdateService {
  static const _latestReleaseUrl =
      'https://api.github.com/repos/sasungeee/dtek_outages/releases/latest';

  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 30),
    headers: const {
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'DTEK-Outages-Android',
    },
    validateStatus: (status) => status != null && status < 500,
  ));

  Future<AppUpdateInfo?> checkForUpdate() async {
    final current = await PackageInfo.fromPlatform();
    final response = await _dio.get<dynamic>(_latestReleaseUrl);

    if (response.statusCode == 404) {
      throw Exception(
        'У репозиторії ще немає опублікованих GitHub Releases з APK.',
      );
    }
    if (response.statusCode != 200 || response.data is! Map) {
      throw Exception('GitHub повернув помилку (${response.statusCode}).');
    }

    final release = Map<String, dynamic>.from(response.data as Map);
    final tag = (release['tag_name'] as String? ?? '').trim();
    final latestVersion = _normaliseVersion(tag);
    if (latestVersion.isEmpty) {
      throw Exception('GitHub Release не містить коректного номера версії.');
    }

    if (!_isNewer(latestVersion, current.version)) return null;

    final assets = (release['assets'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((asset) => Map<String, dynamic>.from(asset))
        .toList();
    final apkAssets = assets
        .where((asset) =>
            (asset['name'] as String? ?? '').toLowerCase().endsWith('.apk'))
        .toList();
    if (apkAssets.isEmpty) {
      throw Exception('У релізі $tag немає APK-файлу для встановлення.');
    }

    final apk = apkAssets.first;
    final digest = (apk['digest'] as String?)?.trim();
    final expectedHash = digest != null && digest.startsWith('sha256:')
        ? digest.substring('sha256:'.length).toLowerCase()
        : null;

    return AppUpdateInfo(
      version: latestVersion,
      tag: tag,
      apkUrl: apk['browser_download_url'] as String,
      releaseUrl: release['html_url'] as String? ??
          'https://github.com/sasungeee/dtek_outages/releases',
      body: release['body'] as String? ?? '',
      sha256: expectedHash,
    );
  }

  Future<void> downloadAndInstall(
    AppUpdateInfo update, {
    ProgressCallback? onProgress,
  }) async {
    final directory = await getTemporaryDirectory();
    final file = File(p.join(directory.path, 'dtek_outages_${update.version}.apk'));
    if (await file.exists()) await file.delete();

    await _dio.download(
      update.apkUrl,
      file.path,
      onReceiveProgress: onProgress,
      options: Options(
        followRedirects: true,
        headers: const {'Accept': 'application/octet-stream'},
      ),
    );

    if (update.sha256 != null) {
      final actualHash = sha256.convert(await file.readAsBytes()).toString();
      if (actualHash.toLowerCase() != update.sha256) {
        await file.delete();
        throw Exception('Контрольна сума APK не збігається. Файл видалено.');
      }
    }

    final result = await OpenFilex.open(
      file.path,
      type: 'application/vnd.android.package-archive',
    );
    if (result.type != ResultType.done) {
      throw Exception('Не вдалося відкрити інсталятор Android: ${result.message}');
    }
  }

  String _normaliseVersion(String version) {
    var value = version.trim();
    if (value.startsWith('v') || value.startsWith('V')) {
      value = value.substring(1);
    }
    return value.split('+').first.split('-').first;
  }

  bool _isNewer(String latest, String current) {
    final a = _versionParts(_normaliseVersion(latest));
    final b = _versionParts(_normaliseVersion(current));
    for (var i = 0; i < 3; i++) {
      final left = i < a.length ? a[i] : 0;
      final right = i < b.length ? b[i] : 0;
      if (left != right) return left > right;
    }
    return false;
  }

  List<int> _versionParts(String value) {
    final parts = value.split('.');
    if (parts.isEmpty || parts.any((part) => int.tryParse(part) == null)) {
      throw FormatException('Некоректна версія: $value');
    }
    return parts.map(int.parse).toList();
  }
}
