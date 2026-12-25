# Writes a start-up file for the LIVE build's code (996f039e) that makes a
# vault the way that build does (its own restore of a CSV export, through
# the phone's real storage), says so in the log, and shows nothing.
import base64, sys
b = base64.b64encode(open(sys.argv[1], 'rb').read()).decode()
print("""import 'dart:convert';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/vault.dart';
import 'package:flutter/widgets.dart';

const _csv = '%s';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final store = await FileLocalStore.open();
    final vault = VaultController(store: store);
    await vault.boot();
    final ok = await vault.restoreCsv(utf8.decode(base64Decode(_csv)));
    await vault.save();
    await Future<void>.delayed(const Duration(seconds: 3));
    // ignore: avoid_print
    print(
      'SEED DONE ok=$ok mode=${vault.mode} debts=${vault.state.debts.length} '
      'entries=${vault.state.dailyExpenses.length} error=${vault.error}',
    );
  } catch (e, s) {
    // ignore: avoid_print
    print('SEED DONE FAILED $e $s');
  }
  runApp(const SizedBox());
}""" % b)
