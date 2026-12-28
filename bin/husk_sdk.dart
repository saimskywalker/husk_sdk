import 'dart:async';
import 'dart:io';

import 'package:husk_sdk/husk_sdk.dart';

void main(List<String> args) {
  // A reader that goes away early (`husk_sdk doctor | head -1`) is a failed
  // write, not an unhandled exception. A failure code already set stays.
  for (final sink in [stdout, stderr]) {
    unawaited(
      sink.done.then<void>(
        (_) {},
        onError: (Object _) {
          if (exitCode == exitOk) exitCode = exitProblems;
        },
      ),
    );
  }
  exitCode = runCli(args);
}
