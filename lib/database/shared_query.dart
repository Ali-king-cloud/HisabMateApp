import 'dart:async';

/// Share one read per key while there are subscribers. Bursts during a read
/// invalidate its result and request only one subsequent read.
class SharedQuery<K, T extends Object> {
  SharedQuery(this._read, this._changes);
  final Future<T> Function(K) _read;
  final Stream<void> _changes;
  final _active = <K, _Readers<T>>{};

  Stream<T> watch(K key) => Stream.multi((sink) {
    final readers = _active.putIfAbsent(key, _Readers<T>.new);
    readers.sinks.add(sink);
    sink.onCancel = () async {
      readers.sinks.remove(sink);
      if (readers.sinks.isEmpty) {
        _active.remove(key);
        await readers.subscription.cancel();
      }
    };
    if (readers.sinks.length > 1) {
      if (readers.latest case final value?) sink.add(value);
      return;
    }

    Future<void> refresh() async {
      readers.latest = null;
      readers.dirty = true;
      if (readers.reading) return;
      readers.reading = true;
      try {
        while (readers.dirty && readers.sinks.isNotEmpty) {
          readers.dirty = false;
          try {
            final value = await _read(key);
            if (readers.dirty) continue;
            readers.latest = value;
            for (final s in readers.sinks) {
              s.add(value);
            }
          } catch (error, stack) {
            if (!readers.dirty) readers.error(error, stack);
          }
        }
      } finally {
        readers.reading = false;
      }
    }

    readers.subscription = _changes.listen(
      (_) => refresh(),
      onError: readers.error,
    );
    refresh();
  });
}

class _Readers<T extends Object> {
  final sinks = <MultiStreamController<T>>{};
  late final StreamSubscription<void> subscription;
  T? latest;
  bool dirty = false, reading = false;
  void error(Object error, StackTrace stack) {
    for (final s in sinks) {
      s.addError(error, stack);
    }
  }
}
