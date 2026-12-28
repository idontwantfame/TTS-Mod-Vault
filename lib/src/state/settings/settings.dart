import 'package:collection/collection.dart' show DeepCollectionEquality;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Ref, StateNotifier;
import 'package:tts_mod_vault/src/state/provider.dart'
    show downloadProvider, logProvider, storageProvider;
import 'package:tts_mod_vault/src/state/settings/settings_state.dart'
    show SettingsState;

class SettingsNotifier extends StateNotifier<SettingsState> {
  final Ref ref;

  SettingsNotifier(this.ref) : super(SettingsState.defaultState());

  /// Loads the saved settings. Those that can't be read get their default, and a
  /// copy of all saved settings is kept then.
  Future<void> initializeSettings() async {
    final storage = ref.read(storageProvider);
    var newState = SettingsState.defaultState();
    String? problem;

    try {
      final saved = storage.getSettings();
      if (saved != null) {
        newState = SettingsState.fromJson(saved);
        final unreadable = _findUnreadable(saved, newState.toJson());
        if (unreadable.isNotEmpty) problem = unreadable.join(', ');
      }
    } catch (e) {
      problem = '$e';
    }

    if (problem != null) {
      ref.read(logProvider.notifier).addWarning(
          'Some saved settings could not be read, using defaults: $problem');
      await storage.keepUnreadableSettings();
    }
    await saveSettings(newState);
  }

  List<String> _findUnreadable(
          Map<String, dynamic> saved, Map<String, dynamic> loaded) =>
      [
        for (final MapEntry(key: name, :value) in loaded.entries)
          if (saved[name] != null &&
              !const DeepCollectionEquality().equals(saved[name], value))
            name,
      ];

  Future<void> saveSettings(SettingsState newState) async {
    final proxyChanged = state.proxyUrl != newState.proxyUrl;
    state = newState;
    await ref.read(storageProvider).saveSettings(newState);

    // Re-apply proxy to the Dio client whenever it changes
    if (proxyChanged) {
      ref.read(downloadProvider.notifier).updateProxySettings();
    }
  }
}
