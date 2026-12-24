// Loopback NTCONTROL projector simulator.
//
//   dart run tool/projector_simulator.dart [count] [--demo-errors]
//                                         [--base=192.168.0.101]
//                                         [--login=<n>:<user>:<password>]...
//                                         [--latency=<ms>] [--log-brightness]
//                                         [--models=<name>,<name>,...]
//
// Starts [count] (default 6, max 250) fake projectors on 127.0.0.1,
// 127.0.0.2, … — each on the NTCONTROL port, unprotected (`NTCONTROL 0`) —
// and writes a project file with one card per projector laid out in a grid.
// Open that file in the app (File → Open) to exercise polling, controls and
// Alignment mode without real hardware. Ctrl+C stops the simulator.
//
// Each projector keeps its own state: power (with short warm-up/cool-down),
// shutter, input, test pattern and shutter fade times, and answers every
// query the app's poll cycle sends. Projector 2 starts with a 2.0 s fade-in
// so Alignment mode's fade zeroing and restore show up in the event log.
// Every command is printed as it arrives.
//
// The shutter answers as measured on one PT-RQ25KE: the reply to OSH, OSH:0 and
// OSH:1 is the echo; QSH says closed at once when it closes, with any fade, and
// open only after the fade in plus 0.6 s; a second OSH turns round the state
// the shutter is heading for, so a closing during an opening leaves QSH at 1.
//
// --models=<name>,<name>,... gives a mixed selection: projector n answers QID
// with the nth name (the last one repeats when there are fewer names than
// projectors), and the project file names its card the same. Without it every
// projector is a PT-RQ35K2. Only the name changes, not the rest of what a
// projector does, except for the older models of the Free Grid (below).
//
// Edge Blending / Black Level (the Edge Blending dialog): every register in
// its wire family, with the app's limits answered by ER402. Projector 1
// starts blended on Left/Right with non-zero black levels and border widths;
// the others start at the RQ25K factory values (mode Off, all levels 0).
//
// Geometry Correction (the Geometry Correction dialog): every Keystone,
// Curved and Corner register, the mode and Quad Pixel Drive, with their
// ranges answered by ER402. Projector 1 starts in Keystone (V +20, H +8),
// projector 2 in Curved Correction (arcs 30 / -20, throw ratio 0.8), the
// others with correction off.
//
// Free Grid (the PC-1 / PC-2 / PC-3 warp memories, Geometry dialog): the model
// id (QVX:MIDS1), the binary table frames (the `01`-prefixed commands) and
// the QVX:GDTS1 / QVX:GGNS1 stored time and control point counts, all answered
// by the tests' FakeWarpProjector (test/helpers), one per projector. The mode
// GMMI0 also takes 3, 4, 5 (PC-1 to PC-3) on these projectors; it stays the
// one value shared with Keystone / Curved / Corner. Each binary frame prints
// as one line (type, size, reply). Like a PT-RQ25KE, they reject the point
// marks (ack status 0x1) after every power on until a DISPLAY GRID frame came.
//   projector 1  MIDS1=0028:00:26  4K class, 3 bits, as a PT-RQ25K: supported.
//                PC-1 holds a gentle barrel table (control grid 9 x 7) with a
//                stored time; PC-2 and PC-3 are empty.
//   projector 2  MIDS1=0022:00:26  WUXGA class, 4 bits, no inverse, as a
//                PT-RZ34KE: supported. All three memories are empty.
//   projector 3  MIDS1=0024:00:30  a row the app does not understand (its
//                neutral table does not fit its bits): the dialog shows the
//                unsupported-format notice. All memories are empty.
//   projector 4+ QVX:MIDS1 answers ER401 and a binary frame ERR1, like a
//                projector without the feature: no Free Grid tile.
//   older model  a projector of any number whose --models name is one the app
//                knows by name (RZ970, RZ770, RZ670, RZ660, RZ12K, RS11K,
//                RZ31K, RS30K, RQ13K, RQ32K): QVX:MIDS1 answers ER401, but it
//                takes the binary frames of the table types it really has (FF
//                8B for the others) and has the memories. PC-1 holds the
//                barrel table, PC-2 and PC-3 are empty. It keeps no stored
//                time and no control point counts: QVX:GDTS1 and QVX:GGNS1
//                answer ER401 as on a real one, and so do the two writes (an
//                assumption). Its start-up line says that it is one.
//   warp <n|all>   prints each memory: stored time, control points, table.
//
// Self-diagnosis codes (QVX:ERRS2, see the panasonic-ntcontrol skill's
// Self-diagnosis codes) are set while it runs, by typing into its console:
//   err 3 F305 U200   projector 3 reports these codes
//   err all F011      every projector reports them
//   clear 3 | clear all
//   list              who reports what
// --demo-errors starts with a set that covers the app's Errors cell: a
// warning, a critical, five codes on one projector, an unknown code.
//
// The input signal (QVX:NSGS1), for the Signal lost alert:
//   sig 3 off | sig 3 on   cable out / back in on projector 3
//   sig all blip           a ~1 s pull: ~3.5 s without signal, like hardware
// While the signal is gone a powered-on projector answers ER401 for the
// first ~1.5 s (re-locking), then NSGS1=NO SIGNAL.
//
// The network link, for Offline cards:
//   net 3 off | net 3 on   network cable out / back in on projector 3
// While offline the listener is closed, so even the app's bare TCP
// reachability check fails, as with a pulled cable.
//
// Brightness Control (the single and the multi-select dialog): per projector,
// the operating mode (OPEI1: +00000 normal, +00001 eco, +00021 quiet, +00101 to
// +00103 user 1 to 3), Light output (LOPI2) and Max light output (LOPI3) in
// tenths of a percent, 80 to 1000. Each mode keeps its own Light output, and
// each User mode its own Max.
//   Normal     Max fixed at 100%; LOPI3 answers ER401.
//   Eco, Quiet Max fixed at 80%; LOPI3 answers ER401.
//   User 1-3   Max is stored and writable (LOPI3).
// A LOPI2 write above the mode's Max, or outside 80 to 1000, answers ER402 and
// changes nothing; so does a LOPI3 write outside 80 to 1000, and an OPEI1 value
// that is not one of the six. ASSUMPTION (not measured on hardware): lowering
// Max below the stored Light output pulls that Light output down to the new Max.
// Units start mixed so a multi-selection shows Mixed values: unit n starts in
// the mode (n - 1) mod 6 of normal, eco, quiet, user1, user2, user3, with
// levels seeded by n, and every third unit sits at its mode's ceiling.
//   mode <n|all> <normal|eco|quiet|user1|user2|user3>
//   light <n|all> <percent>   Light output in the unit's current mode, e.g. 72.5
//   max <n|all> <percent>     Max light output (User modes only), e.g. 85
//   list                      also shows mode, light and max of every unit
// Console values go through the same checks as a wire write.
// --log-brightness also prints the OPEI1 / LOPI2 / LOPI3 queries (they repeat
// on every dialog open, so they are off by default; writes are always printed).
//
// Command Library values: the query of every Library entry the model takes (by
// its name, see --models) answers with a value, and a set command changes it.
// An entry the model does not take answers ER401, and so does every entry
// unless the projector is on. While the signal is gone the picture values
// answer ER401 as well. The detected lens (QVX:LNES6) answers a lens name. Quad
// Pixel Drive and the shutter fades are the values described above.
//   values <n|all>                    every entry with its value
//   value <n|all> <entry> <value>     changed on the projector itself, e.g.
//                                     value 1 picture-mode cinema
//                                     value 1 contrast 40, value 1 freeze on
//                                     value 1 lens ET-D3LEU100 (`-`: no name)
//   unreadable <n|all> <entry>        its query answers ER401 (also `lens`)
//   readable <n|all> <entry>          it answers again
//
// Login, to test a wrong password (ERRA):
//   --login=<n>:<user>:<password>   repeatable, e.g. --login=5:admin1:secret
// Projector n then answers the protected handshake `NTCONTROL 1 <token>` (8 hex
// chars, new per connection) as a real projector does, and expects every command
// to start with md5("<user>:<password>:<token>") as 32 hex chars plus `00`. A
// wrong hash is answered by a bare `ERRA` (no `00` prefix). The generated project
// file carries the user and password of that card. Other projectors stay
// unprotected.
//
// Connections in flight, across all projectors (the app must never hold more
// than 8 at once during a burst): a connection counts from accept to close.
// The console prints `in flight: <now> (peak <max>)` once a second when the
// count changed, and `new peak: <n>` the moment the peak rises.
//   peak           prints the current count and the peak
//   peak reset     starts the peak again from the current count
//   latency <ms>   changes the reply delay while running
// A client that connects and closes without a command (the app's reachability
// check) is released at once. Write lines and in-flight lines start with a
// HH:mm:ss.mmm timestamp.
//   power <n|all> on|standby   same as the app's PON / POF (warm-up, cool-down)
// --latency=<ms> delays every reply (default 0). The replies take ~1 ms
// otherwise, so a burst rarely overlaps; use --latency=30 to measure it.
//
// Windows routes the whole 127.0.0.0/8 range to loopback out of the box;
// macOS only has 127.0.0.1 — add aliases first:
//   for i in $(seq 2 6); do sudo ifconfig lo0 alias 127.0.0.$i up; done
//
// --base=<ip> puts the first projector on <ip> and counts up its last octet,
// for screenshots with LAN-looking addresses (192.168.0.101, .102, …). Those
// addresses must exist on this machine first, each as a /32 so they don't
// clash with a real 192.168.0.0/24 network; pick ones no device on it uses.
//   Windows (admin; a Microsoft KM-TEST Loopback Adapter, added once through
//   Device Manager, Action, Add legacy hardware, Network adapters,
//   Microsoft, here named "Loopback"):
//     for /L %i in (101,1,116) do netsh interface ipv4 add address
//       "Loopback" 192.168.0.%i 255.255.255.255
//   (not skipassource: with no source address left on the adapter,
//   connecting to them fails as "unreachable host")
//   macOS:
//     for i in $(seq 101 116); do
//       sudo ifconfig lo0 alias 192.168.0.$i netmask 255.255.255.255; done
// Remove them again with `netsh interface ipv4 delete address "Loopback"
// 192.168.0.<n>` or `sudo ifconfig lo0 -alias 192.168.0.<n>`.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:projector_grid/core/services/warp_transfer.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_entry.dart';
import 'package:projector_grid/features/workspace/domain/projector_series.dart';
import 'package:projector_grid/features/workspace/domain/shutter_commands.dart';
import 'package:projector_grid/features/workspace/domain/warp_codec.dart';
import 'package:projector_grid/features/workspace/domain/warp_control_grid.dart';
import 'package:projector_grid/features/workspace/domain/warp_model_caps.dart';

import '../test/helpers/fake_warp_projector.dart';

// ── Config ───────────────────────────────────────────────────────────────────
const int defaultCount = 6;
const int port = 1024;
const String defaultModel = 'PT-RQ35K2';
const int gridColumns = 3;
const Duration warmUp = Duration(seconds: 4);
const Duration coolDown = Duration(seconds: 2);

/// How long after the fade in `QSH` reports an opening.
const Duration openingReportDelay = Duration(milliseconds: 600);

// Card grid matching WorkspaceNotifier.addProjectors (140×100 cards,
// 20 px horizontal / 40 px vertical gaps, origin 40,40).
const double _cardWidth = 140;
const double _cardHeight = 100;

// Set from the command line in main().
Duration replyLatency = Duration.zero;
bool logBrightness = false;

// Connections in flight across all projectors.
int _inFlight = 0;
int _peak = 0;

class SimProjector {
  SimProjector(int index, String ip, {String model = defaultModel})
    : this._(
        index,
        ip,
        model,
        // An older model does not answer the query, whatever its number.
        warpModelCapsFor(mids: null, qid: model) == null
            ? _midsById[index]
            : null,
      );

  SimProjector._(this.index, this.ip, this.model, this.mids)
    : fadeIn = index == 2 ? '2.0' : '0.0',
      serial = 'SIM${index.toString().padLeft(5, '0')}',
      warpCaps = warpModelCapsFor(
        mids: mids == null ? null : 'MIDS1=$mids',
        qid: model,
      );

  /// The `QVX:MIDS1` value by projector number; the others have no Free Grid,
  /// unless they are an older model.
  static const _midsById = {1: '0028:00:26', 2: '0022:00:26', 3: '0024:00:30'};

  /// The Free Grid memories, null on a projector without the feature.
  late final FakeWarpProjector? warp = warpCaps == null
      ? null
      : (FakeWarpProjector()
          ..marksNeedGrid = true
          // Null for a newer model: it takes every type.
          ..tableBases = olderModelTableBases[warpCaps!.id]
          ..keepsStoredValues = warpCaps!.keepsStoredValues);

  /// The row the app finds for this projector, null without the feature.
  final WarpModelCaps? warpCaps;

  /// The `QVX:MIDS1` value; null when the query answers ER401.
  final String? mids;

  /// One of the older models with the Free Grid that the app knows by name.
  bool get isOlderFreeGridModel => warpCaps != null && mids == null;

  /// The start-up line of this projector.
  String get startLine =>
      '$ip  $model'
      '${isOlderFreeGridModel ? '  older model: no MIDS1, Free Grid by name' : ''}';

  final int index;
  final String serial;
  final String ip;

  /// The `QID` answer.
  final String model;

  // POWI1 codes: 1 standby, 2 turning on, 3 on, 4 cooling.
  int power = 3;

  /// Where the shutter is or is heading for: 0 open, 1 closed.
  String shutter = '0';

  /// Until then an opening is still reported as closed.
  DateTime? _openAt;

  void _moveShutter(String to) {
    if (to == shutter) return;
    shutter = to;
    final fade = Duration(
      milliseconds: ((double.tryParse(fadeIn) ?? 0) * 1000).round(),
    );
    _openAt = to == '0' ? clock.now().add(openingReportDelay + fade) : null;
  }

  String get _reportedShutter {
    final openAt = _openAt;
    return openAt != null && clock.now().isBefore(openAt) ? '1' : shutter;
  }

  String input = 'HD1';
  String pattern = '00';
  String fadeIn;
  String fadeOut = '0.0';

  /// Set by --login: the unit then uses the protected handshake.
  String? login;
  String? password;

  late final BrightnessSim brightness = BrightnessSim(index);

  /// Active self-diagnosis codes, sent space-separated after `ERRS2=`.
  List<String> errors = [];

  /// When the source signal went, or null while it is there.
  DateTime? signalLostAt;

  /// The NTCONTROL listener, null while the network cable is out.
  ServerSocket? server;
  bool get offline => server == null;

  Future<void> goOnline() async {
    if (server != null) return;
    server = await ServerSocket.bind(ip, port);
    server!.listen((socket) => _serve(socket, this));
  }

  Future<void> goOffline() async {
    final s = server;
    server = null;
    await s?.close();
  }

  void setSignal(bool present) =>
      signalLostAt = present ? null : (signalLostAt ?? DateTime.now());

  String get _signal {
    final lost = signalLostAt;
    if (power != 3) return 'ER401';
    if (lost == null) return 'NSGS1=1080/60p';
    return DateTime.now().difference(lost) < const Duration(milliseconds: 1500)
        ? 'ER401'
        : 'NSGS1=NO SIGNAL';
  }

  String get powerName => switch (power) {
    1 => 'standby',
    2 => 'turning on',
    3 => 'on',
    _ => 'cooling',
  };

  void _powerTo(int transitional, int target, Duration delay) {
    power = transitional;
    Timer(delay, () => power = target);
  }

  late final EdgeBlendSim edgeBlend = EdgeBlendSim(demo: index == 1);
  late final GeometrySim geometry = GeometrySim(
    index: index,
    warpModes: warp != null,
  );

  late final CatalogSim catalog = CatalogSim(model);

  String reply(String cmd) {
    if (catalog.hides(cmd)) return 'ER401';
    final blend = edgeBlend.reply(cmd);
    if (blend != null) return blend;
    final geo = geometry.reply(cmd);
    if (geo != null) return geo;
    final light = brightness.reply(cmd);
    if (light != null) return light;
    if (cmd == 'QVX:MIDS1' && mids != null) return 'MIDS1=$mids';
    final warpReply = warp?.handleAscii(cmd);
    if (warpReply != null) return warpReply;
    if (cmd == 'PON') {
      if (power == 1 || power == 4) {
        warp?.powerCycled();
        _powerTo(2, 3, warmUp);
      }
      return 'PON';
    }
    if (cmd == 'POF') {
      if (power == 3 || power == 2) _powerTo(4, 1, coolDown);
      return 'POF';
    }
    if (cmd.startsWith('OSH:')) {
      _moveShutter(cmd.substring(4));
      return cmd;
    }
    if (cmd == kShutterToggleCommand) {
      _moveShutter(shutter == '0' ? '1' : '0');
      return cmd;
    }
    if (cmd.startsWith('OTS:')) return pattern = cmd.substring(4);
    if (cmd.startsWith('IIS:')) return input = cmd.substring(4);
    if (cmd.startsWith('VXX:SEFS1=')) {
      return 'SEFS1=${fadeIn = cmd.substring(10)}';
    }
    if (cmd.startsWith('VXX:SEFS2=')) {
      return 'SEFS2=${fadeOut = cmd.substring(10)}';
    }
    return switch (cmd) {
      'QID' => model,
      'QSN' => serial,
      'QVX:POWI1' => 'POWI1=+0000$power',
      'QSH' => _reportedShutter,
      'QIN' => input,
      'QTS' => pattern,
      'QVX:NSGS1' => _signal,
      'QVX:RTMS1' => 'RTMS1=${1200 + index * 37}',
      'QVX:LRTS3=00' => 'LRTS3=00:${800 + index * 21}',
      'QTM:0' => '00${24 + index % 5}/0075',
      'QTM:1' => '00${38 + index % 7}/0100',
      'QVX:VMOI2' => 'VMOI2=+00230',
      'QVX:ERRS2' => 'ERRS2=${errors.join(' ')}',
      'QVX:SEFS1' => 'SEFS1=$fadeIn',
      'QVX:SEFS2' => 'SEFS2=$fadeOut',
      // Anything else (lens moves, picture settings, …) is acknowledged.
      _ =>
        catalog.reply(cmd, on: power == 3, signal: signalLostAt == null) ??
            (cmd.startsWith('Q') ? 'ER401' : cmd),
    };
  }
}

/// The values of the Command Library's entries on one projector, see the
/// header. Each is kept as the command that sets it.
class CatalogSim {
  CatalogSim(this.model);

  final String model;
  String lens = 'ET-D75LE20';

  /// The queries that answer ER401 until they are made readable again.
  final Set<String> unreadable = {};
  final Map<String, String> _values = {};

  static const lensQuery = 'QVX:LNES6';
  static const _toggleInput = 'VXX:BACI1=+00010';

  /// The entries whose query answers ER401 while there is no signal.
  static const _needSignal = {
    'contrast',
    'brightness',
    'color',
    'tint',
    'sharpness',
    'noise-reduction',
    'digital-cinema-reality',
    'frame-response',
    'hlg-system-gamma',
    'gradation-smoother',
    'frame-lock',
    'digital-zoom-mode',
    'digital-zoom',
    'aspect',
    'color-format',
  };

  bool _listed(Set<String> series, Set<String> maySeries) {
    final own = seriesOf(model);
    return own == null || series.contains(own) || maySeries.contains(own);
  }

  bool _has(LibraryOption o) =>
      o.series == null || _listed(o.series!, o.maySeries);

  /// The entries with a query that the model takes.
  late final List<LibraryEntry> entries = [
    for (final e in kLibraryCatalog)
      if (e.query != null &&
          (e.series.isEmpty || _listed(e.series, e.maySeries)))
        e,
  ];

  bool hides(String cmd) => unreadable.contains(cmd);

  /// The commands [entry] takes on this model; of a number, none.
  Map<String, String> _commandsOf(LibraryEntry entry) => switch (entry.kind) {
    ToggleKind(:final on, :final off) => {'off': off, 'on': on},
    ChoiceKind(:final options) => {
      for (final o in options)
        if (_has(o)) o.id: o.command,
    },
    _ => const {},
  };

  bool _sets(LibraryEntry entry, String cmd) => switch (entry.kind) {
    final ValueKind kind => kind.numberIn(cmd) != null,
    _ => _commandsOf(entry).containsValue(cmd),
  };

  String _value(LibraryEntry entry) =>
      _values[entry.id] ??= switch (entry.kind) {
        final ValueKind kind => kind.command(kind.start),
        _ => _commandsOf(entry).values.first,
      };

  /// The answer to a query of an entry or of the lens, null for any other
  /// command; a set command is taken over on the way.
  String? reply(String cmd, {required bool on, required bool signal}) {
    if (cmd == lensQuery) return on ? 'LNES6=$lens' : 'ER401';
    for (final e in entries) {
      if (cmd == e.query) {
        final readable = on && (signal || !_needSignal.contains(e.id));
        return readable ? _text(e) : 'ER401';
      }
      if (!_sets(e, cmd)) continue;
      _values[e.id] = cmd != _toggleInput
          ? cmd
          : _value(e).endsWith('1')
          ? 'VXX:BACI1=+00002'
          : 'VXX:BACI1=+00001';
    }
    return null;
  }

  /// The value as a projector writes it: the command after its colon, without
  /// the letter of the QAI queries, the balance with one zero fewer.
  String _text(LibraryEntry entry) {
    final command = _value(entry);
    final text = command.substring(command.indexOf(':') + 1);
    if (entry.query!.startsWith('QAI:')) return text.substring(1);
    return entry.query == 'QBL'
        ? text.replaceFirstMapped(RegExp('^(-?)0'), (m) => m[1]!)
        : text;
  }

  /// The query of the entry [id], or of the `lens`; null for an id the model
  /// has nothing for.
  String? queryOf(String id) => id == 'lens'
      ? lensQuery
      : entries.where((e) => e.id == id).firstOrNull?.query;

  /// The command that gives the entry [id] the value [word]: an option id,
  /// on, off or a number. Null when there is none.
  String? commandFor(String id, String word) {
    final entry = entries.where((e) => e.id == id).firstOrNull;
    if (entry == null) return null;
    if (entry.kind case final ValueKind kind) {
      final number = kind.parse(word);
      return number != null && kind.holds(number) ? kind.command(number) : null;
    }
    return _commandsOf(entry)[word];
  }
}

/// The operating modes of OPEI1 with their wire values.
enum SimMode {
  normal('+00000'),
  eco('+00001'),
  quiet('+00021'),
  user1('+00101'),
  user2('+00102'),
  user3('+00103');

  const SimMode(this.wire);
  final String wire;

  bool get isUser => this == user1 || this == user2 || this == user3;

  /// Max light output the mode fixes (tenths of a percent), null in a User mode.
  int? get fixedMax => switch (this) {
    normal => 1000,
    eco || quiet => 800,
    user1 || user2 || user3 => null,
  };

  static SimMode? fromWire(String s) {
    for (final m in values) {
      if (m.wire == s) return m;
    }
    return null;
  }

  static SimMode? fromName(String s) {
    for (final m in values) {
      if (m.name == s.toLowerCase()) return m;
    }
    return null;
  }
}

/// Brightness Control registers: OPEI1, LOPI2 (Light output) and LOPI3 (Max
/// light output), see the header. Values are tenths of a percent.
class BrightnessSim {
  BrightnessSim(int index) {
    mode = SimMode.values[(index - 1) % SimMode.values.length];
    // Every third unit sits at the ceiling of each of its modes.
    final atCeiling = index % 3 == 0;
    for (final m in SimMode.values) {
      if (m.isUser) {
        userMax[m] = 1000 - ((index * 90 + m.index * 40) % 400);
      }
      final ceiling = maxOf(m);
      light[m] = atCeiling
          ? ceiling
          : minLight +
                ((index * 137 + m.index * 53) % (ceiling - minLight + 1));
    }
  }

  static const int minLight = 80;
  static const int maxLight = 1000;

  late SimMode mode;
  final light = <SimMode, int>{};
  final userMax = <SimMode, int>{};

  int maxOf(SimMode m) => m.fixedMax ?? userMax[m]!;

  /// The reply, or null when [cmd] is not a brightness command.
  String? reply(String cmd) {
    switch (cmd) {
      case 'QVX:OPEI1':
        return 'OPEI1=${mode.wire}';
      case 'QVX:LOPI2':
        return 'LOPI2=${EdgeBlendSim._nt(light[mode]!)}';
      case 'QVX:LOPI3':
        return mode.isUser
            ? 'LOPI3=${EdgeBlendSim._nt(userMax[mode]!)}'
            : 'ER401';
    }
    if (!cmd.startsWith('VXX:')) return null;
    final eq = cmd.indexOf('=');
    if (eq < 0) return null;
    final key = cmd.substring(4, eq);
    final value = cmd.substring(eq + 1);
    final error = switch (key) {
      'OPEI1' => setMode(SimMode.fromWire(value)),
      'LOPI2' => setLight(int.tryParse(value)),
      'LOPI3' => setMax(int.tryParse(value)),
      _ => 'none',
    };
    if (error == 'none') return null;
    return error ?? '$key=$value';
  }

  /// Each setter returns null on success, else the error reply.
  String? setMode(SimMode? m) {
    if (m == null) return 'ER402';
    mode = m;
    return null;
  }

  String? setLight(int? n) {
    if (n == null || n < minLight || n > maxLight || n > maxOf(mode)) {
      return 'ER402';
    }
    light[mode] = n;
    return null;
  }

  String? setMax(int? n) {
    if (!mode.isUser) return 'ER401';
    if (n == null || n < minLight || n > maxLight) return 'ER402';
    userMax[mode] = n;
    // ASSUMPTION: the projector pulls Light output down to a lowered Max.
    if (light[mode]! > n) light[mode] = n;
    return null;
  }

  static String percent(int tenths) => '${(tenths / 10).toStringAsFixed(1)}%';

  String describe() {
    final fixed = mode.fixedMax != null ? ' (fixed)' : '';
    return 'mode ${mode.name}  light ${percent(light[mode]!)}  '
        'max ${percent(maxOf(mode))}$fixed';
  }
}

/// Edge Blending and Black Level registers of a 3840x2400 (Tier A) model,
/// in the three wire families and with the limits measured live: a write that
/// breaks one is refused with ER402 and the value stays.
class EdgeBlendSim {
  EdgeBlendSim({required bool demo}) {
    if (!demo) return;
    // Projector 1: something to look at on both tabs, including an
    // Interlocked flag with unequal channels (set "elsewhere").
    vxx
      ..['EDBI0'] = 1
      ..['ELWI0'] = 600
      ..['ERWI0'] = 600
      ..['EBII2'] = 1
      ..['EBII3'] = 1;
    legacy
      ..['GL'] = 1
      ..['GR'] = 1
      ..['EL'] = 40
      ..['JL'] = 120
      ..['JB'] = 80;
    rgbw
      ..['JI'] = '010,012,014,016'
      ..['JO'] = '005,005,005,005'
      ..['EBBS0'] = '020,030,040,050'
      ..['EBBS2'] = '008,000,004,000'
      ..['EBBS3'] = '000,006,000,006';
  }

  static const int h = 3840;
  static const int v = 2400;

  static const _edges = [
    (start: 'EU', width: 'EUWI0', border: 'JU', opposite: 'EBWI0', span: v),
    (start: 'EB', width: 'EBWI0', border: 'JB', opposite: 'EUWI0', span: v),
    (start: 'EL', width: 'ELWI0', border: 'JL', opposite: 'ERWI0', span: h),
    (start: 'ER', width: 'ERWI0', border: 'JR', opposite: 'ELWI0', span: h),
  ];

  /// `VXX:KEY=+0000N` / `QVX:KEY` → `KEY=+0000N`. Widths default to the
  /// RQ25K's factory values.
  final vxx = <String, int>{
    'EDBI0': 0,
    'EATI1': 0,
    'EBMI1': 0,
    'EUWI0': 240,
    'EBWI0': 240,
    'ELWI0': 384,
    'ERWI0': 384,
    for (var i = 1; i <= 6; i++) 'EBII$i': 0,
  };

  /// `VEU:0010` / `QEU` → bare unpadded `10`.
  final legacy = <String, int>{
    for (final k in ['GU', 'GB', 'GL', 'GR', 'GM']) k: 0,
    for (final e in _edges) ...{e.start: 0, e.border: 0},
  };

  /// `VJI:W,R,G,B` / `QJI` → bare tuple; `EBBSn` goes through VXX and
  /// answers `EBBSn=W,R,G,B`.
  final rgbw = <String, String>{
    for (final k in ['JI', 'JO', 'EBBS0', 'EBBS1', 'EBBS2', 'EBBS3'])
      k: '000,000,000,000',
  };

  /// The reply, or null when [cmd] isn't an edge blending command.
  String? reply(String cmd) {
    if (cmd.startsWith('QVX:')) {
      final key = cmd.substring(4);
      if (vxx.containsKey(key)) return '$key=${_nt(vxx[key]!)}';
      if (rgbw.containsKey(key)) return '$key=${rgbw[key]}';
      return null;
    }
    if (cmd.startsWith('VXX:')) {
      final eq = cmd.indexOf('=');
      if (eq < 0) return null;
      final key = cmd.substring(4, eq);
      final value = cmd.substring(eq + 1);
      if (vxx.containsKey(key)) {
        final n = int.tryParse(value);
        if (n == null || !_write(vxx, key, n)) return 'ER402';
        return '$key=${_nt(n)}';
      }
      if (rgbw.containsKey(key)) {
        if (!_validTuple(value)) return 'ER402';
        rgbw[key] = value;
        return '$key=$value';
      }
      return null;
    }
    if (cmd.length == 3 && cmd.startsWith('Q')) {
      final key = cmd.substring(1);
      if (legacy.containsKey(key)) return '${legacy[key]}';
      if (rgbw.containsKey(key)) return rgbw[key];
      return null;
    }
    if (cmd.length > 4 && cmd.startsWith('V') && cmd[3] == ':') {
      final key = cmd.substring(1, 3);
      final value = cmd.substring(4);
      if (legacy.containsKey(key)) {
        final n = int.tryParse(value);
        if (n == null || !_write(legacy, key, n)) return 'ER402';
        return cmd;
      }
      if (rgbw.containsKey(key)) {
        if (!_validTuple(value)) return 'ER402';
        rgbw[key] = value;
        return cmd;
      }
    }
    return null;
  }

  /// Sets [key] if the whole state still fits the limits, else keeps the
  /// old value.
  bool _write(Map<String, int> regs, String key, int n) {
    final old = regs[key]!;
    regs[key] = n;
    if (_valid()) return true;
    regs[key] = old;
    return false;
  }

  bool _valid() {
    bool flag(int x, [int max = 1]) => x >= 0 && x <= max;
    if (!flag(vxx['EDBI0']!, 2) ||
        !flag(vxx['EATI1']!) ||
        !flag(vxx['EBMI1']!) ||
        [for (var i = 1; i <= 6; i++) vxx['EBII$i']!].any((x) => !flag(x)) ||
        ['GU', 'GB', 'GL', 'GR', 'GM'].any((k) => !flag(legacy[k]!))) {
      return false;
    }
    for (final e in _edges) {
      final start = legacy[e.start]!;
      final width = vxx[e.width]!;
      final border = legacy[e.border]!;
      if (start < 0 || width < 0 || border < 0) return false;
      if (start + width > e.span) return false;
      if (width + vxx[e.opposite]! > e.span) return false;
      if (border + width > e.span) return false;
    }
    return true;
  }

  static bool _validTuple(String s) {
    final parts = s.split(',');
    return parts.length == 4 &&
        parts.every((p) {
          final n = int.tryParse(p);
          return p.length == 3 && n != null && n >= 0 && n <= 255;
        });
  }

  static String _nt(int n) =>
      '${n < 0 ? '-' : '+'}${n.abs().toString().padLeft(5, '0')}';
}

/// Geometry Correction registers (the Geometry Correction dialog) in the wire
/// formats a PT-RQ25K answers with: degrees and throw ratio as `+20.0` /
/// `+01.5`, the rest as `+00030`. A write echoes the command, a value out of
/// the register's range is refused with ER402. Like the hardware, Vertical
/// Keystone reads back up to ±40 even where the projector applies less.
class GeometrySim {
  GeometrySim({required int index, this.warpModes = false}) {
    // Something for the preview to show on opening: projector 1 in Keystone,
    // projector 2 in Curved Correction.
    if (index == 1) {
      ints['QPDI1'] = 1;
      ints['GMMI0'] = 1;
      decimals['GMKS8'] = 20;
      decimals['GMKS9'] = 8;
    } else if (index == 2) {
      ints
        ..['QPDI1'] = 1
        ..['GMMI0'] = 2
        ..['GMCI3'] = 30
        ..['GMCI7'] = -20
        ..['GMCIA'] = 1;
      decimals['GMCS0'] = 0.8;
    }
  }

  /// True on a projector with the Free Grid: the mode also takes 3, 4, 5
  /// (PC-1 to PC-3).
  final bool warpModes;

  /// Integer registers and their range. Corner limits are the Tier A
  /// inward reach (geometry_values.dart): 960 H, 600 V.
  static final _intRange = <String, (int, int)>{
    'GMMI0': (0, 10), // 0 off, 1 Keystone, 2 Curved, 3-5 PC-1/2/3, 10 Corner
    'QPDI1': (0, 1), // Quad Pixel Drive
    'GMKI4': (-60, 60),
    'GMKI7': (-30, 30),
    'GMCI2': (-60, 60),
    'GMCI3': (-40, 40),
    'GMCI6': (-30, 30),
    'GMCI7': (-40, 40),
    'GMCIA': (0, 1),
    for (final k in ['GMFI1', 'GMFI2', 'GMFI3', 'GMFI4']) k: (-600, 600),
    for (final k in ['GMFI6', 'GMFI7', 'GMFI8', 'GMFI9']) k: (-960, 960),
    'GMFI5': (-127, 127),
    'GMFIA': (-127, 127),
    for (final k in ['GMFIB', 'GMFIC', 'GMFID', 'GMFIE']) k: (-100, 100),
    'GMFIF': (0, 1),
  };

  static const _decimalRange = <String, (double, double)>{
    'GMKS0': (0.7, 16.5), // throw ratio
    'GMKS8': (-40, 40),
    'GMKS9': (-15, 15),
    'GMCS0': (0.7, 16.5),
    'GMCS8': (-40, 40),
    'GMCS9': (-15, 15),
  };

  final ints = {for (final k in _intRange.keys) k: 0};
  final decimals = <String, double>{
    for (final k in _decimalRange.keys) k: k.endsWith('S0') ? 1.5 : 0,
  };

  /// The reply, or null when [cmd] isn't a geometry command.
  String? reply(String cmd) {
    if (cmd.startsWith('QVX:')) {
      final key = cmd.substring(4);
      if (ints.containsKey(key)) return '$key=${_int(ints[key]!)}';
      if (decimals.containsKey(key)) return '$key=${_decimal(decimals[key]!)}';
      return null;
    }
    if (!cmd.startsWith('VXX:')) return null;
    final eq = cmd.indexOf('=');
    if (eq < 0) return null;
    final key = cmd.substring(4, eq);
    final value = cmd.substring(eq + 1);
    if (_intRange[key] case (final lo, final hi)) {
      final n = int.tryParse(value);
      if (n == null || n < lo || n > hi) return 'ER402';
      if (key == 'GMMI0' &&
          ![
            0,
            1,
            2,
            10,
            if (warpModes) ...[3, 4, 5],
          ].contains(n)) {
        return 'ER402';
      }
      ints[key] = n;
      return cmd;
    }
    if (_decimalRange[key] case (final lo, final hi)) {
      final d = double.tryParse(value);
      if (d == null || d < lo || d > hi) return 'ER402';
      decimals[key] = d;
      return cmd;
    }
    return null;
  }

  static String _int(int n) =>
      '${n < 0 ? '-' : '+'}${n.abs().toString().padLeft(5, '0')}';

  static String _decimal(double d) =>
      '${d < 0 ? '-' : '+'}${d.abs().toStringAsFixed(1).padLeft(4, '0')}';
}

/// What --demo-errors starts with, by projector number.
const Map<int, List<String>> demoErrors = {
  2: ['U200'], // a warning
  3: ['F011'], // a critical
  5: ['U201', 'F305', 'H001', 'F011', 'F306'], // more than fit the cell
  6: ['X912'], // not in the code table
};

Future<void> main(List<String> args) async {
  final numbers = args.where((a) => !a.startsWith('--'));
  final count = (numbers.isEmpty ? defaultCount : int.parse(numbers.first))
      .clamp(1, 250);
  final base = args
      .firstWhere((a) => a.startsWith('--base='), orElse: () => '=127.0.0.1')
      .split('=')
      .last
      .split('.');
  final first = int.tryParse(base.last);
  if (base.length != 4 || first == null || first < 1) {
    stdout.writeln('--base needs an IPv4 address, e.g. --base=192.168.0.101');
    exit(64);
  }
  if (first + count - 1 > 254) {
    stdout.writeln(
      '$count projectors from .$first run past .254; '
      'lower the count or the base.',
    );
    exit(64);
  }
  final prefix = base.take(3).join('.');
  final modelsArg = args.where((a) => a.startsWith('--models=')).firstOrNull;
  final models =
      modelsArg?.substring('--models='.length).split(',') ?? [defaultModel];
  if (models.any((m) => m.isEmpty)) {
    stdout.writeln(
      '--models needs names separated by commas, '
      'e.g. --models=PT-RQ35K2,PT-RZ970',
    );
    exit(64);
  }
  final projectors = [
    for (var i = 1; i <= count; i++)
      SimProjector(
        i,
        '$prefix.${first + i - 1}',
        model: models[min(i, models.length) - 1],
      ),
  ];
  if (args.contains('--demo-errors')) {
    for (final e in demoErrors.entries) {
      if (e.key <= count) projectors[e.key - 1].errors = [...e.value];
    }
  }

  for (final a in args.where((a) => a.startsWith('--login='))) {
    final parts = a.substring('--login='.length).split(':');
    final n = int.tryParse(parts.first);
    if (parts.length < 3 || n == null || n < 1 || n > count) {
      stdout.writeln(
        '--login needs <n>:<user>:<password> with n in 1-$count, '
        'e.g. --login=5:admin1:secret',
      );
      exit(64);
    }
    projectors[n - 1]
      ..login = parts[1]
      ..password = parts.skip(2).join(':');
  }
  final latency = args.firstWhere(
    (a) => a.startsWith('--latency='),
    orElse: () => '--latency=0',
  );
  final latencyMs = int.tryParse(latency.substring('--latency='.length));
  if (latencyMs == null || latencyMs < 0) {
    stdout.writeln(
      '--latency needs a number of milliseconds, e.g. --latency=30',
    );
    exit(64);
  }
  replyLatency = Duration(milliseconds: latencyMs);
  logBrightness = args.contains('--log-brightness');

  for (final p in projectors) {
    if (p.index == 1 || p.isOlderFreeGridModel) await seedWarp(p);
  }

  for (final p in projectors) {
    try {
      await p.goOnline();
    } on SocketException {
      stdout.writeln(
        'Cannot listen on ${p.ip}: the address isn\'t on this machine. '
        'See the top of tool/projector_simulator.dart to add it.',
      );
      exit(1);
    }
  }

  final project = File(
    '${Directory.systemTemp.path}${Platform.pathSeparator}'
    'projector_simulator_$count.pgrid',
  );
  project.writeAsStringSync(jsonEncode(_projectJson(projectors)));

  final what = modelsArg == null
      ? '$count x $defaultModel'
      : '$count projectors';
  // ASCII only: the Windows console mangles ×, – and →.
  stdout.writeln(
    'Simulating $what on '
    '${projectors.first.ip}-${projectors.last.ip}, port $port.',
  );
  if (modelsArg != null) {
    for (final p in projectors) {
      stdout.writeln('  ${p.startLine}');
    }
  }
  stdout
    ..writeln('Open in the app: ${project.path}')
    ..writeln('Type "help" for console commands. Ctrl+C to stop.\n');
  _listErrors(projectors);

  // Once a second, only when the count moved since the last line.
  var printed = 0;
  Timer.periodic(const Duration(seconds: 1), (_) {
    if (_inFlight == printed) return;
    printed = _inFlight;
    _log('in flight: $_inFlight (peak $_peak)');
  });

  stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) => _command(line.trim(), projectors));
}

/// Puts a gentle barrel into PC-1 of [p] the way the app stores one: the same
/// sequence, so the blocks, the stored time and the 9 x 7 control point count
/// are what a real store leaves.
Future<void> seedWarp(SimProjector p) async {
  final fake = p.warp;
  final caps = p.warpCaps;
  if (fake == null || caps == null) return;
  const columns = 9;
  const rows = 7;
  final nominal = WarpControlGrid.identity(
    columns: columns,
    rows: rows,
    panelWidth: caps.panelWidth,
    panelHeight: caps.panelHeight,
  );
  // Points pulled toward the centre by up to 6 % at the corners.
  final points = Float64List.fromList(nominal.points);
  final cx = caps.panelWidth / 2;
  final cy = caps.panelHeight / 2;
  for (var i = 0; i < columns * rows; i++) {
    final dx = (points[i * 2] - cx) / cx;
    final dy = (points[i * 2 + 1] - cy) / cy;
    final pull = 1 - 0.06 * (dx * dx + dy * dy) / 2;
    points[i * 2] = cx + (points[i * 2] - cx) * pull;
    points[i * 2 + 1] = cy + (points[i * 2 + 1] - cy) * pull;
  }
  final grid = WarpControlGrid(
    columns: columns,
    rows: rows,
    panelWidth: caps.panelWidth,
    panelHeight: caps.panelHeight,
    points: points,
  );
  await storeWarpMemory(
    MemoryWarpLink(fake),
    slot: WarpSlot.pc1,
    caps: caps,
    full: tableFromControlGrid(grid, caps.geometry),
    gridColumns: columns,
    gridRows: rows,
    now: DateTime.now().toUtc(),
  );
  fake.frames.clear();
  fake.asciiCommands.clear();
}

/// What `warp <n>` prints: every memory of a Free Grid projector.
void _listWarp(SimProjector p) {
  final fake = p.warp;
  if (fake == null) {
    stdout.writeln('${p.ip}  no Free Grid (MIDS1 answers ER401).');
    return;
  }
  stdout.writeln(
    '${p.ip}  MIDS1 ${p.mids ?? 'answers ER401'}  '
    'mode ${p.geometry.ints['GMMI0']}',
  );
  final caps = p.warpCaps;
  for (final slot in [WarpSlot.pc1, WarpSlot.pc2, WarpSlot.pc3]) {
    final n = slot.offset ~/ 2;
    final block = caps == null
        ? null
        : fake.blockOf(warpTypeCode(caps.fullBase, slot));
    stdout.writeln(
      '  PC-$n  stored ${fake.storedTimes[n] ?? '-'}  '
      'grid ${fake.gridCounts[n] ?? '-'}  '
      'table ${block == null ? 'none' : '${block.length} B'}',
    );
  }
}

/// One short line for a binary frame: what it asks and how the projector
/// answered.
String _describeFrame(Uint8List frame, String? answer) {
  final command = frame.length >= 4 ? (frame[2] << 8) | frame[3] : 0;
  String hex(int b) => '0x${b.toRadixString(16).padLeft(2, '0')}';
  final what = switch (command) {
    0xA9C0 when frame.length > 8 => 'WRITE type ${hex(frame[6])}',
    0xA8C0 when frame.length > 5 => 'READ type ${hex(frame[4])}',
    0xAAE0 || 0xAAE1 || 0xAAE2 || 0xAAE3 => 'SAVE ${hex(frame[3])}',
    _ => 'cmd 0x${command.toRadixString(16)}',
  };
  final String reply;
  if (answer == null) {
    reply = 'dropped';
  } else if (answer.startsWith('010200FF') && answer.length >= 12) {
    reply = 'error 0x${answer.substring(8, 10)}';
  } else if (answer.startsWith('01')) {
    reply = 'frame ${(answer.length - 2) ~/ 2} B';
  } else {
    reply = answer;
  }
  return 'binary $what, ${frame.length} B -> $reply';
}

const _help = '''
  err <n|all> <codes...>   set self-diagnosis codes, e.g. err 3 F305 U200
  clear <n|all>            remove them
  list                     who reports what
  sig <n|all> off|on|blip  input signal gone, back, or gone for ~3.5 s
  net <n|all> off|on       network link down (no replies) or back
  warp <n|all>             Free Grid memories: stored time, grid, table
  mode <n|all> <normal|eco|quiet|user1|user2|user3>   operating mode (OPEI1)
  light <n|all> <percent>  Light output of the current mode, e.g. 72.5
  max <n|all> <percent>    Max light output (User modes only), e.g. 85
  power <n|all> on|standby power on (PON, warms up) or off (POF, cools down)
  values <n|all>           Command Library entries with their queries' answers
  value <n|all> <entry> <option|on|off|number>   changed on the projector, e.g.
                           value 1 picture-mode cinema; value 1 lens ET-D3LEU100
  unreadable <n|all> <entry>   its query answers ER401; readable ends it
  latency <ms>             reply delay from now on
  peak [reset]             connections in flight now and the peak''';

Future<void> _command(String line, List<SimProjector> projectors) async {
  final parts = line.split(RegExp(r'\s+'));
  if (line.isEmpty) return;
  if (parts.first == 'list') {
    _listErrors(projectors);
    _listOffline(projectors);
    return _listBrightness(projectors);
  }
  if (parts.first == 'peak') {
    if (parts.length > 1 && parts[1] == 'reset') _peak = _inFlight;
    return _log('in flight: $_inFlight (peak $_peak)');
  }
  if (parts.first == 'latency' && parts.length > 1) {
    final ms = int.tryParse(parts[1]);
    if (ms == null || ms < 0) return stdout.writeln('latency <ms>, e.g. 30');
    replyLatency = Duration(milliseconds: ms);
    return stdout.writeln('Reply latency $ms ms.');
  }
  if (parts.first == 'help' || parts.length < 2) return stdout.writeln(_help);

  final List<SimProjector> targets;
  if (parts[1] == 'all') {
    targets = projectors;
  } else {
    final n = int.tryParse(parts[1]);
    if (n == null || n < 1 || n > projectors.length) {
      return stdout.writeln(
        'No projector ${parts[1]} (1-${projectors.length}).',
      );
    }
    targets = [projectors[n - 1]];
  }

  switch (parts.first) {
    case 'err' when parts.length > 2:
      final codes = [for (final c in parts.skip(2)) c.toUpperCase()];
      for (final p in targets) {
        p.errors = codes;
      }
    case 'clear':
      for (final p in targets) {
        p.errors = [];
      }
    case 'sig' when parts.length > 2:
      final how = parts[2];
      if (how != 'off' && how != 'on' && how != 'blip') {
        return stdout.writeln(_help);
      }
      for (final p in targets) {
        p.setSignal(how == 'on');
        if (how == 'blip') {
          Timer(const Duration(milliseconds: 3500), () => p.setSignal(true));
        }
      }
      return stdout.writeln(
        '${parts[1] == 'all' ? 'All projectors' : targets.single.ip}: '
        'signal $how.',
      );
    case 'warp':
      targets.forEach(_listWarp);
      return;
    case 'power' when parts.length > 2:
      final how = parts[2];
      if (how != 'on' && how != 'standby') return stdout.writeln(_help);
      // The same PON / POF the app sends, so warm-up and cool-down apply.
      for (final p in targets) {
        p.reply(how == 'on' ? 'PON' : 'POF');
        stdout.writeln('${p.ip}  power ${p.powerName}');
      }
      return;
    case 'mode' when parts.length > 2:
      final m = SimMode.fromName(parts[2]);
      for (final p in targets) {
        final error = p.brightness.setMode(m);
        stdout.writeln('${p.ip}  ${error ?? p.brightness.describe()}');
      }
      return;
    case 'light' || 'max' when parts.length > 2:
      final pct = double.tryParse(parts[2]);
      final tenths = pct == null ? null : (pct * 10).round();
      for (final p in targets) {
        final b = p.brightness;
        final error = parts.first == 'light'
            ? b.setLight(tenths)
            : b.setMax(tenths);
        stdout.writeln('${p.ip}  ${error ?? b.describe()}');
      }
      return;
    case 'values':
      for (final p in targets) {
        stdout.writeln(
          '${p.ip}  ${CatalogSim.lensQuery} '
          '${p.reply(CatalogSim.lensQuery)}',
        );
        for (final e in p.catalog.entries) {
          stdout.writeln('  ${e.id.padRight(28)} ${p.reply(e.query!)}');
        }
      }
      return;
    case 'value' when parts.length > 3:
      for (final p in targets) {
        stdout.writeln('${p.ip}  ${_setValue(p, parts[2], parts.skip(3))}');
      }
      return;
    case 'unreadable' || 'readable' when parts.length > 2:
      for (final p in targets) {
        final query = p.catalog.queryOf(parts[2]);
        if (query == null) {
          stdout.writeln('${p.ip}  no entry ${parts[2]} on ${p.model}');
          continue;
        }
        parts.first == 'unreadable'
            ? p.catalog.unreadable.add(query)
            : p.catalog.unreadable.remove(query);
        stdout.writeln('${p.ip}  $query ${p.reply(query)}');
      }
      return;
    case 'net' when parts.length > 2:
      final how = parts[2];
      if (how != 'off' && how != 'on') return stdout.writeln(_help);
      await Future.wait([
        for (final p in targets) how == 'off' ? p.goOffline() : p.goOnline(),
      ]);
      return _listOffline(projectors);
    default:
      return stdout.writeln(_help);
  }
  _listErrors(projectors);
}

/// What `value <n> <id> <words>` does: the same command the app would send, so
/// the values described elsewhere (Quad Pixel Drive, fades) change too.
String _setValue(SimProjector p, String id, Iterable<String> words) {
  final word = words.join(' ');
  if (id == 'lens') {
    p.catalog.lens = word == '-' ? '' : word;
  } else {
    final command = p.catalog.commandFor(id, word);
    if (command == null) return 'no $id $word on ${p.model}';
    p.reply(command);
  }
  return '$id ${p.reply(p.catalog.queryOf(id)!)}';
}

void _listErrors(List<SimProjector> projectors) {
  final faulty = projectors.where((p) => p.errors.isNotEmpty).toList();
  if (faulty.isEmpty) {
    stdout.writeln('No projector reports errors.');
    return;
  }
  for (final p in faulty) {
    stdout.writeln('${p.ip}  ERRS2=${p.errors.join(' ')}');
  }
  stdout.writeln('The app picks these up on its next poll.');
}

void _listBrightness(List<SimProjector> projectors) {
  for (final p in projectors) {
    final login = p.login == null ? '' : '  login ${p.login}';
    stdout.writeln(
      '${p.ip}  power ${p.powerName}  ${p.brightness.describe()}$login',
    );
  }
}

void _listOffline(List<SimProjector> projectors) {
  final down = [for (final p in projectors.where((p) => p.offline)) p.ip];
  stdout.writeln(
    down.isEmpty ? 'All projectors online.' : 'Offline: ${down.join(', ')}',
  );
}

void _serve(Socket socket, SimProjector p) {
  // The app's reachability check connects and resets at once; on macOS the
  // greeting then fails with ECONNRESET, which would kill the simulator.
  // A connection counts from accept until it is closed, by either side.
  _inFlight++;
  if (_inFlight > _peak) {
    _peak = _inFlight;
    _log('new peak: $_peak');
  }
  // Counted down exactly once, whichever side closes first. socket.done only
  // completes when OUR side closes, so a client that connects and leaves
  // (the app's reachability check) is caught by the stream's onDone below.
  var released = false;
  void release() {
    if (released) return;
    released = true;
    _inFlight--;
    socket.destroy();
  }

  socket.done.then((_) {}, onError: (_) {}).whenComplete(release);

  final token = p.login == null ? null : _newToken();
  socket.add(
    ascii.encode(token == null ? 'NTCONTROL 0\r' : 'NTCONTROL 1 $token\r'),
  );
  final buffer = StringBuffer();
  var handled = false;

  // Sends [text] after the reply latency and closes.
  void finish(String? text) {
    Future<void>.delayed(replyLatency, () async {
      try {
        if (text != null) socket.add(ascii.encode('$text\r'));
        await socket.flush();
        await socket.close();
      } catch (_) {}
    });
  }

  socket.listen(
    (data) {
      if (handled) return;
      buffer.write(ascii.decode(data));
      final content = buffer.toString();
      final end = content.indexOf('\r');
      if (end < 0) return;
      handled = true;
      var line = content.substring(0, end);
      if (token == null) {
        // Unprotected mode: the command arrives with a bare `00` header.
        line = line.replaceFirst(RegExp('^00'), '');
      } else {
        // Protected mode: md5("<user>:<password>:<token>") and `00`, then the
        // command. A wrong hash is a bare ERRA, without the `00` of a reply.
        final hash = md5.convert(
          utf8.encode('${p.login}:${p.password}:$token'),
        );
        final prefix = '${hash}00';
        if (!line.startsWith(prefix)) {
          _log('${p.ip}  wrong login or password -> ERRA');
          return finish('ERRA');
        }
        line = line.substring(prefix.length);
      }
      // A binary command: `01` and the frame as hex. A projector without the
      // Free Grid does not know it.
      final binary = RegExp(r'^01((?:[0-9A-Fa-f]{2})+)$').firstMatch(line);
      if (binary != null) {
        final frame = warpHexToBytes(binary.group(1)!);
        final warp = p.warp;
        final answer = warp == null ? '00ERR1' : warp.handleBinary(frame);
        _log('${p.ip}  ${_describeFrame(frame, answer)}');
        return finish(answer);
      }
      final cmd = line;
      final reply = p.reply(cmd);
      // Queries are left out: the poll cycle would drown the actual commands.
      final brightnessQuery =
          logBrightness &&
          const ['QVX:OPEI1', 'QVX:LOPI2', 'QVX:LOPI3'].contains(cmd);
      if (!cmd.startsWith('Q') || brightnessQuery) {
        _log('${p.ip}  $cmd -> $reply');
      }
      finish('00$reply');
    },
    onError: (_) => release(),
    onDone: release,
    cancelOnError: true,
  );
}

/// A console line prefixed with the local time, `HH:mm:ss.mmm`.
void _log(String line) {
  final t = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final ms = t.millisecond.toString().padLeft(3, '0');
  stdout.writeln('${two(t.hour)}:${two(t.minute)}:${two(t.second)}.$ms  $line');
}

String _newToken() =>
    Random().nextInt(1 << 32).toRadixString(16).padLeft(8, '0');

Map<String, dynamic> _projectJson(List<SimProjector> projectors) => {
  'version': 2,
  'groups': [],
  'nodes': [
    for (final p in projectors)
      {
        'id': 'sim-${p.index}',
        'name': p.model,
        'ipAddress': p.ip,
        'port': port,
        'login': p.login ?? '',
        'password': p.password ?? '',
        'x': 40 + ((p.index - 1) % gridColumns) * (_cardWidth + 20),
        'y': 40 + ((p.index - 1) ~/ gridColumns) * (_cardHeight + 40),
      },
  ],
  'scheduledTasks': [],
};
