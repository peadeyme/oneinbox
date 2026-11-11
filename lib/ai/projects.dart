/// Assistant projects: a name, standing instructions, reference files and chats.
class AiMsg {
  AiMsg(this.user, this.text, this.at);

  final bool user;
  final String text;
  final DateTime at;

  Map<String, dynamic> toJson() => {'u': user, 't': text, 'at': at.toIso8601String()};
  factory AiMsg.fromJson(Map<String, dynamic> j) => AiMsg(j['u'] == true, (j['t'] ?? '').toString(), DateTime.tryParse('${j['at']}') ?? DateTime.now());
}

class AiChat {
  AiChat({required this.id, required this.title, List<AiMsg>? messages}) : messages = messages ?? [];

  final String id;
  String title;
  final List<AiMsg> messages;

  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'm': messages.map((e) => e.toJson()).toList()};
  factory AiChat.fromJson(Map<String, dynamic> j) => AiChat(
        id: j['id'].toString(),
        title: (j['title'] ?? '').toString(),
        messages: ((j['m'] as List?) ?? []).map((e) => AiMsg.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      );
}

class AiProject {
  AiProject({required this.id, required this.name, this.instructions = '', this.emoji = '✨', List<String>? files, List<AiChat>? chats})
      : files = files ?? [],
        chats = chats ?? [];

  final String id;
  String name;
  String instructions;
  String emoji;
  final List<String> files; // file paths on this phone
  final List<AiChat> chats;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'ins': instructions,
        'emoji': emoji,
        'files': files,
        'chats': chats.map((e) => e.toJson()).toList(),
      };

  factory AiProject.fromJson(Map<String, dynamic> j) => AiProject(
        id: j['id'].toString(),
        name: (j['name'] ?? '').toString(),
        instructions: (j['ins'] ?? '').toString(),
        emoji: (j['emoji'] ?? '✨').toString(),
        files: ((j['files'] as List?) ?? []).map((e) => e.toString()).toList(),
        chats: ((j['chats'] as List?) ?? []).map((e) => AiChat.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      );
}
