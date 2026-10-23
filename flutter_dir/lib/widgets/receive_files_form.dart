part of '../main.dart';

class ReceiveFilesForm extends StatefulWidget {
  const ReceiveFilesForm({
    this.showLink = true,
    this.service,
    this.openBrowser,
    super.key,
  });
  final bool showLink;
  final RetrievalService? service;
  final Future<bool> Function(Uri)? openBrowser;
  @override
  State<ReceiveFilesForm> createState() => _ReceiveFilesFormState();
}

class _ReceiveFilesFormState extends State<ReceiveFilesForm> {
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
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.showLink) ...[
        _input('Share Link (optional)', _link, Icons.link_rounded),
        const SizedBox(height: 14),
      ],
      _input('Access Code', _code, Icons.lock_outline_rounded),
      const SizedBox(height: 17),
      _PrimaryButton(
        label: _busy
            ? 'Checking…'
            : widget.showLink
            ? 'Continue'
            : 'Retrieve Files',
        onPressed: _busy ? null : _retrieve,
        width: double.infinity,
        height: 44,
      ),
      if (_message != null) ...[
        const SizedBox(height: 12),
        Text(_message!, textAlign: TextAlign.center),
      ],
    ],
  );
}
