part of '../main.dart';

/// Display data for a file chosen for upload. Build these from the real
/// picker results later.
class SelectedFileItem {
  const SelectedFileItem({
    required this.name,
    required this.type,
    required this.size,
  });

  final String name;
  final String type;
  final String size;
}
