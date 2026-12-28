import 'dart:async' show Timer;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:hooks_riverpod/hooks_riverpod.dart' show ProviderContainer;
import 'package:tts_mod_vault/src/state/provider.dart' show logProvider;

/// Writes errors that nothing handles to the log.
void logUncaughtErrors(ProviderContainer container) {
  String? lastMessage;

  void log(Object error, StackTrace? stack) {
    final message = 'Unexpected error: $error\n${stack ?? ''}'.trimRight();
    // A widget that can't be drawn fails in every frame
    if (message == lastMessage) return;
    lastMessage = message;

    // Errors can occur while widgets are built, when the log must not change
    Timer.run(() => container.read(logProvider.notifier).addError(message));
  }

  final presentError = FlutterError.onError;
  FlutterError.onError = (details) {
    presentError?.call(details);
    log(details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    log(error, stack);
    return true;
  };
}
