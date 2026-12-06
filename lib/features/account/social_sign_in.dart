// Native social sign-in (Google, Sign in with Apple). Every call is guarded: a missing native configuration surfaces as
// [SocialUnavailable] (shown as a friendly message), never as a crash. The id token goes to POST /auth/social.
//
// Google client ids: iOS reads GIDClientID / the reversed client id from Info.plist, Android the web client id from
// google-services.json; both can be overridden with --dart-define=GOOGLE_IOS_CLIENT_ID=… / GOOGLE_SERVER_CLIENT_ID=….
// Every client id used must also be listed in the addon's social settings (Google client ids) or the server rejects the token.
// Replay protection: every Google / Apple sign-in generates a fresh random nonce; the provider embeds it (Apple: its
// sha256) in the id token's `nonce` claim and the RAW nonce is forwarded to POST /auth/social for the server to compare.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

class SocialCredential {
  const SocialCredential({required this.provider, required this.idToken, this.firstName, this.lastName, this.nonce});
  final String provider;
  final String idToken;
  final String? firstName;
  final String? lastName;
  final String? nonce;
}

class SocialCancelled implements Exception {
  const SocialCancelled();
}

class SocialUnavailable implements Exception {
  const SocialUnavailable();
}

abstract class SocialSignIn {
  /// Sign in with Apple is offered on iOS only.
  bool get appleSupported;
  Future<SocialCredential> google();
  Future<SocialCredential> apple();
}

class NativeSocialSignIn implements SocialSignIn {
  static const _iosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static const _serverClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
  /// Fresh random nonce per sign-in attempt. Tests inject the nonce source and the native Google step.
  NativeSocialSignIn({String Function()? nonce, Future<({String? idToken, String? displayName})> Function(String nonce)? googleAuthenticate})
      : _makeNonce = nonce ?? _nonce,
        _googleAuthenticate = googleAuthenticate ?? _nativeGoogle;
  final String Function() _makeNonce;
  final Future<({String? idToken, String? displayName})> Function(String nonce) _googleAuthenticate;

  /// google_sign_in 7: initialised per attempt because the nonce is an init parameter and must be fresh every time.
  static Future<({String? idToken, String? displayName})> _nativeGoogle(String nonce) async {
    await GoogleSignIn.instance.initialize(
      clientId: _iosClientId.isEmpty ? null : _iosClientId,
      serverClientId: _serverClientId.isEmpty ? null : _serverClientId,
      nonce: nonce,
    );
    if (!GoogleSignIn.instance.supportsAuthenticate()) throw const SocialUnavailable();
    final account = await GoogleSignIn.instance.authenticate(scopeHint: const ['email', 'profile']);
    return (idToken: account.authentication.idToken, displayName: account.displayName);
  }

  @override
  bool get appleSupported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Future<SocialCredential> google() async {
    try {
      final nonce = _makeNonce();
      final account = await _googleAuthenticate(nonce);
      final idToken = account.idToken;
      if (idToken == null || idToken.isEmpty) throw const SocialUnavailable();
      final parts = (account.displayName ?? '').trim().split(RegExp(r'\s+'));
      return SocialCredential(
        provider: 'google',
        idToken: idToken,
        firstName: parts.isNotEmpty && parts.first.isNotEmpty ? parts.first : null,
        lastName: parts.length > 1 ? parts.sublist(1).join(' ') : null,
        nonce: nonce,
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled || e.code == GoogleSignInExceptionCode.interrupted) throw const SocialCancelled();
      throw const SocialUnavailable();
    } on SocialUnavailable {
      rethrow;
    } catch (_) {
      throw const SocialUnavailable();
    }
  }

  @override
  Future<SocialCredential> apple() async {
    if (!appleSupported) throw const SocialUnavailable();
    try {
      if (!await SignInWithApple.isAvailable()) throw const SocialUnavailable();
      final raw = _makeNonce();
      final hashed = sha256.convert(utf8.encode(raw)).toString();
      final c = await SignInWithApple.getAppleIDCredential(scopes: const [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName], nonce: hashed);
      final token = c.identityToken;
      if (token == null || token.isEmpty) throw const SocialUnavailable();
      // The server accepts the raw nonce and compares sha256(raw) with the token's `nonce` claim.
      return SocialCredential(provider: 'apple', idToken: token, firstName: c.givenName, lastName: c.familyName, nonce: raw);
    } on SignInWithAppleAuthorizationException catch (e) {
      if (e.code == AuthorizationErrorCode.canceled) throw const SocialCancelled();
      throw const SocialUnavailable();
    } on SocialUnavailable {
      rethrow;
    } catch (_) {
      throw const SocialUnavailable();
    }
  }

  static String _nonce([int length = 32]) {
    const chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final r = Random.secure();
    return List.generate(length, (_) => chars[r.nextInt(chars.length)]).join();
  }
}

/// Tests override it with a fake.
final socialSignInProvider = Provider<SocialSignIn>((ref) => NativeSocialSignIn());
