/// Holding an account against what its bank says is in it.
library;

/// One alert that stated a balance, beside the figure kept here after the
/// same entry.
typedef Stated = ({
  String entryId,

  /// When the alert came.
  DateTime at,
  int saidMinor,
  int hereMinor,
});

/// Where an account parted from its bank.
///
/// [missingMinor] is negative for money that left. It moved after [before]
/// and by the time of [after].
typedef BankGap = ({int missingMinor, Stated before, Stated after});

/// [last] is the newest alert with a balance. No [gap] means the two agree.
typedef BankCheck = ({Stated last, BankGap? gap});

/// A bank that rounds to whole units is not a bank that disagrees.
bool _same(int a, int b) => (a - b).abs() < 100;

/// Compares [stated], oldest first, or says nothing.
///
/// A difference on one alert is not a gap: a payment on hold, a fee that is
/// booked an hour later, or two alerts that arrived the wrong way round each
/// look like one and are gone by the next. So a difference counts only once
/// two alerts in a row repeat it, and only on an account that has agreed with
/// its bank before, because until then the balance here was never right to
/// begin with and nobody can say where it went wrong.
///
/// [explained] says a step has another reason, and is then not spoken of.
BankCheck? compareWithBank(
  List<Stated> stated, {
  required bool Function(BankGap gap, Stated last) explained,
}) {
  if (stated.isEmpty) return null;
  int off(Stated it) => it.saidMinor - it.hereMinor;

  final last = stated.last;
  if (_same(off(last), 0)) return (last: last, gap: null);

  // Differences that held, each with the first and last alert that said so.
  final held = <({Stated first, Stated last})>[];
  for (var i = 0; i < stated.length;) {
    var end = i;
    while (end + 1 < stated.length &&
        _same(off(stated[end + 1]), off(stated[i]))) {
      end++;
    }
    final before = held.lastOrNull;
    if (before != null && _same(off(before.first), off(stated[i]))) {
      // Back where it was: what came between was one of those.
      held.last = (first: before.first, last: stated[end]);
    } else if (end > i || _same(off(stated[i]), 0)) {
      held.add((first: stated[i], last: stated[end]));
    }
    i = end + 1;
  }
  final agreed = held.lastIndexWhere((it) => _same(off(it.first), 0));
  if (agreed < 0 || agreed == held.length - 1 || held.last.last != last) {
    return null;
  }

  // The newest step first. Once it is answered, the one before it shows.
  final from = held[held.length - 2].last;
  final to = held.last.first;
  final gap = (missingMinor: off(to) - off(from), before: from, after: to);
  return explained(gap, last) ? null : (last: last, gap: gap);
}
