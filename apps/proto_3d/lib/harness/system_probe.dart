import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

/// Mémoire vue à un instant donné.
///
/// `rssMb` ne couvre que le processus de l'application. La WebView de model-viewer dessine
/// dans un processus séparé (« renderer ») : sa mémoire n'apparaît que dans la baisse de
/// `availableMb` (mémoire disponible de tout l'appareil, /proc/meminfo).
class MemorySnapshot {
  const MemorySnapshot({required this.rssMb, required this.maxRssMb, required this.availableMb});

  final double rssMb;
  final double maxRssMb;
  final double? availableMb;

  static MemorySnapshot take() => MemorySnapshot(
    rssMb: ProcessInfo.currentRss / 1048576,
    maxRssMb: ProcessInfo.maxRss / 1048576,
    availableMb: _memAvailableMb(),
  );

  static double? _memAvailableMb() {
    try {
      for (final line in File('/proc/meminfo').readAsLinesSync()) {
        if (line.startsWith('MemAvailable:')) {
          final kb = int.parse(line.split(RegExp(r'\s+'))[1]);
          return kb / 1024;
        }
      }
    } on Object {
      // Lecture refusée ou format inattendu : la mesure reste vide.
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'rss_mo': _r(rssMb),
    'rss_max_mo': _r(maxRssMb),
    'memoire_disponible_appareil_mo': availableMb == null ? null : _r(availableMb!),
  };
}

double _r(double v) => (v * 10).roundToDouble() / 10;

/// Description de l'appareil jointe à chaque résultat.
class DeviceDescription {
  const DeviceDescription({
    required this.model,
    required this.androidVersion,
    required this.sdkInt,
    required this.abi,
    required this.supportedAbis,
    required this.cpuCount,
    required this.totalMemoryMb,
  });

  final String model;
  final String androidVersion;
  final int sdkInt;
  final String abi;
  final List<String> supportedAbis;
  final int cpuCount;
  final double? totalMemoryMb;

  /// Thermion n'existe qu'en arm64 sur Android.
  bool get isArm64 => Abi.current() == Abi.androidArm64;

  static Future<DeviceDescription> read() async {
    var model = 'inconnu';
    var version = Platform.operatingSystemVersion;
    var sdk = 0;
    var abis = <String>[];
    try {
      final info = await DeviceInfoPlugin().androidInfo;
      model = '${info.manufacturer} ${info.model}';
      version = info.version.release;
      sdk = info.version.sdkInt;
      abis = info.supportedAbis;
    } on Object {
      // Hors Android (tests) : valeurs par défaut.
    }
    return DeviceDescription(
      model: model,
      androidVersion: version,
      sdkInt: sdk,
      abi: Abi.current().toString(),
      supportedAbis: abis,
      cpuCount: Platform.numberOfProcessors,
      totalMemoryMb: _memTotalMb(),
    );
  }

  static double? _memTotalMb() {
    try {
      final line = File('/proc/meminfo').readAsLinesSync().firstWhere((l) => l.startsWith('MemTotal:'));
      return int.parse(line.split(RegExp(r'\s+'))[1]) / 1024;
    } on Object {
      return null;
    }
  }

  Map<String, Object?> toJson() => {
    'modele': model,
    'android': androidVersion,
    'sdk': sdkInt,
    'abi_processus': abi,
    'abi_supportees': supportedAbis,
    'coeurs': cpuCount,
    'memoire_totale_mo': totalMemoryMb == null ? null : _r(totalMemoryMb!),
  };
}
