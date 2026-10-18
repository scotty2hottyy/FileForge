part of '../main.dart';

/// Local selection metadata; file contents are not loaded into memory.
class SelectedFileItem {
  const SelectedFileItem({
    required this.name,
    required this.bytes,
    required this.identity,
    this.openRead,
  });

  final String name;
  final int bytes;
  final String identity;

  /// Reopens the selected source for each attempt, without buffering its contents.
  final Stream<List<int>> Function()? openRead;

  String get type {
    final dot = name.lastIndexOf('.');
    return dot <= 0 || dot == name.length - 1
        ? 'FILE'
        : name.substring(dot + 1).toUpperCase();
  }

  String get size {
    if (bytes < 1024) return '$bytes B';
    var value = bytes / 1024;
    const units = ['KB', 'MB', 'GB', 'TB'];
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(1)} ${units[unit]}';
  }
}
