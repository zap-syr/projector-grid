// Loopback simulator of Christie TruLife+ projectors (serial API over TCP).
//
//   dart run tool/christie_simulator.dart [count] [--base=127.0.0.1]
//                                         [--port=3002] [--lang=<0-8>]
//                                         [--models=<name>,<name>,...]
//                                         [--login=<n>:<user>:<password>]...
//                                         [--demo-errors]
//
// Starts [count] (default 2, max 250) fake projectors on 127.0.0.1,
// 127.0.0.2, ... Each keeps its own state and speaks the Christie serial API
// on port 3002: one connection stays open and carries any number of messages.
// No login is needed, as on a projector with its default RAL 2 (free access).
// Without --models the odd ones are an M 4K25 RGB, the even ones a Griffyn
// 4K35-RGB. Ctrl+C stops the simulator. For macOS and --base see the top of
// tool/projector_simulator.dart.
//
// Sources:
//   - Christie TruLife+ Serial Commands, 020-103316-13 (10-2025): the messages,
//     the commands and their ranges.
//   - Christie TruLife+ Status System, 020-103327-17 (11-2025): the status
//     items, their numbers and English names.
//   - Replies recorded from an M 4K25 RGB and a Griffyn 4K35-RGB in
//     github.com/staspopov/projector-grid (GPL-3.0), also in its descendant
//     github.com/gri-i/projector-grid: the values, the lens ranges and the
//     Russian texts. They were read through the web interface of the projectors,
//     which uses the same codes and item numbers.
//   - What the author of github.com/imsatasia/py-christie-mseries (MIT) measured
//     on port 3002 of a real M 4K25 RGB, firmware 1.3.9 and 1.3.10: escaped
//     brackets in texts, error 9 when there are no alarms, which replies carry a
//     text and which only a number, silence after a set that worked and right
//     after power on, the pattern names, numbers cut to the range of a control.
//
// ASSUMPTIONS, not measured on a projector:
//   - `^` follows the error of a message sent with `$`, also when a status group
//     is empty. Documented, but nobody has written down what a real one sends.
//   - An active alarm is listed as SST+ALRM with a number counted from 0. The
//     only example is in the document of the older M Series (020-100224-11):
//     (SST+ALRM!000 002 "101" "Prism temperature").
//   - The widths of numbers in replies beyond the documented minimum of three.
//   - The second field of a list line is 000 for an entry that cannot be picked.
//   - The user name in the answer to UID? after a login.
//   - The lens axes cut a number to their range like the measured controls.
//   - Warm-up, cool-down and lens motor speeds: short, for testing. A real
//     warm-up takes 20 seconds or more, a cool-down about three minutes.
//   - The shutter opens by itself at the end of the warm-up, and the test
//     pattern goes off with the power.
//   - Which texts follow the system language. Only English and Russian exist
//     here; every other language answers in English.
//
// Never sent to a real projector, and refused here with a warning: DEF
// (factory defaults) and LAS+EBLU, LAS+EGRN, LAS+ERED. Christie removed the
// three from the serial API because they damage the diffuser (bulletin
// 020-200567-01).
//
// Type "help" into the console for what can be changed while it runs.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

const int christiePort = 3002;
const List<String> simModels = ['M 4K25 RGB', 'Griffyn 4K35-RGB'];

const Duration _warmUp = Duration(seconds: 8);
const Duration _coolDown = Duration(seconds: 6);

/// How long a projector that was just turned on leaves messages unanswered.
/// They wait in its queue and are answered together afterwards.
const Duration _busyAfterPowerOn = Duration(seconds: 2);

const Duration _motorTick = Duration(milliseconds: 50);
const int _motorStep = 10;

const int _russian = 8;
const int _broadcast = 65535;

// -- Messages ----------------------------------------------------------------

/// Cuts a byte stream into messages, without their outer brackets. A bracket
/// inside quotes or behind a backslash is text, and an opening bracket before
/// the closing one drops the message before it.
class ChristieFrameScanner {
  final List<int> _frame = [];
  bool _open = false;
  bool _quoted = false;
  bool _escaped = false;

  List<String> add(List<int> bytes) {
    final frames = <String>[];
    for (final b in bytes) {
      if (!_open) {
        if (b == 0x28) _start();
        continue;
      }
      if (_escaped) {
        _escaped = false;
      } else if (b == 0x5C) {
        _escaped = true;
      } else if (b == 0x22) {
        _quoted = !_quoted;
      } else if (!_quoted && b == 0x28) {
        _start();
        continue;
      } else if (!_quoted && b == 0x29) {
        _open = false;
        frames.add(utf8.decode(_frame, allowMalformed: true));
        continue;
      }
      _frame.add(b);
    }
    return frames;
  }

  void _start() {
    _frame.clear();
    _open = true;
    _quoted = false;
    _escaped = false;
  }
}

/// The low byte of the sum of all characters before the checksum.
int christieChecksum(String text) =>
    utf8.encode(text).fold(0, (sum, b) => sum + b) & 0xFF;

/// A number as replies carry it: at least [width] characters, zeros after the
/// sign.
String _number(int value, [int width = 3]) => value < 0
    ? '-${(-value).toString().padLeft(width - 1, '0')}'
    : value.toString().padLeft(width, '0');

final _message = RegExp(
  r'^([$#&]*)\s*(?:(\d+)\s*)?(?:(\d+)\s*)?([A-Za-z]{3})'
  r'(?:\+([A-Za-z0-9]{4}))?\s*(.*)$',
  dotAll: true,
);

/// A text as the projector sends it: in quotes, its brackets escaped.
String _quote(String text) =>
    '"${text.replaceAllMapped(RegExp(r'[\\"()]'), (m) => '\\${m[0]}')}"';

/// The parameters of a set message: numbers and quoted texts.
List<String> _parameters(String data) => [
  for (final m in RegExp(r'"((?:\\.|[^"\\])*)"|(\S+)').allMatches(data))
    m[1]?.replaceAllMapped(RegExp(r'\\(.)'), (e) => e[1]!) ?? m[2]!,
];

class _Refused implements Exception {
  const _Refused(this.code);
  final int code;
}

/// The error numbers that this simulator sends, in English and Russian.
const _errors = {
  3: ('Invalid Parameter', 'Недопустимый параметр'),
  4: ('Too Many Parameters', 'Слишком много параметров'),
  5: ('Too Few Parameters', 'Слишком мало параметров'),
  9: ('Unknown Request', 'Неизвестный запрос'),
  101: ('Control Not Found', 'Элемент управления не найден'),
  102: ('Subcontrol Not Found', 'Подэлемент не найден'),
  104: ('Invalid Value', 'Недопустимое значение'),
  105: ('Disabled Control', 'Элемент управления отключен'),
  115: ('Not Implemented', 'Не реализовано'),
  116: ('Invalid Security', 'Недостаточно прав'),
};

// -- Controls ----------------------------------------------------------------

/// What a control needs before it can be set. [rgb]: LiteLOC is off.
enum _Needs { nothing, video, on, rgb, never }

typedef _Option = ({int id, String en, String ru, bool enabled});

_Option _option(int id, String en, [String? ru]) =>
    (id: id, en: en, ru: ru ?? en, enabled: true);

class _Control {
  _Control(
    this.value, {
    this.min = 0,
    this.max = 1,
    this.options,
    this.needs = _Needs.nothing,
  });

  int value;
  final int min;
  final int max;
  final List<_Option>? options;
  final _Needs needs;

  /// Takes [v]: a number is cut to the range without a word, an entry that is
  /// not in the list is refused.
  void set(int v) {
    if (options != null && !options!.any((o) => o.id == v && o.enabled)) {
      throw const _Refused(104);
    }
    value = options == null ? v.clamp(min, max) : v;
  }
}

/// The one-port list of a projector with the VOM-HBI board, as documented and
/// as recorded from both projectors.
final _inputs = <_Option>[
  (id: 0, en: 'None', ru: 'None', enabled: false),
  _option(1, 'One-Port HDMI0'),
  _option(2, 'One-Port HDMI1'),
  _option(3, 'One-Port VOM-HDMI'),
  _option(4, 'One-Port VOM-DP0'),
  _option(5, 'One-Port VOM-DP1'),
  _option(6, 'One-Port DP0'),
  _option(7, 'One-Port DP1'),
  _option(8, 'One-Port SDI0'),
  _option(9, 'One-Port SDI1'),
  _option(10, 'One-Port SDI2'),
  _option(11, 'One-Port SDI3'),
  _option(12, 'Christie Link [A]'),
  _option(13, 'Christie Link [B]'),
];

/// The patterns that the recorded projectors list; the numbers have gaps.
final _patterns = <_Option>[
  _option(0, 'Off', 'Выкл.'),
  _option(1, 'Grid', 'Сетка'),
  _option(2, 'Gray Scale 16', 'Шкала серого 16'),
  _option(3, 'Flat White', 'Плоский белый'),
  _option(4, 'Flat Gray', 'Плоский серый'),
  _option(5, 'Flat Black', 'Плоский черный'),
  _option(6, 'Checker', 'шашечки'),
  _option(7, '17 Point', '17 точек'),
  _option(8, 'Edge Blend', 'Cшивка'),
  _option(9, 'Color Bars', 'Цветные полосы'),
  _option(10, 'Multi-color', 'Разноцветный режим'),
  _option(11, 'RGBW Ramp', 'Градиент RGBW'),
  _option(12, 'Horizontal Ramp', 'Горизонтальный градиент'),
  _option(13, 'Vertical Ramp', 'Вертикальный градиент'),
  _option(14, 'Diagonal Ramp', 'Диагональный градиент'),
  _option(15, 'Square Grid', 'Квадратная сетка'),
  _option(16, 'Diagonal Grid', 'Диагональная сетка'),
  _option(18, 'Prism / Convergence', 'Призма / конвергенция'),
  _option(21, 'Boresight', 'Ось проекции'),
  _option(23, 'Integrator Rod', 'Стержень интегратора'),
  _option(28, 'Electronic Convergence', 'Электронная конвергенция'),
];

final _liteLoc = [_option(1, 'Disabled'), _option(3, 'Enabled')];

/// The lens axes: the control and its LMV subcodes for steps and for running.
const _axes = [
  ('LHO', 'HSTP', 'HRUN'),
  ('LVO', 'VSTP', 'VRUN'),
  ('ZOM', 'ZSTP', 'ZRUN'),
  ('FCS', 'FSTP', 'FRUN'),
];

Map<String, _Control> _newControls(int language) => {
  'ADR': _Control(0, max: 999),
  'EME': _Control(1),
  'RAL': _Control(2, max: 2),
  'LOC+LANG': _Control(language, max: 8),
  'LOC+TEMP': _Control(0),
  'PWR+ELEC': _Control(0),
  'SHU': _Control(1, needs: _Needs.on),
  'OSD': _Control(1),
  'FRZ': _Control(0, needs: _Needs.video),
  'SIN': _Control(1, options: _inputs, needs: _Needs.video),
  'ITP': _Control(0, options: _patterns, needs: _Needs.video),
  'ITP+GREY': _Control(2048, max: 4095, needs: _Needs.video),
  'LAS+POWR': _Control(750, max: 1000),
  'LAS+MODE': _Control(3, options: _liteLoc),
  // The same as LAS+MODE, but only to read.
  'LAS+STAT': _Control(3, options: _liteLoc, needs: _Needs.never),
  'LAS+REDP': _Control(820, max: 1000, needs: _Needs.rgb),
  'LAS+GRNP': _Control(820, max: 1000, needs: _Needs.rgb),
  'LAS+BLUP': _Control(820, max: 1000, needs: _Needs.rgb),
  'LHO': _Control(216, min: -2050, max: 2050, needs: _Needs.on),
  'LVO': _Control(-151, min: -2050, max: 2050, needs: _Needs.on),
  'ZOM': _Control(114, min: -1022, max: 1040, needs: _Needs.on),
  'FCS': _Control(0, min: -1050, max: 1050, needs: _Needs.on),
  'LCB+LOCK': _Control(0),
};

// -- Status ------------------------------------------------------------------

class _Item {
  _Item(this.group, this.index, this.en, this.ru, this.value);

  final String group;
  final int index;
  final String en;
  final String ru;
  String value;

  /// 0 OK, 1 warning, 2 error.
  int state = 0;
}

/// Group, index, English and Russian name, then the value of the M 4K25 RGB
/// and of the Griffyn 4K35-RGB as recorded; null where a model has no such
/// item. Values are kept in English, see [_russianValue].
const _statusRows = [
  ('CONF', 0, 'Projector Model', 'Модель проектора', '', ''),
  ('CONF', 1, 'Projector S/N', 'Projector S/N', '', ''),
  (
    'SYST',
    0,
    'Projector Hours',
    'Часы работы проектора',
    '1583:28 (h:m)',
    '668:51 (h:m)',
  ),
  (
    'SYST',
    1,
    'Pitch/Roll',
    'Поперечное / продольное вращение',
    '0.00 / 90.00',
    '0.00 / 4.00',
  ),
  (
    'SYST',
    5,
    'Lens Motor Horizontal-Axis',
    'Двигатель объектива, по горизонтали',
    'Calibrated',
    'Calibrated',
  ),
  (
    'SYST',
    6,
    'Lens Motor Vertical-Axis',
    'Двигатель объектива, по вертикали',
    'Calibrated',
    'Calibrated',
  ),
  (
    'SYST',
    7,
    'Lens Motor Zoom-Axis',
    'Двигатель объектива, зумирование',
    'Calibrated',
    'Calibrated',
  ),
  (
    'SYST',
    8,
    'Lens Motor Focus-Axis',
    'Двигатель объектива, фокусировка',
    'Calibrated',
    'Calibrated',
  ),
  (
    'SYST',
    9,
    'Built-In Self Test',
    'Интегрированная самодиагностика',
    'N/A',
    'N/A',
  ),
  ('SYST', 10, 'System ID Board', 'Плата идентификатора системы', 'OK', 'OK'),
  ('SYST', 11, 'Housekeeping Board', 'Плата автоматики', 'OK', 'OK'),
  ('SYST', 12, 'Keypad Display', 'Встроенный дисплей', 'OK', 'OK'),
  ('SYST', 13, 'Power Supply', 'Блок питания', 'OK', 'OK'),
  (
    'SYST',
    27,
    'Power Supply Inlet Voltage',
    'Источник питания, входное напряжение',
    '229.00V',
    '227.00V',
  ),
  ('SYST', 29, 'Lens ID', 'Идентификатор объектива', 'Detected', 'Detected'),
  ('SYST', 30, 'Main Control Board', 'Главная управляющая плата', 'OK', 'OK'),
  ('SYST', 58, 'Shutter', 'Затвор', 'OK', 'OK'),
  ('SIGN', 50, 'Output Frequency', 'Частота на выходе', 'N/A', 'N/A'),
  ('SIGN', 5001, 'HDMI Port 1', 'HDMI Port 1', '', ''),
  ('SIGN', 5002, 'HDMI Port 2', 'HDMI Port 2', '', ''),
  ('SIGN', 5003, 'SDI Port 1', 'SDI Port 1', '', ''),
  ('SIGN', 5004, 'SDI Port 2', 'SDI Port 2', '', ''),
  ('SIGN', 5005, 'SDI Port 3', 'SDI Port 3', '', ''),
  ('SIGN', 5006, 'SDI Port 4', 'SDI Port 4', '', ''),
  ('SIGN', 5007, 'DP Port 1', 'DP Port 1', '', ''),
  ('SIGN', 5008, 'DP Port 2', 'DP Port 2', '', ''),
  ('SIGN', 5017, 'HDMI Port 3', 'HDMI Port 3', '', ''),
  ('SIGN', 5018, 'DP Port 3', 'DP Port 3', '', ''),
  ('SIGN', 5019, 'DP Port 4', 'DP Port 4', '', ''),
  (
    'SIGN',
    5020,
    'ChristieLink-1',
    'ChristieLink-1',
    'Ready for plug-in',
    'Ready for plug-in',
  ),
  (
    'SIGN',
    5021,
    'ChristieLink-2',
    'ChristieLink-2',
    'Ready for plug-in',
    'Ready for plug-in',
  ),
  (
    'TEMP',
    2,
    'Air Intake Temperature',
    'Температура на входе воздуха (темп. 2)',
    '12',
    '19',
  ),
  (
    'TEMP',
    4,
    'Main Control Board Temperature',
    'Главная управляющая плата, температура',
    '37',
    '39',
  ),
  (
    'TEMP',
    6,
    'Image Processor Scaler Temperature',
    'Блок масштабирования устройства обработки изображений, температура',
    '44',
    '47',
  ),
  (
    'TEMP',
    10,
    'Formatter-Red Temperature',
    'красный форматер , темп.',
    '61',
    '50',
  ),
  (
    'TEMP',
    11,
    'DMD Waterblock Temperature',
    'Температура гидромодуля DMD',
    '15',
    '27',
  ),
  (
    'TEMP',
    12,
    'Formatter-Green Temperature',
    'зелёный форматер, темп.',
    '62',
    '51',
  ),
  (
    'TEMP',
    14,
    'Formatter-Blue Temperature',
    'синий форматер, темп.',
    '48',
    '55',
  ),
  (
    'TEMP',
    20,
    'Housekeeping Board Temperature',
    'Плата автоматики, темп.',
    '42',
    '43',
  ),
  (
    'TEMP',
    29,
    'Main Control Board FPGA Temperature',
    'Главная управляющая плата, FPGA, температура',
    '49',
    '51',
  ),
  (
    'TEMP',
    123,
    'Variable Option Module FPGA Temperature',
    'Температура FPGA модуля параметров переменных',
    '38',
    '39',
  ),
  (
    'TEMP',
    124,
    'Power Supply Temperature',
    'Температура источника питания',
    '63',
    '65',
  ),
  ('TEMP', 126, 'Actuator Temperature', 'Температура привода', '39', null),
  ('TEMP', 127, 'WBD Temperature', 'Температура SSPWBD', '34', null),
  (
    'COOL',
    125,
    'Fan Speed Profile',
    'Профиль оборотов вентилятора',
    'Standard',
    'Standard',
  ),
  (
    'COOL',
    6,
    'Cave Blower Fan (Fan 102)',
    'Вентилятор Cave (Fan 102)',
    '3000 RPM',
    '3060 RPM',
  ),
  (
    'COOL',
    55,
    'Radiator 1 Fan A (Fan 6)',
    'Вентилятор А радиатора 1 (Fan 6)',
    '1470 RPM',
    '1110 RPM',
  ),
  (
    'COOL',
    12,
    'Liquid Cooling Flow Detect',
    'Передний датчик расхода системы жидкостного охлаждения',
    'On',
    'On',
  ),
  (
    'COOL',
    99,
    'Liquid Cooling Pump',
    'Передний насос системы жидкостного охлаждения',
    '7020 RPM',
    '7350 RPM',
  ),
  (
    'COOL',
    126,
    'Liquid Cooling Coolant Level',
    'Уровень охлаждающей жидкости',
    null,
    'OK',
  ),
  (
    'COOL',
    47,
    'Power Supply (Fan 47)',
    'Вентилятор источника питания',
    '3600 RPM',
    '6200 RPM',
  ),
];

/// The groups in the order of a full `SST?`.
const _groups = ['CONF', 'SYST', 'SIGN', 'TEMP', 'COOL'];

const _russianValues = {
  'Calibrated': 'Откалибровано',
  'Uncalibrated': 'Неоткалибровано',
  'Detected': 'Обнаружено',
  'Not Detected': 'Не обнаружено',
  'N/A': 'Неприменимо',
  'Standard': 'Стандарт',
  'On': 'Вкл.',
  'Ready for plug-in': 'Готово к подключению',
};

String _russianValue(String value) =>
    _russianValues[value] ??
    value
        .replaceAll('(h:m)', '(ч:м)')
        .replaceAll(' RPM', ' об./мин.')
        .replaceAll('(No Signal)', '(нет сигнала)')
        .replaceAll('(Good signal)', '(Хороший сигнал)');

const _powerTexts = {
  0: ('Standby Mode', 'Режим ожидания'),
  1: ('On', 'Вкл.'),
  10: ('Cooling Down', 'Охлаждение'),
  11: ('Warming Up', 'Прогрев'),
};

// -- The projector -----------------------------------------------------------

/// One connection of a client, as far as the projector remembers it.
class SimSession {
  SimSession(this.send);

  /// Sends text that the projector starts by itself (the async messages).
  final void Function(String text) send;
  String? user;
}

class SimChristie {
  SimChristie(this.index, this.ip, {required this.model, int language = 0})
    : _controls = _newControls(language),
      _items = [
        for (final (group, id, en, ru, m, griffyn) in _statusRows)
          if ((model.startsWith('Griffyn') ? griffyn : m) case final value?)
            _Item(group, id, en, ru, value),
      ] {
    _item('CONF', 0).value = model.startsWith('Griffyn')
        ? model
        : 'Christie $model';
    _item('CONF', 1).value = 'SIM${index.toString().padLeft(5, '0')}';
  }

  final int index;
  final String ip;
  final String model;
  final Map<String, _Control> _controls;
  final List<_Item> _items;
  final Set<SimSession> _sessions = {};
  final Map<String, Timer> _motors = {};
  Timer? _powerTimer;

  /// Called with every line worth showing in the console.
  void Function(String line) log = (_) {};

  String? login;
  String? password;

  int _power = 1;

  /// `PWR?`: 0 standby, 1 on, 10 cooling down, 11 warming up.
  int get power => _power;

  /// Whether HDMI Port 1 has a signal; the other ports never do.
  bool signal = true;

  /// Until then messages wait in the queue of the projector.
  DateTime? _busyUntil;

  Duration get busyFor {
    final left = _busyUntil?.difference(DateTime.now()) ?? Duration.zero;
    return left.isNegative ? Duration.zero : left;
  }

  int valueOf(String code) => _controls[code]!.value;
  void setValue(String code, int value) => _controls[code]!.value = value;

  bool get _isRussian => valueOf('LOC+LANG') == _russian;
  bool get _videoOn => _power == 1 || valueOf('PWR+ELEC') == 1;

  String _text((String, String) pair) => _isRussian ? pair.$2 : pair.$1;

  _Item _item(String group, int index) =>
      _items.firstWhere((i) => i.group == group && i.index == index);

  void open(SimSession session) => _sessions.add(session);
  void close(SimSession session) => _sessions.remove(session);

  void dispose() {
    _powerTimer?.cancel();
    for (final t in _motors.values) {
      t.cancel();
    }
    _motors.clear();
  }

  // -- One message -------------------------------------------------------

  /// Everything the projector sends back for the message [body], given
  /// without its outer brackets.
  String handle(String body, SimSession session) {
    final m = _message.firstMatch(body.trim());
    if (m == null) return _error('ERR', 9);
    final prefix = m[1]!;
    var data = m[6]!.trimRight();

    final checked = prefix.contains('&');
    if (checked) {
      final cut = body.lastIndexOf(' ') + 1;
      final given = int.tryParse(body.substring(cut));
      // A wrong checksum discards the message without a word.
      if (given != christieChecksum(body.substring(0, cut))) return '';
      data = data
          .substring(0, max(0, data.length - body.substring(cut).length))
          .trimRight();
    }

    final own = valueOf('ADR');
    final destination = m[2] == null ? null : int.parse(m[2]!);
    if (destination != null &&
        destination != own &&
        destination != _broadcast) {
      return '';
    }
    final from = m[3];
    final address = from == null
        ? ''
        : '${from.padLeft(5, '0')} ${own.toString().padLeft(5, '0')}';

    final code = m[4]!.toUpperCase();
    final key = m[5] == null ? code : '$code+${m[5]!.toUpperCase()}';
    String frame(String text) {
      if (!checked) return '($address$text)';
      final sum = '&$address$text ';
      return '($sum${christieChecksum(sum)})';
    }

    try {
      final replies = data.startsWith('?')
          ? _request(key, data.substring(1).trim(), session)
          : _set(key, _parameters(data), session);
      return [
        for (final r in replies) frame(r),
        if (prefix.contains('#')) '($body)',
        if (prefix.contains(r'$')) r'$',
      ].join();
    } on _Refused catch (e) {
      // The only error without the code of the message.
      final error = key == 'SST+ALRM' && e.code == 9
          ? '(65535 00000 ERR00009 "No status items")'
          : _error(key, e.code);
      return '$error${prefix.contains(r'$') ? '^' : ''}';
    }
  }

  String _error(String key, int number) =>
      '(65535 00000 ERR${number.toString().padLeft(5, '0')} '
      '${_quote('$key: ${_text(_errors[number]!)}')})';

  _Control _control(String key) {
    final control = _controls[key];
    if (control != null) return control;
    final code = key.split('+').first;
    final known =
        _controls.keys.any((k) => k.split('+').first == code) ||
        const {'PWR', 'PNG', 'SST', 'UID', 'LMV', 'LCB'}.contains(code);
    throw _Refused(known && key.contains('+') ? 102 : 101);
  }

  bool _enabled(_Control control) => switch (control.needs) {
    _Needs.nothing => true,
    _Needs.video => _videoOn,
    _Needs.on => _power == 1,
    _Needs.rgb => valueOf('LAS+MODE') == 1,
    _Needs.never => false,
  };

  // -- Requests ----------------------------------------------------------

  List<String> _request(String key, String data, SimSession session) {
    if (key == 'SST' || key.startsWith('SST+')) return _status(key, data);
    switch (key) {
      case 'PWR' when data.isEmpty:
        return ['PWR!${_number(_power)} "${_text(_powerTexts[_power]!)}"'];
      case 'PNG' when data.isEmpty:
        return ['PNG!070 001 000 000'];
      case 'UID' when data.isEmpty:
        return ['UID!${_quote(session.user ?? 'Default User')} 04'];
    }
    final control = _control(key);
    switch (data) {
      case '':
        final value = _number(control.value);
        final text = _valueText(control);
        return ['$key!$value${text == null ? '' : ' ${_quote(text)}'}'];
      case 'M' || 'm' when control.options == null:
        return ['$key!M${control.min} ${control.max}'];
      case 'L' when control.options != null:
        return [
          for (final o in control.options!)
            '$key!L001 ${o.enabled ? '001' : '000'} ${_number(o.id, 5)} '
                '${_quote(_isRussian ? o.ru : o.en)}',
          '$key!L111 "--END--"',
        ];
      case 'E':
        return ['$key!E${_enabled(control) ? '000' : '001'}'];
    }
    throw const _Refused(9);
  }

  String? _valueText(_Control control) {
    final option = control.options
        ?.where((o) => o.id == control.value)
        .firstOrNull;
    return option == null ? null : _text((option.en, option.ru));
  }

  List<String> _status(String key, String data) {
    final group = key == 'SST' ? null : key.substring(4);
    final Iterable<_Item> items;
    if (group == null) {
      items = _groups.expand((g) => _items.where((i) => i.group == g));
    } else if (group == 'ALRM') {
      final alarms = [
        for (final (n, i) in _items.where((i) => i.state != 0).indexed)
          _statusLine(i, group: group, index: n),
      ];
      if (alarms.isEmpty) throw const _Refused(9);
      if (data.isEmpty) return alarms;
      final alarm = alarms.elementAtOrNull(int.tryParse(data) ?? alarms.length);
      return alarm == null ? throw const _Refused(3) : [alarm];
    } else if (_groups.contains(group)) {
      items = _items.where((i) => i.group == group);
    } else {
      throw const _Refused(102);
    }
    if (data.isEmpty) return [for (final i in items) _statusLine(i)];
    final index = int.tryParse(data);
    final item = items.where((i) => i.index == index).firstOrNull;
    if (item == null) throw const _Refused(3);
    return [_statusLine(item)];
  }

  String _statusLine(_Item i, {String? group, int? index}) =>
      'SST+${group ?? i.group}!${_number(index ?? i.index)} '
      '${_number(i.state)} '
      '${_quote(_statusValue(i))} ${_quote(_isRussian ? i.ru : i.en)}';

  String _statusValue(_Item i) {
    final value = switch (i) {
      _Item(group: 'TEMP') => _temperature(int.parse(i.value)),
      _Item(group: 'SIGN', index: 50) => _hasPicture ? '60.00Hz' : 'N/A',
      _Item(group: 'SIGN', value: '') => _portValue(i),
      _ => i.value,
    };
    return _isRussian ? _russianValue(value) : value;
  }

  bool get _hasPicture => _power == 1 && signal && valueOf('SIN') == 1;

  String _portValue(_Item port) {
    if (!_videoOn) return 'N/A';
    final type = port.en.split(' ').first;
    if (port.index != 5001 || !signal) return '$type, (No Signal)';
    return '$type, 3840x2160 @ 60.00Hz (Good signal)';
  }

  String _temperature(int celsius) => valueOf('LOC+TEMP') == 0
      ? '$celsius \u00B0C'
      : '${(celsius * 9 / 5 + 32).round()} \u00B0F';

  // -- Sets --------------------------------------------------------------

  List<String> _set(String key, List<String> values, SimSession session) {
    if (key == 'UID') return _login(values, session);
    if (key == 'DEF' ||
        const {'LAS+EBLU', 'LAS+EGRN', 'LAS+ERED'}.contains(key)) {
      log('!!! $key: must never be sent to a real projector');
      throw _Refused(key == 'DEF' ? 115 : 102);
    }
    if (valueOf('RAL') == 1 && session.user == null) throw const _Refused(116);

    if (key == 'PWR') {
      final to = _single(values);
      if (to != 0 && to != 1) throw const _Refused(104);
      setPower(on: to == 1);
      return const [];
    }
    if (key == 'LMV' || key.startsWith('LMV+')) return _moveLens(key, values);
    if (key == 'LCB' || key == 'LCB+HOME' || key == 'LCB+ZOOM') {
      _needLens();
      if (key != 'LCB+HOME' && _single(values) != 1) throw const _Refused(104);
      if (key != 'LCB+ZOOM') {
        for (final (axis, _, _) in _axes) {
          _controls[axis]!.value = 0;
        }
      }
      return const [];
    }

    final control = _control(key);
    final to = _single(values);
    if (_axes.any((a) => a.$1 == key)) _needLens();
    if (!_enabled(control)) throw const _Refused(105);
    control.set(to);
    if (key == 'LAS+MODE') setValue('LAS+STAT', control.value);
    if (key == 'LCB+LOCK' && control.value == 1) _stopMotors();
    return const [];
  }

  int _single(List<String> values) {
    if (values.isEmpty) throw const _Refused(5);
    if (values.length > 1) throw const _Refused(4);
    return _integer(values.single);
  }

  int _integer(String text) => int.tryParse(text) ?? (throw const _Refused(3));

  List<String> _login(List<String> values, SimSession session) {
    if (values.isEmpty) {
      session.user = null;
      return const [];
    }
    if (values.length != 2) throw const _Refused(5);
    if (login == null || values[0] != login || values[1] != password) {
      throw const _Refused(116);
    }
    session.user = login;
    return const [];
  }

  /// Turns the projector on or off, with the warm-up and cool-down between.
  void setPower({required bool on}) {
    if (on == (_power == 1 || _power == 11)) return;
    _powerTimer?.cancel();
    _stopMotors();
    if (on) {
      _power = 11;
      _busyUntil = DateTime.now().add(_busyAfterPowerOn);
      _powerTimer = Timer(_warmUp, () {
        _power = 1;
        setValue('SHU', 0);
        log('power on');
      });
    } else {
      _power = 10;
      setValue('SHU', 1);
      setValue('ITP', 0);
      _powerTimer = Timer(_coolDown, () {
        _power = 0;
        log('power standby');
      });
    }
  }

  // -- Lens --------------------------------------------------------------

  void _needLens() {
    if (_power != 1 || valueOf('LCB+LOCK') == 1) throw const _Refused(105);
  }

  List<String> _moveLens(String key, List<String> values) {
    _needLens();
    if (key == 'LMV') {
      if (values.length < 4) throw const _Refused(5);
      if (values.length > 4) throw const _Refused(4);
      final to = values.map(_integer).toList();
      for (final (n, (axis, _, _)) in _axes.indexed) {
        _controls[axis]!.set(to[n]);
      }
      return const [];
    }
    final subcode = key.substring(4);
    for (final (axis, step, run) in _axes) {
      if (subcode == step) {
        _nudge(axis, _single(values));
        return const [];
      }
      if (subcode == run) {
        final direction = _single(values);
        if (direction.abs() > 1) throw const _Refused(104);
        _motors.remove(axis)?.cancel();
        if (direction != 0) {
          _motors[axis] = Timer.periodic(
            _motorTick,
            (_) => _nudge(axis, direction * _motorStep),
          );
        }
        return const [];
      }
    }
    throw const _Refused(102);
  }

  void _nudge(String axis, int steps) {
    final c = _controls[axis]!;
    c.set(c.value + steps);
  }

  void _stopMotors() {
    for (final t in _motors.values) {
      t.cancel();
    }
    _motors.clear();
  }

  // -- Changes from the console ------------------------------------------

  /// Puts a status item into [state], with [value] when given, and tells the
  /// connected clients as a projector with `EME 1` does. False when there is
  /// no such item.
  bool setStatus(String group, int index, int state, {String? value}) {
    final item = _items
        .where((i) => i.group == group && i.index == index)
        .firstOrNull;
    if (item == null) return false;
    if (group == 'TEMP' && value != null && int.tryParse(value) == null) {
      return false;
    }
    if (value != null) item.value = value;
    if (item.state == state) return true;
    item.state = state;
    if (valueOf('EME') == 0) return true;
    final (kind, start) = switch (state) {
      0 => ('FYI', ''),
      1 => ('ERR', 'System Warning: '),
      _ => ('ERR', 'System Error: '),
    };
    final change =
        '$start(SST+$group?${_number(index)}) '
        '${_isRussian ? item.ru : item.en} = ${_statusValue(item)}';
    final text = '(65535 00000 ${kind}00000 ${_quote(change)})';
    for (final s in _sessions) {
      s.send(text);
    }
    return true;
  }

  String describe() {
    final alarms = [
      for (final i in _items)
        if (i.state != 0) '${i.group} ${i.index}',
    ];
    return '$ip  $model  ${_powerTexts[_power]!.$1}, '
        'shutter ${valueOf('SHU') == 0 ? 'open' : 'closed'}, '
        'input ${valueOf('SIN')}, pattern ${valueOf('ITP')}, '
        'laser ${valueOf('LAS+POWR') / 10}%, '
        'signal ${signal ? 'on' : 'off'}, '
        'alarms ${alarms.isEmpty ? 'none' : alarms.join(', ')}, '
        '${_sessions.length} connected';
  }
}

// -- The network side --------------------------------------------------------

class ChristieSimServer {
  ChristieSimServer(this.projector, this.port);

  final SimChristie projector;
  final int port;
  final Set<Socket> _sockets = {};
  ServerSocket? _server;

  /// The port in use; differs from [port] when that is 0.
  int get boundPort => _server!.port;

  Future<void> start() async {
    if (_server != null) return;
    _server = await ServerSocket.bind(projector.ip, port);
    _server!.listen(_serve);
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    await server?.close();
    for (final s in _sockets.toList()) {
      s.destroy();
    }
  }

  Future<void> _serve(Socket socket) async {
    // RAL 0 switches the port off.
    if (projector.valueOf('RAL') == 0) return socket.destroy();
    _sockets.add(socket);
    void send(String text) {
      if (_sockets.contains(socket)) socket.add(utf8.encode(text));
    }

    unawaited(socket.done.then((_) {}, onError: (Object _) {}));
    final session = SimSession(send);
    projector.open(session);
    projector.log('connected');
    final scanner = ChristieFrameScanner();
    try {
      await for (final bytes in socket) {
        for (final body in scanner.add(bytes)) {
          final wait = projector.busyFor;
          if (wait > Duration.zero) await Future<void>.delayed(wait);
          final reply = projector.handle(body, session);
          // Never the password, not even a made-up one.
          final shown = body.toUpperCase().contains('UID "') ? 'UID ...' : body;
          projector.log('($shown) -> ${_short(reply)}');
          if (reply.isNotEmpty) send(reply);
        }
      }
    } on SocketException {
      // The client is gone.
    } finally {
      _sockets.remove(socket);
      projector
        ..close(session)
        ..log('disconnected');
      socket.destroy();
    }
  }

  static String _short(String reply) {
    if (reply.isEmpty) return 'no reply';
    return reply.length <= 90
        ? reply
        : '${reply.substring(0, 90)}... (${reply.length} characters)';
  }
}

const _help = '''
  list                               state of every projector
  power <n|all> on|standby           with warm-up and cool-down
  shutter <n|all> open|closed        moved on the projector itself
  sig <n|all> on|off                 signal of HDMI Port 1
  status <n|all> <group> <index> ok|warning|error [value]
                                     e.g. status 1 TEMP 2 warning 41
  lang <n|all> <0-8>                 0 English, 8 Russian
  net <n|all> on|off                 network cable
  quiet | verbose                    hide or show the messages''';

Future<void> main(List<String> args) async {
  Never usage(String text) {
    stdout.writeln(text);
    exit(64);
  }

  String? argument(String name) => args
      .where((a) => a.startsWith('--$name='))
      .firstOrNull
      ?.substring(name.length + 3);

  final numbers = args.where((a) => !a.startsWith('--'));
  final count = numbers.isEmpty ? 2 : int.tryParse(numbers.first) ?? 0;
  final base = InternetAddress.tryParse(argument('base') ?? '127.0.0.1');
  final port = int.tryParse(argument('port') ?? '$christiePort');
  final language = int.tryParse(argument('lang') ?? '0') ?? -1;
  final models = argument('models')?.split(',') ?? simModels;
  if (count < 1 || count > 250) usage('The count is 1 to 250.');
  if (base == null || base.type != InternetAddressType.IPv4) {
    usage('--base needs an IPv4 address, e.g. --base=192.168.0.101');
  }
  if (port == null || port < 1 || port > 65535) usage('--port is 1 to 65535.');
  if (language < 0 || language > 8) usage('--lang is 0 to 8.');
  if (!models.every(simModels.contains)) {
    usage('--models takes ${simModels.join(' and ')}, separated by a comma.');
  }
  final first = base.rawAddress;
  if (first[3] + count - 1 > 254) {
    usage('$count projectors from .${first[3]} run past .254.');
  }

  final projectors = [
    for (var i = 0; i < count; i++)
      SimChristie(
        i + 1,
        '${first[0]}.${first[1]}.${first[2]}.${first[3] + i}',
        model: argument('models') == null
            ? models[i % models.length]
            : models[min(i, models.length - 1)],
        language: language,
      ),
  ];
  for (final a in args.where((a) => a.startsWith('--login='))) {
    final parts = a.substring('--login='.length).split(':');
    final n = int.tryParse(parts.first) ?? 0;
    if (parts.length < 3 || n < 1 || n > count) {
      usage('--login needs <n>:<user>:<password> with n in 1-$count.');
    }
    projectors[n - 1]
      ..login = parts[1]
      ..password = parts.skip(2).join(':')
      ..setValue('RAL', 1);
  }
  if (args.contains('--demo-errors')) {
    // The two warnings the recorded M 4K25 RGB had, and an error.
    projectors.first
      ..setStatus('SYST', 7, 1, value: 'Uncalibrated')
      ..setStatus('SYST', 29, 1, value: 'Not Detected');
    if (count > 1) projectors[1].setStatus('TEMP', 2, 2, value: '58');
  }

  var verbose = true;
  final servers = <ChristieSimServer>[];
  for (final p in projectors) {
    p.log = (line) {
      if (!verbose && !line.startsWith('!!!')) return;
      final now = DateTime.now().toIso8601String().substring(11, 23);
      stdout.writeln('$now  ${p.ip}  $line');
    };
    final server = ChristieSimServer(p, port);
    try {
      await server.start();
    } on SocketException catch (e) {
      stdout.writeln(
        'Cannot listen on ${p.ip}:$port (${e.osError?.message ?? e.message}). '
        'See the top of tool/projector_simulator.dart to add an address.',
      );
      exit(1);
    }
    servers.add(server);
    stdout.writeln('  ${p.ip}:$port  ${p.model}');
  }
  stdout.writeln('Type "help" for console commands. Ctrl+C to stop.\n');

  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((
    line,
  ) async {
    final parts = line.trim().split(RegExp(r'\s+'));
    switch (parts) {
      case ['']:
        return;
      case ['quiet']:
        verbose = false;
        return;
      case ['verbose']:
        verbose = true;
        return;
      case ['list']:
        for (final p in projectors) {
          stdout.writeln(p.describe());
        }
        return;
    }
    final n = parts.length < 2 ? null : int.tryParse(parts[1]);
    final targets = parts.length > 1 && parts[1] == 'all'
        ? servers
        : [if (n != null && n >= 1 && n <= count) servers[n - 1]];
    var understood = targets.isNotEmpty;
    for (final s in targets) {
      understood = await _command(s, [parts.first, ...parts.skip(2)]);
      if (!understood) break;
      stdout.writeln(s.projector.describe());
    }
    if (!understood) stdout.writeln(_help);
  });
}

/// Runs one console command on one projector; false when it makes no sense.
Future<bool> _command(ChristieSimServer server, List<String> words) async {
  final p = server.projector;
  switch (words) {
    case ['power', final to && ('on' || 'standby')]:
      p.setPower(on: to == 'on');
    case ['shutter', final to && ('open' || 'closed')]:
      p.setValue('SHU', to == 'open' ? 0 : 1);
    case ['sig', final to && ('on' || 'off')]:
      p.signal = to == 'on';
    case ['net', 'on']:
      await server.start();
    case ['net', 'off']:
      await server.stop();
    case ['lang', final to] when RegExp(r'^[0-8]$').hasMatch(to):
      p.setValue('LOC+LANG', int.parse(to));
    case [
      'status',
      final group,
      final index,
      final state && ('ok' || 'warning' || 'error'),
      ...final value,
    ]:
      return p.setStatus(
        group.toUpperCase(),
        int.tryParse(index) ?? -1,
        const ['ok', 'warning', 'error'].indexOf(state),
        value: value.isEmpty ? null : value.join(' '),
      );
    default:
      return false;
  }
  return true;
}
