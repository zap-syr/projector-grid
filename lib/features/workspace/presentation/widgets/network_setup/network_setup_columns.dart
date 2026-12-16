import 'package:material_ui/material_ui.dart';

/// The fill of a ticked row and of the selection bar above the table, so the
/// bar reads as the same selection.
Color networkSelectedFill(ColorScheme scheme) =>
    scheme.primary.withValues(alpha: 0.10);

/// Row height of the results table and of its skeleton rows.
const double kNetworkRowHeight = 48;

/// Height of the column header row.
const double kNetworkHeaderHeight = 34;

/// Room under the list for the sideways scroll bar, which stays on while the
/// table is wider than the card: the thumb gets its own strip instead of
/// covering the last row.
const double kNetworkScrollbarTrack = 12;

// Room for the header's checkbox and menu arrow in one hover shape.
const double _checkWidth = 56;
// 255.255.255.255 in mono plus the widest pill (`other subnet`).
const double _ipWidth = 256;
const double _macWidth = 160;
// The reply's serial field holds 16 characters.
const double _serialWidth = 156;
const double _accountWidth = 124;
const double _actionWidth = 46;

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
        // The cell places its own content: a row checkbox 6 px in, the
        // header's control at the edge with its checkbox 6 px in, so the
        // marks line up in one column.
        SizedBox(
          width: _checkWidth,
          child: Align(alignment: Alignment.centerLeft, child: check),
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
