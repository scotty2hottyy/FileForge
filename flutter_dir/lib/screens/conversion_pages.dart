part of '../main.dart';

class ConversionPage extends StatelessWidget {
  const ConversionPage({required this.onPreviewComplete, super.key});

  final VoidCallback onPreviewComplete;

  @override
  Widget build(BuildContext context) {
    return _PageScroll(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _PageTitle(
                title: 'File Conversion',
                subtitle: 'Convert your files between different formats. Supported types include:',
              ),
              const SizedBox(height: 19),
              const Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  _FormatTile(type: 'PDF', icon: Icons.picture_as_pdf),
                  _FormatTile(type: 'DOCX', icon: Icons.description),
                  _FormatTile(type: 'TXT', icon: Icons.article),
                  _FormatTile(type: 'JPG', icon: Icons.image),
                  _FormatTile(type: 'PNG', icon: Icons.image_outlined),
                  _FormatTile(type: 'CSV', icon: Icons.table_chart),
                  _FormatTile(type: '+ More', icon: Icons.more_horiz),
                ],
              ),
              const SizedBox(height: 18),
              _SurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _StepLabel(number: '1.', label: 'Select File'),
                    const SizedBox(height: 7),
                    const _OutlinedInput(
                      value: 'No file selected',
                      icon: Icons.attach_file_rounded,
                    ),
                    const SizedBox(height: 17),
                    const _StepLabel(number: '2.', label: 'Choose Conversion'),
                    const SizedBox(height: 8),
                    const _ConversionChoices(),
                    const SizedBox(height: 17),
                    _PrimaryButton(
                      label: 'Convert',
                      onPressed: null,
                      width: double.infinity,
                      height: 44,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Conversion Examples',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const SizedBox(height: 10),
              const Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  _ExampleTile(
                    icon: Icons.description,
                    from: 'PDF → DOCX',
                    caption: '(Text formatting)',
                  ),
                  _ExampleTile(
                    icon: Icons.image,
                    from: 'TXT → JPG',
                    caption: '(Create image)',
                  ),
                  _ExampleTile(
                    icon: Icons.picture_as_pdf,
                    from: 'PNG → PDF',
                    caption: '(High quality)',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class CompletionPage extends StatelessWidget {
  const CompletionPage({required this.onConvertAnother, super.key});

  final VoidCallback onConvertAnother;

  @override
  Widget build(BuildContext context) {
    return _PageScroll(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 420),
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 66,
                  height: 66,
                  decoration: const BoxDecoration(
                    color: AppColors.green,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    size: 36,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'No converted files',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text(
                  'File conversion is not available yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 28),
                Container(
                  constraints: const BoxConstraints(maxWidth: 470),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.raised,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 43,
                        height: 46,
                        decoration: BoxDecoration(
                          color: AppColors.blue.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Icon(
                          Icons.description_rounded,
                          color: AppColors.blueLight,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 13),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'No output available',
                              style: TextStyle(fontSize: 12),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Convert a file when conversion becomes available.',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _PrimaryButton(
                        label: 'Download',
                        onPressed: null,
                        width: 104,
                        height: 36,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _SecondaryButton(
                  label: 'Convert Another File',
                  icon: Icons.sync_rounded,
                  onPressed: onConvertAnother,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ConversionChoices extends StatelessWidget {
  const _ConversionChoices();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 470;
        final source = _MockDropdown(value: 'PDF');
        final destination = _MockDropdown(value: 'DOCX');
        if (compact) {
          return Column(
            children: [
              source,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 7),
                child: Icon(
                  Icons.arrow_downward_rounded,
                  color: AppColors.blueLight,
                  size: 18,
                ),
              ),
              destination,
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: source),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 15),
              child: Icon(
                Icons.arrow_forward_rounded,
                color: AppColors.blueLight,
                size: 18,
              ),
            ),
            Expanded(child: destination),
          ],
        );
      },
    );
  }
}

class _MockDropdown extends StatelessWidget {
  const _MockDropdown({required this.value});

  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0C1B2B),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
          const Icon(
            Icons.keyboard_arrow_down,
            size: 18,
            color: AppColors.muted,
          ),
        ],
      ),
    );
  }
}

class _FormatTile extends StatelessWidget {
  const _FormatTile({required this.type, required this.icon});

  final String type;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = _fileColor(type);
    return Container(
      width: 68,
      height: 79,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 23),
          const SizedBox(height: 8),
          Text(type, style: const TextStyle(fontSize: 10)),
        ],
      ),
    );
  }
}

class _ExampleTile extends StatelessWidget {
  const _ExampleTile({
    required this.icon,
    required this.from,
    required this.caption,
  });

  final IconData icon;
  final String from;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 185,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, color: AppColors.blueLight, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(from, style: const TextStyle(fontSize: 10, height: 1.3)),
                Text(
                  caption,
                  style: const TextStyle(color: AppColors.muted, fontSize: 9),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
