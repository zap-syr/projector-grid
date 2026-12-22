import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/command_source.dart';
import '../../../domain/control_options.dart';
import '../network_setup/activation_key_guard.dart';
import 'confirm_send.dart';
import 'control_bar_parts.dart';

class InputCard extends ConsumerStatefulWidget {
  const InputCard({super.key});

  @override
  ConsumerState<InputCard> createState() => _InputCardState();
}

class _InputCardState extends ConsumerState<InputCard> {
  static final _items = dropdownItems(kInputOptions);
  String _input = 'IIS:HD1';

  @override
  Widget build(BuildContext context) {
    return ControlBarCard(
      icon: Icons.input,
      title: 'Input',
      child: OncePerPress(
        child: DropdownSendRow<String>(
          items: _items,
          value: _input,
          onChanged: (v) => setState(() => _input = v),
          onSend: () => sendWithConfirmation(
            context,
            ref,
            _input,
            source: CommandSource.controlBar,
          ),
        ),
      ),
    );
  }
}
