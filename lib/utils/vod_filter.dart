/// /api/vod returns live transmissions (live claims without a recording) next to films.
/// They have `duration == 0` — e.g. "iTVT Live", "relay", "RELAY #5", "🔴 ITVT - Oglądaj Na żywo" —
/// and cannot be played as VOD (Odysee: "stream doesn't have source data").
/// Hide them everywhere films are listed. UNTESTED (no Dart SDK was available).

/// True for a live transmission. [duration] is the `duration` field of /api/vod in seconds;
/// null (e.g. offline fallback items) counts as a film.
bool isLiveClaimDuration(num? duration) => duration != null && duration == 0;

/// Keeps only finished recordings. [durationOf] reads the duration from your own VOD model
/// (add `duration` to the model and to its JSON mapping: `json['duration']`).
List<T> withoutLiveClaims<T>(Iterable<T> items, num? Function(T item) durationOf) =>
    items.where((v) => !isLiveClaimDuration(durationOf(v))).toList();

/// Example mapping for a model class:
/// ```dart
/// factory VodItem.fromJson(Map<String, dynamic> j) => VodItem(
///   // ...existing fields...
///   duration: (j['duration'] as num?)?.toInt(),
/// );
/// final films = withoutLiveClaims(allItems, (v) => v.duration);
/// ```
