part of '../main.dart';

class RetrievePage extends StatelessWidget {
  const RetrievePage({
    required this.onBack,
    required this.onContinue,
    super.key,
  });

  final VoidCallback onBack;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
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
                  TextButton(
                    onPressed: onBack,
                    child: const Text(
                      'Sign In',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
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
                          Container(
                            width: 62,
                            height: 62,
                            decoration: const BoxDecoration(
                              color: Color(0xFF123C67),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.lock_outline_rounded,
                              color: AppColors.blueLight,
                              size: 30,
                            ),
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
                            'Enter the link and access code provided by the sender\nto download your file.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                              height: 1.6,
                            ),
                          ),
                          const SizedBox(height: 26),
                          const _LabeledInput(
                            label: 'Share Link',
                            value: 'https://fileforge.app/r/7f3a9c2e',
                            icon: Icons.link_rounded,
                          ),
                          const SizedBox(height: 14),
                          const _LabeledInput(
                            label: 'Access Code',
                            value: '7f3a9c2e',
                            icon: Icons.lock_outline_rounded,
                            trailing: Icons.visibility_off_outlined,
                          ),
                          const SizedBox(height: 17),
                          _PrimaryButton(
                            label: 'Continue',
                            onPressed: onContinue,
                            width: double.infinity,
                            height: 44,
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'This file will be deleted from the server after you download it.',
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
}
