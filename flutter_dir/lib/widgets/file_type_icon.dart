part of '../main.dart';

class FileTypeIcon extends StatelessWidget {
  const FileTypeIcon({
    required this.type,
    this.size = 29,
    this.compact = false,
    super.key,
  });

  final String type;
  final double size;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final color = _fileColor(type);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.17),
        borderRadius: BorderRadius.circular(5),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          type,
          style: TextStyle(
            color: color,
            fontSize: compact ? 8 : 9,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

Color _fileColor(String type) {
  switch (type.toUpperCase()) {
    case 'PDF':
      return AppColors.red;
    case 'DOCX':
    case 'DOC':
      return AppColors.blueLight;
    case 'CSV':
      return AppColors.green;
    case 'JPG':
    case 'PNG':
      return AppColors.amber;
    default:
      return const Color(0xFFC6D3E3);
  }
}
