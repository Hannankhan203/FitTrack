import 'package:flutter/foundation.dart';

/// Event emitted when the host OS reports a transition from no usable network
/// to an available usable network.
///
/// This signal triggers re-evaluation of eligible pending step synchronization
/// batches; it does not claim remote backend reachability.
@immutable
final class StepConnectivityRestoredEvent {
  StepConnectivityRestoredEvent({DateTime? occurredAt})
    : occurredAt = (occurredAt ?? DateTime.now()).toUtc();

  final DateTime occurredAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StepConnectivityRestoredEvent && other.occurredAt == occurredAt;

  @override
  int get hashCode => occurredAt.hashCode;

  @override
  String toString() =>
      'StepConnectivityRestoredEvent(occurredAt: $occurredAt)';
}

/// Platform abstraction for lightweight usable-network restoration signals
/// used to trigger re-evaluation of eligible offline step sync batches.
abstract interface class StepConnectivitySource {
  /// Emits when the host platform transitions from no usable network to a
  /// usable network. Subscriptions must release underlying OS callbacks when
  /// cancelled.
  Stream<StepConnectivityRestoredEvent> get onConnectivityRestored;

  /// Best-effort snapshot query for whether the host OS currently reports a
  /// usable network. Returns `false` when unavailable or unsupported.
  Future<bool> isUsableNetworkAvailable();
}
