import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../storage/preferences.dart';

class AuthState {
  const AuthState({
    this.sessdata = '',
    this.dede = '',
    this.uname = '',
    this.face = '',
  });

  final String sessdata;
  final String dede;
  final String uname;
  final String face;

  bool get isLoggedIn => sessdata.isNotEmpty;
  String get dedeUserId => dede;

  String get cookieHeader {
    if (sessdata.isEmpty) return '';
    final StringBuffer b = StringBuffer('SESSDATA=$sessdata');
    if (dede.isNotEmpty) b.write('; DedeUserID=$dede');
    return b.toString();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'sessdata': sessdata,
    'dede': dede,
    'uname': uname,
    'face': face,
  };

  factory AuthState.fromJson(Map<String, dynamic> json) => AuthState(
    sessdata: '${json['sessdata'] ?? ''}',
    dede: '${json['dede'] ?? ''}',
    uname: '${json['uname'] ?? ''}',
    face: '${json['face'] ?? ''}',
  );
}

class AuthController extends Notifier<AuthState> {
  static const String _storageKey = 'bili_bench_login_v1';

  @override
  AuthState build() {
    final SharedPreferences prefs = ref.read(sharedPreferencesProvider);
    final String? raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return const AuthState();
    try {
      final Map<String, dynamic> json = jsonDecode(raw) as Map<String, dynamic>;
      return AuthState.fromJson(json);
    } catch (_) {
      return const AuthState();
    }
  }

  Future<void> save({
    required String sessdata,
    required String dede,
    required String uname,
    required String face,
  }) async {
    final AuthState next = AuthState(
      sessdata: sessdata,
      dede: dede,
      uname: uname,
      face: face,
    );
    state = next;
    final SharedPreferences prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString(_storageKey, jsonEncode(next.toJson()));
  }

  Future<void> logout() async {
    state = const AuthState();
    final SharedPreferences prefs = ref.read(sharedPreferencesProvider);
    await prefs.remove(_storageKey);
  }
}

final authProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
