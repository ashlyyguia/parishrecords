/// Firestore range for a From/To date filter: 00:00 on [from] (inclusive) to
/// 00:00 the day after [to] (exclusive), local time.
({DateTime? start, DateTime? endExclusive}) requestDateBounds(
  DateTime? from,
  DateTime? to,
) {
  return (
    start: from == null ? null : DateTime(from.year, from.month, from.day),
    endExclusive: to == null ? null : DateTime(to.year, to.month, to.day + 1),
  );
}
