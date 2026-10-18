part of '../main.dart';

class LandingPage extends StatelessWidget {
  const LandingPage({required this.onGetStarted, super.key});

  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned(
            top: 80,
            right: -54,
            child: _GlowOrb(size: 290, color: Color(0xFF14345A)),
          ),
          const Positioned(
            bottom: -100,
            left: -80,
            child: _GlowOrb(size: 260, color: Color(0xFF102D4B)),
          ),
          SafeArea(
            child: SingleChildScrollView(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 28,
                      vertical: 20,
                    ),
                    child: Column(
                      children: [
                        _LandingHeader(onGetStarted: onGetStarted),
                        const SizedBox(height: 75),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 650),
                          child: Column(
                            children: [
                              Text(
                                'More than just\nfile sharing.',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.displaySmall
                                    ?.copyWith(
                                      fontSize: 52,
                                      height: 1.08,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -1.4,
                                    ),
                              ),
                              const SizedBox(height: 20),
                              const Text(
                                'Send files securely, retrieve them with a unique link\n'
                                'and code, and convert between file types — all in one place.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  height: 1.7,
                                  fontSize: 15,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 58),
                        const Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 46,
                          runSpacing: 34,
                          children: [
                            _Feature(
                              icon: Icons.send_rounded,
                              title: 'Send & Store',
                              description: 'Upload your file and get a\nunique link and code.',
                            ),
                            _Feature(
                              icon: Icons.shield_outlined,
                              title: 'Secure Retrieval',
                              description: 'Only the person with the link\nand code can access it.',
                            ),
                            _Feature(
                              icon: Icons.swap_horiz_rounded,
                              title: 'Convert Files',
                              description: 'Easily convert between\nmultiple file types.',
                            ),
                          ],
                        ),
                        const SizedBox(height: 46),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 22,
                          runSpacing: 12,
                          children: [
                            _PrimaryButton(
                              label: 'Get Started',
                              onPressed: onGetStarted,
                              width: 150,
                            ),
                            TextButton(
                              onPressed: () => _showLearnMore(context),
                              child: const Text(
                                'Learn More',
                                style: TextStyle(color: AppColors.blueLight),
                              ),
                            ),
                          ],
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
    );
  }
}

class _LandingHeader extends StatelessWidget {
  const _LandingHeader({required this.onGetStarted});

  final VoidCallback onGetStarted;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const BrandMark(),
        const Spacer(),
        TextButton(
          onPressed: () {},
          child: const Text('Sign In', style: TextStyle(fontSize: 12)),
        ),
        const SizedBox(width: 14),
        _PrimaryButton(
          label: 'Get Started',
          onPressed: onGetStarted,
          width: 122,
          height: 38,
        ),
      ],
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color.withValues(alpha: 0.42),
      boxShadow: [
        BoxShadow(
          color: color.withValues(alpha: 0.14),
          blurRadius: 100,
          spreadRadius: 40,
        ),
      ],
    ),
  );
}

class _Feature extends StatelessWidget {
  const _Feature({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      child: Column(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFF102B49),
            ),
            child: Icon(icon, color: AppColors.blueLight, size: 27),
          ),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            description,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 12,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
