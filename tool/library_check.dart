// Command Library query check.
//
//   dart run tool/library_check.dart <ip> <login> <password> [port]
//
// Sends the read-back query of every Library entry that has one to one
// projector, through the app's own protocol service, and prints the entry id,
// the query and the reply. Only queries are sent: nothing here changes the
// projector's state. At the end it counts the answers that mean the unit does
// not list the entry (`ERR1`, `ER4xx`), which is how a series list of the
// catalog is checked against a real model.
//
// Run it against `dart run tool/projector_simulator.dart 1` to see the
// output without hardware.
import 'dart:io';

import 'package:projector_grid/core/services/panasonic_protocol_service.dart';
import 'package:projector_grid/features/workspace/domain/command_library/library_catalog.dart';

Future<void> main(List<String> args) async {
  if (args.length < 3) {
    stderr.writeln(
      'Usage: dart run tool/library_check.dart <ip> <login> <password> '
      '[port]',
    );
    exit(64);
  }
  final ip = args[0];
  final login = args[1];
  final password = args[2];
  final port = args.length > 3 ? int.parse(args[3]) : 1024;

  final service = PanasonicProtocolService();
  final queried = kLibraryCatalog.where((e) => e.query != null).toList();
  final model = await service.sendRawCommand(ip, port, login, password, 'QID');
  stdout.writeln('Model: ${model ?? 'no answer'}');
  stdout.writeln(
    'Entries: ${kLibraryCatalog.length}, with a query: ${queried.length}',
  );
  stdout.writeln('');

  var answered = 0;
  var noAnswer = 0;
  final err1 = <String>[];
  final er4 = <String>[];
  for (final entry in queried) {
    final query = entry.query!;
    // Sequential: one connection at a time keeps within what a unit accepts.
    final reply = await service.sendRawCommandPreservingErrorCodes(
      ip,
      port,
      login,
      password,
      query,
    );
    stdout.writeln('${entry.id.padRight(30)} ${query.padRight(14)} $reply');
    if (reply == null) {
      noAnswer++;
    } else if (reply.startsWith('ERR1')) {
      err1.add(entry.id);
    } else if (reply.startsWith('ER4')) {
      er4.add(entry.id);
    } else {
      answered++;
    }
  }

  stdout.writeln('');
  stdout.writeln('Answered with a value: $answered');
  stdout.writeln('No answer (transport): $noAnswer');
  stdout.writeln('ERR1 (not listed by the unit): ${err1.length}');
  for (final id in err1) {
    stdout.writeln('  $id');
  }
  stdout.writeln('ER4xx (listed, not readable now): ${er4.length}');
  for (final id in er4) {
    stdout.writeln('  $id');
  }
  exit(0);
}
