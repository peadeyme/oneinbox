import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A project: a folder of assistant chats with its own standing instructions
/// (a discount code, a tone, a deadline) that every chat in it knows.
class AsstProject {
  AsstProject({required this.id, required this.name, this.instructions = '', DateTime? createdAt}) : createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;
  String instructions;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {'id': id, 'n': name, 'i': instructions, 'at': createdAt.millisecondsSinceEpoch};

  static AsstProject? fromJson(Map<String, dynamic> j) {
    final id = j['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return AsstProject(
      id: id,
      name: (j['n'] ?? '').toString(),
      instructions: (j['i'] ?? '').toString(),
      createdAt: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
    );
  }
}

/// One line of an assistant chat, as kept (the cards with buttons are not kept:
/// only what was said, and what came of a "yes").
class AsstLine {
  AsstLine(this.mine, this.text, {this.note});

  final bool mine;
  final String text;

  /// After a card's button: «فرستادم ✓», «باشه، ثبت نکردم».
  final String? note;

  Map<String, dynamic> toJson() => {'m': mine ? 1 : 0, 't': text, if (note != null) 'x': note};

  static AsstLine fromJson(Map<String, dynamic> j) => AsstLine(j['m'] == 1, (j['t'] ?? '').toString(), note: j['x'] as String?);
}

/// One assistant chat (a «گفتگو»).
class AsstThread {
  AsstThread({required this.id, this.title = '', this.projectId, this.pinned = false, DateTime? updatedAt, List<AsstLine>? lines})
      : updatedAt = updatedAt ?? DateTime.now(),
        lines = lines ?? [];

  final String id;
  String title;
  String? projectId;
  bool pinned;
  DateTime updatedAt;
  final List<AsstLine> lines;

  Map<String, dynamic> toJson() => {
        'id': id,
        't': title,
        if (projectId != null) 'p': projectId,
        if (pinned) 'pin': 1,
        'at': updatedAt.millisecondsSinceEpoch,
        'l': lines.map((l) => l.toJson()).toList(),
      };

  static AsstThread? fromJson(Map<String, dynamic> j) {
    final id = j['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return AsstThread(
      id: id,
      title: (j['t'] ?? '').toString(),
      projectId: j['p'] as String?,
      pinned: j['pin'] == 1,
      updatedAt: DateTime.fromMillisecondsSinceEpoch((j['at'] as num?)?.toInt() ?? 0),
      lines: ((j['l'] as List?) ?? const []).whereType<Map>().map((m) => AsstLine.fromJson(m.cast<String, dynamic>())).toList(),
    );
  }
}

/// The assistant's chats and projects, kept on this phone.
class AsstThreads extends ChangeNotifier {
  AsstThreads._();
  static final I = AsstThreads._();

  static const _key = 'asst_threads_v1';
  static const maxThreads = 80;
  static const maxLines = 60;

  final projects = <AsstProject>[];
  final threads = <AsstThread>[];
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final p = await SharedPreferences.getInstance();
      final j = jsonDecode(p.getString(_key) ?? '{}') as Map<String, dynamic>;
      projects
        ..clear()
        ..addAll(((j['projects'] as List?) ?? const []).whereType<Map>().map((m) => AsstProject.fromJson(m.cast<String, dynamic>())).whereType<AsstProject>());
      threads
        ..clear()
        ..addAll(((j['threads'] as List?) ?? const []).whereType<Map>().map((m) => AsstThread.fromJson(m.cast<String, dynamic>())).whereType<AsstThread>());
    } catch (_) {}
    notifyListeners();
  }

  Future<void> save() async {
    notifyListeners();
    try {
      // the oldest unpinned chats go first
      threads.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      while (threads.length > maxThreads) {
        final i = threads.lastIndexWhere((t) => !t.pinned);
        if (i < 0) break;
        threads.removeAt(i);
      }
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode({'projects': projects.map((x) => x.toJson()).toList(), 'threads': threads.map((x) => x.toJson()).toList()}));
    } catch (_) {}
  }

  String _id(String p) => '$p${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  AsstThread? thread(String? id) => id == null ? null : threads.where((t) => t.id == id).firstOrNull;
  AsstProject? project(String? id) => id == null ? null : projects.where((p) => p.id == id).firstOrNull;

  /// A new, still-empty chat (saved only once something is said in it).
  AsstThread fresh({String? projectId}) => AsstThread(id: _id('t'), projectId: projectId);

  /// Adds a line; the first thing you say becomes the title.
  void add(AsstThread t, AsstLine line) {
    if (!threads.contains(t)) threads.insert(0, t);
    t.lines.add(line);
    while (t.lines.length > maxLines) {
      t.lines.removeAt(0);
    }
    if (t.title.isEmpty && line.mine) t.title = shortTitle(line.text);
    t.updatedAt = DateTime.now();
    save();
  }

  static String shortTitle(String s) {
    final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return one.length > 48 ? '${one.substring(0, 48)}…' : one;
  }

  AsstProject newProject(String name) {
    final p = AsstProject(id: _id('p'), name: name.trim());
    projects.insert(0, p);
    save();
    return p;
  }

  void deleteProject(AsstProject p, {bool withChats = false}) {
    projects.remove(p);
    if (withChats) {
      threads.removeWhere((t) => t.projectId == p.id);
    } else {
      for (final t in threads.where((t) => t.projectId == p.id)) {
        t.projectId = null;
      }
    }
    save();
  }

  void deleteThread(AsstThread t) {
    threads.remove(t);
    save();
  }

  List<AsstThread> inProject(String id) => threads.where((t) => t.projectId == id).toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  List<AsstThread> search(String q) {
    final s = q.trim().toLowerCase();
    final all = [...threads]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (s.isEmpty) return all;
    return all.where((t) => t.title.toLowerCase().contains(s) || t.lines.any((l) => l.text.toLowerCase().contains(s))).toList();
  }

  /// The last turns of a chat, for the model (so "and yesterday?" makes sense).
  static List<Map<String, dynamic>> history(AsstThread? t, {int turns = 6}) {
    if (t == null) return const [];
    final ls = t.lines.where((l) => l.text.trim().isNotEmpty).toList();
    final from = ls.length > turns ? ls.length - turns : 0;
    return [for (final l in ls.sublist(from)) {'role': l.mine ? 'user' : 'assistant', 'content': l.text}];
  }
}
