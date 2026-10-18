part of '../main.dart';

class _LabeledInput extends StatelessWidget {
  const _LabeledInput({
    required this.label,
    required this.value,
    required this.icon,
    this.trailing,
  });

  final String label;
  final String value;
  final IconData icon;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.muted, fontSize: 10),
        ),
        const SizedBox(height: 6),
        _OutlinedInput(value: value, icon: icon, trailing: trailing),
      ],
    );
  }
}

class _OutlinedInput extends StatelessWidget {
  const _OutlinedInput({
    required this.value,
    required this.icon,
    this.trailing,
  });

  final String value;
  final IconData icon;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 39,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1A2B),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppColors.muted),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              value,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
          ),
          if (trailing != null)
            Icon(trailing, size: 15, color: AppColors.muted),
        ],
      ),
    );
  }
}

/// Editable text field matching [_OutlinedInput]. Pass [controller] or
/// [onChanged] later to read the entered value.
class RecipientEmailInput extends StatelessWidget {
  const RecipientEmailInput({
    this.controller,
    this.onChanged,
    this.enabled = true,
    super.key,
  });

  final TextEditingController? controller;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 39,
      child: TextField(
        controller: controller,
        enabled: enabled,
        onChanged: onChanged,
        keyboardType: TextInputType.emailAddress,
        autocorrect: false,
        style: const TextStyle(fontSize: 11),
        decoration: InputDecoration(
          hintText: 'recipient@example.com',
          hintStyle: const TextStyle(color: AppColors.muted, fontSize: 11),
          prefixIcon: const Icon(
            Icons.mail_outline_rounded,
            size: 15,
            color: AppColors.muted,
          ),
          filled: true,
          fillColor: const Color(0xFF0B1A2B),
          contentPadding: const EdgeInsets.symmetric(horizontal: 11),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: AppColors.blue),
          ),
        ),
      ),
    );
  }
}

class _CopyField extends StatelessWidget {
  const _CopyField({required this.value, required this.buttonLabel});

  final String value;
  final String buttonLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _OutlinedInput(value: value, icon: Icons.link_rounded),
        ),
        const SizedBox(width: 8),
        _PrimaryButton(
          label: buttonLabel,
          onPressed: () => _copyText(context, value),
          width: 106,
          height: 39,
        ),
      ],
    );
  }
}
