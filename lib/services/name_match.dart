/// Name matching between a household member and a parish register entry.
///
/// [nameMatchScore] ranks candidates (used by the parishioner's "pick a
/// record" list, which deliberately shows weak matches). Automatic linking
/// must additionally pass [isConfidentAutoLinkMatch], because a score alone
/// lets one shared first name ("john") attach a stranger's record.
library;

String normalizeName(String raw) {
  final s = raw.toLowerCase().trim();
  final cleaned = s.replaceAll(RegExp(r"[^a-z0-9\s]"), ' ');
  return cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// The name as written plus, for "Last, First", the swapped orders.
List<String> nameVariants(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return const [];
  final variants = <String>{trimmed};
  if (trimmed.contains(',')) {
    final parts = trimmed
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length == 2) {
      variants.add('${parts[1]} ${parts[0]}');
      variants.add('${parts[0]} ${parts[1]}');
    }
  }
  return variants.toList();
}

int nameMatchScore(String memberName, String recordName) {
  var best = 0;
  for (final m in nameVariants(memberName)) {
    for (final r in nameVariants(recordName)) {
      final s = _nameMatchScoreSingle(m, r);
      if (s > best) best = s;
    }
  }
  return best;
}

int _nameMatchScoreSingle(String memberName, String recordName) {
  final a = normalizeName(memberName);
  final b = normalizeName(recordName);
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 100;
  if (a.contains(b) || b.contains(a)) return 88;

  final aTokens = a.split(' ').where((t) => t.isNotEmpty).toList();
  final bTokens = b.split(' ').where((t) => t.isNotEmpty).toList();
  if (aTokens.isEmpty || bTokens.isEmpty) return 0;

  final aSorted = List<String>.from(aTokens)..sort();
  final bSorted = List<String>.from(bTokens)..sort();
  if (aSorted.join(' ') == bSorted.join(' ')) return 92;

  final aSet = aTokens.toSet();
  final bSet = bTokens.toSet();
  final common = aSet.intersection(bSet).length;
  if (common == 0) return 0;

  final union = aSet.union(bSet).length;
  final jaccard = union == 0 ? 0.0 : common / union;
  if (jaccard >= 0.66) return 85;
  if (jaccard >= 0.5) return 78;

  final minLen = aSet.length < bSet.length ? aSet.length : bSet.length;
  final overlap = common / minLen;
  if (overlap >= 0.75) return 80;
  if (overlap >= 0.5) return 72;

  if (aTokens.length >= 2 && bTokens.length >= 2) {
    final aFirst = aTokens.first;
    final aLast = aTokens.last;
    final bFirst = bTokens.first;
    final bLast = bTokens.last;
    if ((aFirst == bFirst && aLast == bLast) ||
        (aFirst == bLast && aLast == bFirst)) {
      return 82;
    }
  }

  if (overlap >= 0.34) return 58;
  return 0;
}

/// Surname particles, suffixes and abbreviations that many unrelated people
/// share; they are not evidence that two names are the same person.
const _nonIdentifyingTokens = {
  'de', 'del', 'dela', 'la', 'las', 'los', 'delos', 'san', 'santa', 'sta',
  'sto', 'ma', 'mª', 'jr', 'sr', 'ii', 'iii', 'iv', 'y', 'and',
};

Set<String> _identifyingTokens(String raw) => normalizeName(raw)
    .split(' ')
    .where((t) =>
        t.length >= 2 &&
        !RegExp(r'^\d+$').hasMatch(t) &&
        !_nonIdentifyingTokens.contains(t))
    .toSet();

/// True when the names share at least two identifying words (e.g. first name
/// and surname). Required before a record is linked without a person
/// choosing it.
///
/// A couple ("Groom & Bride") is checked one person at a time: pooled, a
/// child carrying both parents' surnames would match the parents' wedding.
bool isConfidentAutoLinkMatch(String memberName, String recordName) {
  final member = _identifyingTokens(memberName);
  if (member.length < 2) return false;
  final people = recordName.split(RegExp(r'\s+(?:&|and)\s+', caseSensitive: false));
  return people.any(
    (person) => member.intersection(_identifyingTokens(person)).length >= 2,
  );
}
