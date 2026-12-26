import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Platform secure storage options shared by credential stores: iOS Keychain
/// items stay on this device and out of backups; Android resets a broken
/// Keystore so later writes can succeed (callers report a lost credential).
const FlutterSecureStorage defaultSecureStorage = FlutterSecureStorage(
  iOptions:
      IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
  aOptions: AndroidOptions(resetOnError: true),
);
