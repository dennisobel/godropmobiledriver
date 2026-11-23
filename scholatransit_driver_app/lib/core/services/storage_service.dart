import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../config/app_config.dart';

class StorageService {
  static late SharedPreferences _prefs;
  static late Box _box;

  static const _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  /// The refresh token, mirrored in memory so [getRefreshToken] can stay
  /// synchronous for its many call sites while the token itself lives in
  /// encrypted storage, which is async-only. Loaded by [init] before runApp.
  static String? _refreshToken;
  static bool _secureAvailable = true;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _box = await Hive.openBox('go_drop');
    await _loadRefreshToken();
  }

  /// Reads the refresh token into memory, migrating it out of plaintext prefs if
  /// an older build left it there.
  static Future<void> _loadRefreshToken() async {
    String? secureToken;
    try {
      secureToken = await _secure.read(key: AppConfig.refreshTokenKey);
    } catch (e) {
      // Keystore can fail on some devices (corrupt keys, unsupported ROMs).
      // Degrade to prefs rather than locking the user out of their session.
      _secureAvailable = false;
      print('⚠️ StorageService: secure storage unavailable, using prefs: $e');
    }

    final legacyToken = _prefs.getString(AppConfig.refreshTokenKey);

    if (secureToken != null && secureToken.isNotEmpty) {
      _refreshToken = secureToken;
      // Drop any leftover plaintext copy now that the secure one is authoritative.
      if (legacyToken != null) await _prefs.remove(AppConfig.refreshTokenKey);
      return;
    }

    if (legacyToken != null && legacyToken.isNotEmpty) {
      _refreshToken = legacyToken;
      if (_secureAvailable) {
        try {
          await _secure.write(
            key: AppConfig.refreshTokenKey,
            value: legacyToken,
          );
          // Only remove the plaintext copy once the secure write has succeeded,
          // so a failure here costs privacy, never the user's session.
          await _prefs.remove(AppConfig.refreshTokenKey);
          print('✅ StorageService: migrated refresh token to secure storage');
        } catch (e) {
          print('⚠️ StorageService: refresh token migration failed: $e');
        }
      }
    }
  }

  // SharedPreferences methods
  static Future<void> setString(String key, String value) async {
    await _prefs.setString(key, value);
  }

  static String? getString(String key) {
    return _prefs.getString(key);
  }

  static Future<void> setInt(String key, int value) async {
    await _prefs.setInt(key, value);
  }

  static int? getInt(String key) {
    return _prefs.getInt(key);
  }

  static Future<void> setBool(String key, bool value) async {
    await _prefs.setBool(key, value);
  }

  static bool? getBool(String key) {
    return _prefs.getBool(key);
  }

  static Future<void> setDouble(String key, double value) async {
    await _prefs.setDouble(key, value);
  }

  static double? getDouble(String key) {
    return _prefs.getDouble(key);
  }

  static Future<void> setStringList(String key, List<String> value) async {
    await _prefs.setStringList(key, value);
  }

  static List<String>? getStringList(String key) {
    return _prefs.getStringList(key);
  }

  static Future<void> remove(String key) async {
    await _prefs.remove(key);
  }

  static Future<void> clear() async {
    await _prefs.clear();
  }

  // Hive methods for complex data
  static Future<void> setObject(String key, dynamic value) async {
    await _box.put(key, value);
  }

  static T? getObject<T>(String key) {
    return _box.get(key);
  }

  static Future<void> deleteObject(String key) async {
    await _box.delete(key);
  }

  static Future<void> clearBox() async {
    await _box.clear();
  }

  // Auth token methods
  static Future<void> saveAuthToken(String token) async {
    await setString(AppConfig.authTokenKey, token);
  }

  static String? getAuthToken() {
    return getString(AppConfig.authTokenKey);
  }

  static Future<void> saveRefreshToken(String token) async {
    if (token.isEmpty) return;
    _refreshToken = token;
    if (_secureAvailable) {
      try {
        await _secure.write(key: AppConfig.refreshTokenKey, value: token);
        return;
      } catch (e) {
        _secureAvailable = false;
        print('⚠️ StorageService: secure write failed, using prefs: $e');
      }
    }
    await setString(AppConfig.refreshTokenKey, token);
  }

  static String? getRefreshToken() => _refreshToken;

  static Future<void> clearAuthTokens() async {
    _refreshToken = null;
    await remove(AppConfig.authTokenKey);
    // Clear both stores: which one holds the token depends on whether migration
    // ran and whether the keystore was usable at the time.
    await remove(AppConfig.refreshTokenKey);
    try {
      await _secure.delete(key: AppConfig.refreshTokenKey);
    } catch (e) {
      print('⚠️ StorageService: secure delete failed: $e');
    }
  }

  // User profile methods
  static Future<void> saveUserProfile(Map<String, dynamic> profile) async {
    await setObject(AppConfig.userProfileKey, profile);
  }

  /// Hive/JSON often deserialize as [Map<dynamic, dynamic>]; normalize for Dart typing.
  static Map<String, dynamic>? getUserProfile() {
    final raw = _box.get(AppConfig.userProfileKey);
    if (raw is! Map) return null;
    // A shallow copy leaves nested maps (profile_data, driver_info, ...) typed
    // Map<dynamic, dynamic>, which breaks typed casts further down. The cached
    // profile now seeds the signed-in state on every cold start, so normalise
    // all levels via a JSON round trip.
    try {
      final normalised = jsonDecode(jsonEncode(raw));
      if (normalised is Map<String, dynamic>) return normalised;
    } catch (_) {
      // Holds something JSON cannot encode; fall through to a shallow copy.
    }
    return Map<String, dynamic>.from(raw);
  }

  static Future<void> clearUserProfile() async {
    await deleteObject(AppConfig.userProfileKey);
  }

  // Driver ID methods
  static Future<void> saveDriverId(int driverId) async {
    await setInt(AppConfig.driverIdKey, driverId);
  }

  static int? getDriverId() {
    return getInt(AppConfig.driverIdKey);
  }

  static Future<void> clearDriverId() async {
    await remove(AppConfig.driverIdKey);
  }

  // Current trip methods
  static Future<void> saveCurrentTrip(Map<String, dynamic> trip) async {
    await setObject(AppConfig.currentTripKey, trip);
  }

  static Map<String, dynamic>? getCurrentTrip() {
    final raw = _box.get(AppConfig.currentTripKey);
    if (raw == null) return null;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return null;
  }

  static Future<void> clearCurrentTrip() async {
    await deleteObject(AppConfig.currentTripKey);
  }

  // Location history methods
  static Future<void> saveLocationHistory(
    List<Map<String, dynamic>> locations,
  ) async {
    await setObject(AppConfig.locationHistoryKey, locations);
  }

  static List<Map<String, dynamic>>? getLocationHistory() {
    return getObject<List<Map<String, dynamic>>>(AppConfig.locationHistoryKey);
  }

  static Future<void> clearLocationHistory() async {
    await deleteObject(AppConfig.locationHistoryKey);
  }

  // Notification settings methods
  static Future<void> saveNotificationSettings(
    Map<String, dynamic> settings,
  ) async {
    await setObject(AppConfig.notificationSettingsKey, settings);
  }

  static Map<String, dynamic>? getNotificationSettings() {
    return getObject<Map<String, dynamic>>(AppConfig.notificationSettingsKey);
  }

  static Future<void> clearNotificationSettings() async {
    await deleteObject(AppConfig.notificationSettingsKey);
  }

  // Clear all data
  static Future<void> clearAllData() async {
    await clear();
    await clearBox();
  }
}


