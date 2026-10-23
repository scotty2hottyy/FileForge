part of '../main.dart';

Future<String?> _requestUploadToken(
  BuildContext context, {
  bool forStatus = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _UploadCredentialsDialog(forStatus: forStatus),
);

class _UploadCredentialsDialog extends StatefulWidget {
  const _UploadCredentialsDialog({this.forStatus = false});
  final bool forStatus;
  @override
  State<_UploadCredentialsDialog> createState() =>
      _UploadCredentialsDialogState();
}

class _UploadCredentialsDialogState extends State<_UploadCredentialsDialog> {
  final _key = TextEditingController();
  String? _error;
  void _submit() {
    final value = _key.text.trim();
    if (value.isEmpty || value.contains('\r') || value.contains('\n')) {
      setState(() => _error = 'Enter a valid API key.');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  void dispose() {
    _key.clear();
    _key.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.forStatus ? 'Authorize status refresh' : 'Authorize upload',
    ),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'Enter the development API key supplied by the server administrator. It is sent only to fileforge.sonniersolution.com over HTTPS and kept in memory until you close the app.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _key,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            labelText: 'Development API key',
            errorText: _error,
          ),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _submit,
        child: Text(widget.forStatus ? 'Refresh' : 'Upload'),
      ),
    ],
  );
}
