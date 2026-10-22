part of '../main.dart';

class RetrievePage extends StatefulWidget {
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
  State<RetrievePage> createState() => _RetrievePageState();
}

class _RetrievePageState extends State<RetrievePage> {
  final _link = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _link.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _retrieve() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final url = await (widget.service ?? RetrievalService()).resolve(
        code: _code.text,
        link: _link.text,
      );
      if (!mounted) return;
      final opened =
          await (widget.openBrowser ??
              (uri) => launchUrl(
                uri,
                mode: LaunchMode.externalApplication,
                webOnlyWindowName: '_self',
              ))(url);
      if (!mounted) return;
      setState(
        () => _message = opened
            ? 'Download page opened in your browser.'
            : 'Could not open your browser. Please try again.',
      );
    } on RetrievalFailure catch (failure) {
      if (mounted) setState(() => _message = failure.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'Could not open your browser. Please try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _input(
    String label,
    TextEditingController controller,
    IconData icon,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 10)),
      const SizedBox(height: 6),
      TextField(
        controller: controller,
        enabled: !_busy,
        autocorrect: false,
        enableSuggestions: false,
        style: const TextStyle(fontSize: 11),
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: Icon(icon, size: 15),
          filled: true,
          fillColor: const Color(0xFF0B1A2B),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
        ),
      ),
    ],
  );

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
                    onPressed: widget.onBack,
                    child: const Text('Back', style: TextStyle(fontSize: 12)),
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
                            'Enter a transfer code or share link from the sender\nto open the download page.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                              height: 1.6,
                            ),
                          ),
                          const SizedBox(height: 26),
                          _input(
                            'Share Link (optional)',
                            _link,
                            Icons.link_rounded,
                          ),
                          const SizedBox(height: 14),
                          _input(
                            'Access Code',
                            _code,
                            Icons.lock_outline_rounded,
                          ),
                          const SizedBox(height: 17),
                          _PrimaryButton(
                            label: _busy ? 'Checking…' : 'Continue',
                            onPressed: _busy ? null : _retrieve,
                            width: double.infinity,
                            height: 44,
                          ),
                          if (_message != null) ...[
                            const SizedBox(height: 12),
                            Text(_message!, textAlign: TextAlign.center),
                          ],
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
}
