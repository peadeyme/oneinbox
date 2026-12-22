/// AS2 / NX5 (22-12): what the assistant did, newest last, each with its way back (where there is one).
class AsstDid {
  AsstDid(this.title, {this.undo}) : at = DateTime.now();

  final String title;
  final void Function()? undo;
  final DateTime at;
  bool undone = false;

  bool get canUndo => undo != null && !undone;
}

class AsstLog {
  AsstLog._();

  static final List<AsstDid> items = [];

  static void add(String title, {void Function()? undo}) {
    items.add(AsstDid(title, undo: undo));
    if (items.length > 40) items.removeAt(0);
  }

  /// The last few minutes' work (for the card).
  static List<AsstDid> recent({int minutes = 5, int max = 4}) {
    final l = items.where((d) => DateTime.now().difference(d.at).inMinutes < minutes).toList();
    return l.length > max ? l.sublist(l.length - max) : l;
  }

  /// Takes one back. False: it can't be.
  static bool revert(AsstDid d) {
    if (!d.canUndo) return false;
    d.undo!();
    d.undone = true;
    return true;
  }

  static AsstDid? get lastUndoable => items.where((d) => d.canUndo && DateTime.now().difference(d.at).inMinutes < 5).lastOrNull;
}
