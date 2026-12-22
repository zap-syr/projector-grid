/// `POST /api/actions`: a small fixed vocabulary of actions the Web API maps
/// to NTCONTROL, so a page can't send arbitrary commands (e.g. a factory
/// reset). See `web_ui/api/openapi.yaml` (`ActionRequest`).
library;

import 'control_options.dart';
import 'lens_commands.dart';
import 'panel_send.dart';
import 'test_patterns.dart';

/// The choices of the web page's Lens type row. The control bar has no such
/// row: there the lens type is a Library command.
const Map<String, String> kLensTypeOptions = {
  'VXX:LNEI1=+00001': 'ET-D75LE6',
  'VXX:LNEI1=+00002': 'ET-D75LE10',
  'VXX:LNEI1=+00003': 'ET-D75LE20',
  'VXX:LNEI1=+00004': 'ET-D75LE30',
  'VXX:LNEI1=+00005': 'ET-D75LE40',
  'VXX:LNEI1=+00009': 'ET-D75LE50',
  'VXX:LNEI1=+00006': 'ET-D75LE8',
  'VXX:LNEI1=+00007': 'ET-D75LE95',
  'VXX:LNEI1=+00008': 'ET-D75LE90',
};

sealed class WebTargets {
  const WebTargets();
}

class WebTargetIds extends WebTargets {
  final List<String> ids;
  const WebTargetIds(this.ids);
}

class WebTargetGroup extends WebTargets {
  final String groupId;
  const WebTargetGroup(this.groupId);
}

class WebTargetAll extends WebTargets {
  const WebTargetAll();
}

sealed class WebAction {
  const WebAction();
}

/// An action the server sends to the projectors as [command].
class WebCommandAction extends WebAction {
  final String command;

  /// A lens motor step: never confirmed, repeated while a button is held,
  /// and throttled per projector by the server.
  final bool isLensStep;

  const WebCommandAction(this.command, {this.isLensStep = false});
}

/// `{"lensLock": true | false}`: the app's own Lens lock, nothing is sent
/// to the projectors.
class WebLensLockAction extends WebAction {
  final bool locked;
  const WebLensLockAction(this.locked);
}

/// `{"panel": {"item": id, "option": id}}`: one item of the app's panel, as
/// it was when the page drew it. The command comes from the stored panel
/// (`panel_send.dart`), never from the page. At most one of [option], [value]
/// and [step] is set.
class WebPanelAction extends WebAction {
  final String item;

  /// `on` / `off` for a Toggle, an option id for a Choice, null otherwise.
  final String? option;

  /// The number of a Value, as a person reads it.
  final num? value;

  /// The direction of a Step, `-` or `+`.
  final String? step;

  const WebPanelAction(this.item, {this.option, this.value, this.step});
}

/// [named] holds the targets the page's question named, when that was not all
/// of them: only they get the command.
typedef WebActionRequest = ({
  WebTargets targets,
  WebAction action,
  Set<String>? named,
});

/// `{"targets": ..., "action": ..., "named": [ids]}`, the last optional; null
/// when anything is off.
WebActionRequest? parseWebActionRequest(Object? json) {
  if (json is! Map) return null;
  final targets = _parseTargets(json['targets']);
  final action = parseWebAction(json['action']);
  if (targets == null || action == null) return null;
  final named = json['named'];
  if (json.containsKey('named') &&
      !(named is List && named.every((e) => e is String))) {
    return null;
  }
  return (
    targets: targets,
    action: action,
    named: named == null ? null : (named as List).cast<String>().toSet(),
  );
}

/// `[ids]`, `{"group": id}` or `"all"`.
WebTargets? _parseTargets(Object? json) {
  if (json == 'all') return const WebTargetAll();
  if (json is List && json.isNotEmpty && json.every((e) => e is String)) {
    return WebTargetIds(json.cast<String>());
  }
  if (json is Map && json.length == 1 && json['group'] is String) {
    return WebTargetGroup(json['group'] as String);
  }
  return null;
}

const _lensAxes = {
  'shiftH': LensAxis.shiftH,
  'shiftV': LensAxis.shiftV,
  'focus': LensAxis.focus,
  'zoom': LensAxis.zoom,
};

WebPanelAction? _parsePanelAction(Object? json) {
  // The item and at most one thing to do with it.
  if (json is! Map || json.length > 2) return null;
  final item = json['item'];
  if (item is! String || item.isEmpty) return null;
  if (json.length == 1) return WebPanelAction(item);
  final option = json['option'];
  final value = json['value'];
  final step = json['step'];
  if (option is String && option.isNotEmpty) {
    return WebPanelAction(item, option: option);
  }
  if (value is num) return WebPanelAction(item, value: value);
  if (step == kStepMinus || step == kStepPlus) {
    return WebPanelAction(item, step: step as String);
  }
  return null;
}

/// One action object → its NTCONTROL command; null for anything outside
/// the vocabulary.
WebAction? parseWebAction(Object? json) {
  if (json is! Map) return null;
  final power = json['power'];
  final shutter = json['shutter'];
  final pattern = json['testPattern'];
  final lens = json['lens'];

  if (json.length == 1 && json.containsKey('lensLock')) {
    final locked = json['lensLock'];
    return locked is bool ? WebLensLockAction(locked) : null;
  }
  if (json.length == 1 && json.containsKey('panel')) {
    return _parsePanelAction(json['panel']);
  }
  if (json.length == 1 && power != null) {
    return switch (power) {
      'on' => const WebCommandAction('PON'),
      'off' => const WebCommandAction('POF'),
      _ => null,
    };
  }
  if (json.length == 1 && shutter != null) {
    return switch (shutter) {
      'open' => const WebCommandAction('OSH:0'),
      'close' => const WebCommandAction('OSH:1'),
      _ => null,
    };
  }
  if (json.length == 1 && pattern is String) {
    final known =
        pattern == kTestPatternOff || kTestPatternLabels.containsKey(pattern);
    return known ? WebCommandAction(pattern) : null;
  }
  if (json.length == 1 && json['osd'] != null) {
    return switch (json['osd']) {
      'on' => const WebCommandAction('OOS:1'),
      'off' => const WebCommandAction('OOS:0'),
      _ => null,
    };
  }
  // Dropdown choices: the command itself, but only one the app offers.
  for (final (key, options) in [
    ('input', kInputOptions),
    ('lensCalibration', kLensCalibrationOptions),
    ('lensType', kLensTypeOptions),
  ]) {
    final code = json[key];
    if (json.length == 1 && code != null) {
      return code is String && options.containsKey(code)
          ? WebCommandAction(code)
          : null;
    }
  }
  if (json.length == 1 && lens == 'home') {
    return const WebCommandAction(kLensHomeCommand);
  }
  final axis = _lensAxes[lens];
  final dir = json['dir'];
  final speed = LensSpeed.values
      .where((s) => s.name == json['speed'])
      .firstOrNull;
  if (json.length == 3 && axis != null && speed != null) {
    if (dir != '+' && dir != '-') return null;
    return WebCommandAction(
      lensStepCommand(axis, plus: dir == '+', speed: speed),
      isLensStep: true,
    );
  }
  return null;
}
