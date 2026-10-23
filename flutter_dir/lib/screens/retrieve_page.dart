part of '../main.dart';

class RetrievePage extends StatelessWidget {
  const RetrievePage({
    required this.onBack,
    this.service,
    this.openBrowser,
    super.key,
  });
  final VoidCallback onBack;
  final RetrievalService? service;
  final Future<bool> Function(Uri)? openBrowser;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Container(
            height: 66,
            padding: const EdgeInsets.symmetric(horizontal: 25),
            decoration: const BoxDecoration(
              color: AppColors.surface,
              border: Border(bottom: BorderSide(color: AppColors.border)),
            ),
            child: Row(
              children: [
                const BrandMark(),
                const Spacer(),
                TextButton(onPressed: onBack, child: const Text('Back')),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: _SurfaceCard(
                    padding: const EdgeInsets.all(30),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.lock_outline_rounded,
                          color: AppColors.blueLight,
                          size: 40,
                        ),
                        const SizedBox(height: 17),
                        const Text(
                          'Retrieve File',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Enter a transfer code or share link from the sender to open the download page.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 26),
                        ReceiveFilesForm(
                          service: service,
                          openBrowser: openBrowser,
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Files are removed after receipt is confirmed, or expire after seven days.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
