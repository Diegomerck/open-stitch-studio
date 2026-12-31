import 'autosave_recovery.dart';

/// Web/WASM fallback storing recovery snapshots in `SharedPreferences`.
RecoveryStore createPlatformRecoveryStoreImpl() =>
    SharedPreferencesRecoveryStore();
