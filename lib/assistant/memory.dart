import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../app_state.dart';
import 'brain.dart';

/// What the assistant learns about one account (one phone number), kept on this phone:
///  • once, a full look at the chats: every customer's name the way it's written AND the
///    way it would be heard (Latin names in Persian letters and the other way round),
///    first names, handles without @ / _ / numbers;
///  • then, from what you do: the words you used for someone when it opened the right
///    chat, the chat you opened yourself right after it opened a wrong one (that's a
///    correction: those words mean that chat now), and who you open most (ties go to them).
class AsstMemory {
  AsstMemory._();
  static final I = AsstMemory._();

  String _acct = '';
  /// spoken words → conversation id
  final Map<String, String> _aliases = {};
  /// conversation id → how often you opened it through the assistant
  final Map<String, int> _opens = {};
  /// generated once per account: conversation id → the ways its name is heard
  final Map<String, List<String>> _heardAs = {};
  /// your corrections of what was heard: the whole sentence, and single words
  /// (this voice's own mishearings: «بس کن» → «باز کن»)
  final Map<String, String> _fix = {};
  final Map<String, String> _wordFix = {};
  bool _ready = false;

  /// What you told it to forget (so another device doesn't bring it back).
  final Set<String> _gone = {};
  AppState? _store;
  Timer? _shareT;

  /// D7 (24-12): names and corrections go to the owner's other devices with the shop's own sealed
  /// sync (never a member's, never to the AI). What's only guessed from the names stays here.
  Map<String, dynamic> _shared() => {'a': _aliases, 'f': _fix, 'w': _wordFix, 'x': _gone.toList()};

  void _share() {
    final st = _store;
    if (st == null || !st.myId.startsWith('o') || st.settings.personal) return;
    _shareT?.cancel();
    _shareT = Timer(const Duration(seconds: 3), () {
      final j = _shared();
      if (_sorted(j) != _sorted(st.settings.asstWords)) st.updateSettings((s) => s.asstWords = Map<String, dynamic>.from(jsonDecode(jsonEncode(j)) as Map));
    });
  }

  static String _sorted(Map<String, dynamic> j) => jsonEncode({
        for (final k in const ['a', 'f', 'w'])
          k: [for (final e in (((j[k] as Map?) ?? const {}).entries.map((e) => '${e.key}=${e.value}').toList()..sort())) e],
        'x': [for (final x in (j['x'] as List? ?? const [])) '$x']..sort(),
      });

  /// What another device learnt, put beside what's here.
  void _merge() {
    final j = _store?.settings.asstWords ?? const <String, dynamic>{};
    if (j.isEmpty || !(_store?.myId.startsWith('o') ?? false)) return;
    for (final x in (j['x'] as List? ?? const [])) {
      _gone.add('$x');
    }
    void put(Object? from, Map<String, String> to, String k) {
      if (from is Map) {
        for (final e in from.entries) {
          if (!_gone.contains('$k:${e.key}')) to.putIfAbsent('${e.key}', () => '${e.value}');
        }
      }
    }

    put(j['a'], _aliases, 'a');
    put(j['f'], _fix, 'f');
    put(j['w'], _wordFix, 'w');
    _aliases.removeWhere((k, _) => _gone.contains('a:$k'));
    _fix.removeWhere((k, _) => _gone.contains('f:$k'));
    _wordFix.removeWhere((k, _) => _gone.contains('w:$k'));
    _share();
  }

  void _forget(String k) {
    _gone.add(k);
    while (_gone.length > 200) {
      _gone.remove(_gone.first);
    }
  }

  /// Everything it has learnt, for the page that shows it.
  Map<String, String> get names => Map.unmodifiable(_aliases);
  Map<String, String> get fixes => Map.unmodifiable({..._wordFix, ..._fix});

  void forgetFix(String heard) {
    if (_fix.remove(heard) != null) _forget('f:$heard');
    if (_wordFix.remove(heard) != null) _forget('w:$heard');
    _save();
  }

  static String _key(String acct) => 'asst_mem_$acct';

  /// Loads this account's memory; the first time, looks through every chat once.
  Future<void> load(AppState store) async {
    final acct = store.account?.phone ?? 'demo';
    _store = store;
    if (_ready && acct == _acct) {
      _merge();
      return;
    }
    _acct = acct;
    _aliases.clear();
    _opens.clear();
    _heardAs.clear();
    _fix.clear();
    _wordFix.clear();
    _gone.clear();
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key(acct));
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        (j['a'] as Map?)?.forEach((k, v) => _aliases['$k'] = '$v');
        (j['o'] as Map?)?.forEach((k, v) => _opens['$k'] = (v as num).toInt());
        (j['h'] as Map?)?.forEach((k, v) => _heardAs['$k'] = [for (final x in (v as List)) '$x']);
        (j['f'] as Map?)?.forEach((k, v) => _fix['$k'] = '$v');
        (j['w'] as Map?)?.forEach((k, v) => _wordFix['$k'] = '$v');
        _gone.addAll([for (final x in (j['x'] as List? ?? const [])) '$x']);
      }
    } catch (_) {}
    _ready = true;
    _merge();
    _clean();
    analyze(store);
  }

  /// 16-12: words learnt for a chat that are only command words («چک کن»), whole sentences
  /// (a name is one to three words), or forms made from a short Latin name that sound like a
  /// verb («canan» → «کنن») — learnt by mistake; taken out once.
  void _clean() {
    bool bad(String k) {
      final ws = k.split(' ').where((w) => w.isNotEmpty).toList();
      return ws.length > 3 || ws.every(AssistantBrain.commandWords.contains);
    }
    final before = _aliases.length + _heardAs.values.fold<int>(0, (a, b) => a + b.length);
    _aliases.removeWhere((k, _) => bad(k));
    _heardAs.updateAll((_, v) => [for (final f in v) if (!bad(f)) f]);
    if (_aliases.length + _heardAs.values.fold<int>(0, (a, b) => a + b.length) != before) _save();
  }

  /// The once-per-account look (and new chats since): how each name is heard.
  void analyze(AppState store) {
    var added = false;
    for (final c in store.conversations) {
      if (!c.isPrivate || c.kind == 'saved' || _heardAs.containsKey(c.id)) continue;
      final cust = store.customer(c.customerId);
      final forms = <String>{};
      for (final n in [cust.name, cust.nameEn, if (cust.handle != null) cust.handle!]) {
        final clean = n.replaceAll(RegExp(r'[@_.\-0-9]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
        if (clean.length < 3) continue;
        forms.add(clean);
        forms.removeWhere((f) => f.split(' ').every(AssistantBrain.commandWords.contains));
        final first = clean.split(' ').first;
        if (first.length >= 3) forms.add(first);
        // a Latin name as you'd say it in Persian, and the other way round
        final fa = toPersian(clean);
        if (fa.length >= 3) {
          forms.add(fa);
          final f1 = fa.split(' ').first;
          if (f1.length >= 3) forms.add(f1);
          forms.removeWhere((f) => f.split(' ').every(AssistantBrain.commandWords.contains));
        }
      }
      if (forms.isNotEmpty) {
        _heardAs[c.id] = forms.toList();
        added = true;
      }
    }
    if (added) _save();
  }

  /// The chat these words point to, from what was learnt (null: nothing learnt).
  String? chatFor(String said) {
    final s = ' ${said.trim().toLowerCase()} ';
    String? best;
    var len = 0;
    _aliases.forEach((k, v) {
      if (k.length > len && s.contains(' $k ')) {
        best = v;
        len = k.length;
      }
    });
    if (best != null) return best;
    // the generated forms: longest one heard wins; ties → the one you open most
    var score = 0;
    _heardAs.forEach((id, forms) {
      for (final f in forms) {
        if (!s.contains(' $f ')) continue;
        final sc = f.length * 100 + (_opens[id] ?? 0);
        if (sc > score) {
          score = sc;
          best = id;
        }
      }
    });
    return best;
  }

  int opens(String convId) => _opens[convId] ?? 0;

  // ── learning from what you do ──

  String? _lastWords;
  String? _lastOpened;
  DateTime _lastAt = DateTime(2000);

  /// The assistant opened [convId] for [words] («پیوی ماک»).
  void opened(String words, String convId) {
    _lastWords = _nameWords(words);
    _lastOpened = convId;
    _lastAt = DateTime.now();
    _opens[convId] = (_opens[convId] ?? 0) + 1;
    // it stayed open: those words mean this chat
    Timer(const Duration(seconds: 8), () {
      final lw = _lastWords;
      if (_lastOpened == convId && lw != null && lw.isNotEmpty && lw.split(' ').length <= 3 && !lw.split(' ').every(AssistantBrain.commandWords.contains)) {
        _aliases[_lastWords!] = convId;
        _save();
      }
    });
    _save();
  }

  /// You opened a chat yourself. Right after the assistant opened another one: a correction.
  void openedByHand(String convId) {
    if (_lastOpened == null || _lastOpened == convId || _lastWords == null) return;
    if (DateTime.now().difference(_lastAt).inSeconds > 15) return;
    _aliases[_lastWords!] = convId;
    _lastOpened = convId;
    _save();
  }

  // ── what you corrected (13-12) ──

  /// What this account taught about how it's heard, applied to [s] (normalised).
  String fixHeard(String s) {
    final whole = _fix[s];
    if (whole != null) return whole;
    if (_wordFix.isEmpty) return s;
    return s.split(' ').map((w) => _wordFix[w] ?? w).join(' ');
  }

  /// You fixed what was heard ([heard] → [meant]): kept for this account. Words that
  /// differ one-for-one (same number of words, at most two different) are learnt too.
  void learnFix(String heard, String meant) {
    final h = heard.trim(), m = meant.trim();
    if (h.isEmpty || m.isEmpty || h == m) return;
    if (h.length <= 80) _fix[h] = m;
    final a = h.split(' '), b = m.split(' ');
    if (a.length == b.length) {
      final diff = [for (var i = 0; i < a.length; i++) if (a[i] != b[i]) i];
      if (diff.isNotEmpty && diff.length <= 2) {
        for (final i in diff) {
          if (a[i].length >= 2 && b[i].length >= 2) _wordFix[a[i]] = b[i];
        }
      }
    }
    // keep it small: the oldest corrections go first
    while (_fix.length > 300) {
      _fix.remove(_fix.keys.first);
    }
    while (_wordFix.length > 200) {
      _wordFix.remove(_wordFix.keys.first);
    }
    _save();
  }

  /// [words] (a name, as heard) mean [convId] from now on.
  void learnName(String words, String convId) {
    final w = _nameWords(words);
    if (w.isEmpty || w.split(' ').length > 3 || w.split(' ').every(AssistantBrain.commandWords.contains)) return;
    _aliases[w] = convId;
    _gone.remove('a:$w');
    _save();
  }

  /// The last chat the assistant opened (for «همون»، «دوباره»).
  String? get lastOpened => _lastOpened;

  /// The names you gave this chat for the assistant (profile → «اسم برای دستیار»).
  List<String> namesOf(String convId) => [for (final e in _aliases.entries) if (e.value == convId) e.key];

  void forgetName(String words) {
    final k = _aliases.containsKey(words) ? words : _nameWords(words);
    if (_aliases.remove(k) != null) {
      _forget('a:$k');
      _save();
    }
  }

  /// The words that named the person (the command words taken out).
  /// (13-12: `\b` never matched after Persian letters, so «باز کن» stayed in the name.)
  static String _nameWords(String said) => ' ${said.toLowerCase()} '
      .replaceAll(RegExp(r'(?<=\s)(?:بازش کن|باز کن|برو توی|برو تو|برو به|چت|پیوی|دایرکت|پی وی|گفتگو|باز|کن|برو|رو|را|open|chat)(?=\s)'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  Future<void> _save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key(_acct), jsonEncode({'a': _aliases, 'o': _opens, 'h': _heardAs, 'f': _fix, 'w': _wordFix, 'x': _gone.toList()}));
    } catch (_) {}
    _share();
  }

  /// Latin letters → how a Persian speaker writes the name (rough, good enough to match):
  /// niloofar → نیلوفر, salimian → سلیمیان, maahak → ماهک, zahra → زهرا.
  static String toPersian(String latin) {
    if (!RegExp(r'[a-z]').hasMatch(latin)) return '';
    String word(String w) {
      var s = w;
      const pairs = [
        ['sh', 'ش'], ['ch', 'چ'], ['kh', 'خ'], ['gh', 'ق'], ['zh', 'ژ'], ['ph', 'ف'], ['th', 'ت'], ['ck', 'ک'],
        ['oo', 'و'], ['ou', 'و'], ['ee', 'ی'], ['ei', 'ی'], ['ai', 'ای'], ['ia', 'یا'], ['aa', 'ا'], ['ie', 'ی'],
      ];
      for (final p in pairs) {
        s = s.replaceAll(p[0], p[1]);
      }
      final out = StringBuffer();
      for (var i = 0; i < s.length; i++) {
        final ch = s[i];
        final first = i == 0, last = i == s.length - 1;
        out.write(switch (ch) {
          // a short «a» / «e» inside a word isn't written in Persian
          'a' => first ? 'آ' : (last ? 'ا' : ''),
          'e' => first ? 'ا' : (last ? 'ه' : ''),
          'o' => first ? 'او' : 'و',
          'i' => first ? 'ای' : 'ی',
          'u' => first ? 'او' : 'و',
          'b' => 'ب', 'c' => 'ک', 'd' => 'د', 'f' => 'ف', 'g' => 'گ', 'h' => 'ه', 'j' => 'ج', 'k' => 'ک', 'l' => 'ل', 'm' => 'م',
          'n' => 'ن', 'p' => 'پ', 'q' => 'ق', 'r' => 'ر', 's' => 'س', 't' => 'ت', 'v' => 'و', 'w' => 'و', 'x' => 'کس', 'y' => 'ی', 'z' => 'ز',
          _ => ch,
        });
      }
      return out.toString();
    }

    return latin.split(' ').where((w) => w.isNotEmpty).map(word).join(' ').trim();
  }
}
