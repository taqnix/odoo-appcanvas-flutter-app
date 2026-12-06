import 'package:uuid/uuid.dart';

/// One `Idempotency-Key` per checkout attempt: retrying the SAME payload reuses the key (the server then returns the
/// order it already created), any change to the payload starts a new attempt with a new key.
class IdempotencyKeeper {
  IdempotencyKeeper({String Function()? generate}) : _generate = generate ?? (() => const Uuid().v4());
  final String Function() _generate;
  String? _fingerprint;
  String? _key;

  String keyFor(String fingerprint) {
    final key = _key;
    if (key != null && fingerprint == _fingerprint) return key;
    _fingerprint = fingerprint;
    return _key = _generate();
  }

  /// After an order was created: the next attempt is a new order.
  void reset() {
    _fingerprint = null;
    _key = null;
  }
}
