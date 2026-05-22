import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../common/app_colors.dart';

class GroupLockSetting extends StatefulWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String pin;
  final ValueChanged<String> onPinChanged;

  const GroupLockSetting({
    super.key,
    required this.value,
    required this.onChanged,
    required this.pin,
    required this.onPinChanged,
  });

  @override
  State<GroupLockSetting> createState() => _GroupLockSettingState();
}

class _GroupLockSettingState extends State<GroupLockSetting> {
  late TextEditingController _pinController;

  @override
  void initState() {
    super.initState();
    _pinController = TextEditingController(text: widget.pin);
  }

  @override
  void didUpdateWidget(GroupLockSetting oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pin != oldWidget.pin) {
      _pinController.text = widget.pin;
    }
    if (!widget.value && oldWidget.value) {
      // If lock is turned off, clear the PIN
      _pinController.clear();
    }
  }

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Group lock',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            color: Color(0xFF5E6B73),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.black12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Lock with PIN',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                      color: widget.value ? colorScheme.primary : Colors.black45,
                    ),
                  ),
                  Switch.adaptive(
                    value: widget.value,
                    onChanged: widget.onChanged,
                    activeThumbColor: AppColors.switchActive,
                    activeTrackColor: AppColors.switchActive,
                  ),
                ],
              ),
              if (widget.value) ...[
                const SizedBox(height: 16),
                const Divider(height: 1, color: Colors.black12),
                const SizedBox(height: 16),
                TextField(
                  controller: _pinController,
                  onChanged: (value) {
                    // Limit to 4 digits
                    if (value.length <= 4) {
                      widget.onPinChanged(value);
                    }
                  },
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  decoration: InputDecoration(
                    hintText: '• • • •',
                    hintStyle: const TextStyle(
                      color: Color(0xFF9CA3AF),
                      fontSize: 14,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF2EDE3),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Colors.black12,
                        width: 1,
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Colors.black12,
                        width: 1,
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: colorScheme.primary,
                        width: 2,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 8,
                    color: AppColors.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
