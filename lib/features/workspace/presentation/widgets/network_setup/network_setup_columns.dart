import 'package:material_ui/material_ui.dart';

/// Row height of the results table and of its skeleton rows.
const double kNetworkRowHeight = 48;

/// Height of the column header row.
const double kNetworkHeaderHeight = 34;

const double _checkWidth = 48;
const double _ipWidth = 230;
const double _macWidth = 168;
const double _serialWidth = 130;
const double _accountWidth = 130;
const double _actionWidth = 54;

/// The Model column flexes; this is the least it gets before the table
/// scrolls sideways.
const double _modelMinWidth = 170;

/// Narrower than this the table scrolls horizontally.
const double kNetworkTableMinWidth =
    _checkWidth +
    _modelMinWidth +
    _ipWidth +
    _macWidth +
    _serialWidth +
    _accountWidth +
    _actionWidth;

/// One table line: the same seven columns for the header, a unit and a
/// skeleton row, so they line up.
class NetworkSetupRowLayout extends StatelessWidget {
  const NetworkSetupRowLayout({
    super.key,
    required this.check,
    required this.model,
    required this.ip,
    required this.mac,
    required this.serial,
    required this.account,
    required this.action,
  });

  final Widget check;
  final Widget model;
  final Widget ip;
  final Widget mac;
  final Widget serial;
  final Widget account;
  final Widget action;

  static Widget _cell(double? width, Widget child) {
    final padded = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Align(alignment: Alignment.centerLeft, child: child),
    );
    return width == null
        ? Expanded(child: padded)
        : SizedBox(width: width, child: padded);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: _checkWidth,
          child: Center(child: check),
        ),
        _cell(null, model),
        _cell(_ipWidth, ip),
        _cell(_macWidth, mac),
        _cell(_serialWidth, serial),
        _cell(_accountWidth, account),
        SizedBox(
          width: _actionWidth,
          child: Center(child: action),
        ),
      ],
    );
  }
}
