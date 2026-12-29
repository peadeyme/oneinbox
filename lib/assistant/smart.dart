import '../ai/privacy.dart';
import 'dart:convert';

import '../app_state.dart';
import '../books.dart';
import '../data.dart';
import '../server.dart';
import 'brain.dart';
import 'jobs.dart';
import 'pointer.dart';
import 'memory.dart';

/// The assistant's second brain: when its own rules don't understand a request,
/// the model set for «assistant» in the admin panel (through Inzo's server)
/// decides which of these tools to run. The tools run here, on the phone; only
/// their short results go to the model. Sending anything still waits for "yes".
class SmartAssistant {
  SmartAssistant(this.store, {required this.fa, this.chatId, this.voice = true});

  final AppState store;
  final bool fa;

  /// Spoken (short answers) or typed on the chat page (full answers).
  final bool voice;
  final String? chatId;

  static bool get available => !aiOffNow && Server.hasSession && Server.on('ai_assistant', fallback: false);

  /// The last few turns, so "and yesterday?" or "tell him that" make sense.
  static final List<Map<String, dynamic>> _history = [];
  static DateTime _historyAt = DateTime(2000);

  /// R11: an early guess that wasn't used leaves no trace in the history.
  static (List<Map<String, dynamic>>, DateTime) snapshot() => (List.of(_history), _historyAt);
  static void restore((List<Map<String, dynamic>>, DateTime) s) {
    _history
      ..clear()
      ..addAll(s.$1);
    _historyAt = s.$2;
  }

  /// This sentence (13-12, O1): sends may only come from what you just said.
  String _asked = '';

  /// The open project's standing instructions (assistant page), sent with every question.
  static String projectNote = '';

  /// The assistant page switched chats: its own last turns, and its project's instructions.
  static void useThread(List<Map<String, dynamic>> history, {String project = ''}) {
    _history
      ..clear()
      ..addAll(history);
    final p = project.trim();
    projectNote = p.length > 700 ? p.substring(0, 700) : p;
  }

  String t(String f, String e) => fa ? f : e;

  AssistantBrain get _brain => AssistantBrain(store, chatId: chatId, fa: fa);

  /// Personal mode: no sales report, and nothing worded for a seller.
  List<Map<String, dynamic>> get _toolsHere {
    if (!store.settings.personal) return _tools;
    final keep = [for (final x in _tools) if ((x['function'] as Map)['name'] != 'report') x];
    final s = jsonEncode(keep)
        .replaceAll('Go to a part of the app: chats, orders, contacts, studio, settings, an inbox tab (all, waiting, mine, unpaid)', 'Go to a part of the app: chats, contacts, studio, settings, an inbox tab (all, waiting)')
        .replaceAll('e.g. a product name or a question', 'e.g. a name or a question')
        .replaceAll('it ships tomorrow', 'I’ll be late')
        .replaceAll('Customers', 'People')
        .replaceAll('customers', 'people')
        .replaceAll('a customer', 'someone')
        .replaceAll('one customer', 'one person')
        .replaceAll('the customer', 'the person')
        .replaceAll('the seller', 'the user')
        .replaceAll('The seller', 'The user');
    // the tool's own names stay as the code below knows them
    return [for (final x in jsonDecode(s.replaceAll('waiting_people', 'waiting_customers')) as List) Map<String, dynamic>.from(x as Map)];
  }

  static const _tools = [
    {
      'type': 'function',
      'function': {
        'name': 'waiting_customers',
        'description': 'Customers whose last message has no reply yet (who is waiting for the seller).',
        'parameters': {'type': 'object', 'properties': {}},
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'unread_chats',
        'description': 'Chats with unread messages.',
        'parameters': {'type': 'object', 'properties': {}},
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'report',
        'description': 'Numbers for a period: sales, orders, or payment receipts customers sent.',
        'parameters': {
          'type': 'object',
          'properties': {
            'what': {'type': 'string', 'enum': ['sales', 'orders', 'receipts']},
            'period': {'type': 'string', 'enum': ['today', 'yesterday', 'last_night', 'week', 'month']},
          },
          'required': ['what', 'period'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'today_summary',
        'description': 'A short summary of today: new messages, answered by the bot, waiting.',
        'parameters': {'type': 'object', 'properties': {}},
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'search_messages',
        'description': 'Find messages (last 30 days) that contain words, e.g. a product name or a question.',
        'parameters': {
          'type': 'object',
          'properties': {'query': {'type': 'string'}},
          'required': ['query'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'read_chat',
        'description': 'The latest messages with one customer, found by name (or the open chat when name is empty).',
        'parameters': {
          'type': 'object',
          'properties': {'name': {'type': 'string'}},
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'open_chat',
        'description': 'Open the chat with a customer on screen.',
        'parameters': {
          'type': 'object',
          'properties': {'name': {'type': 'string'}},
          'required': ['name'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'send_messages',
        'description': 'Prepare different replies to several customers at once (e.g. "answer all of their questions"): one message per person, each written for that person. Read a chat only when its answer depends on it. For the SAME text to everyone use send_same instead. The seller sees them all and confirms once.',
        'parameters': {
          'type': 'object',
          'properties': {
            'messages': {
              'type': 'array',
              'items': {
                'type': 'object',
                'properties': {'name': {'type': 'string'}, 'text': {'type': 'string'}},
                'required': ['name', 'text'],
              },
            },
          },
          'required': ['messages'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'send_same',
        'description': 'Send the same short message to a group at once (e.g. "send them all a thank-you emoji", "tell everyone waiting it ships tomorrow"). Do NOT read their chats for this. text is the actual message (an emoji is fine). The seller confirms once.',
        'parameters': {
          'type': 'object',
          'properties': {
            'text': {'type': 'string'},
            'who': {'type': 'string', 'enum': ['waiting', 'unread', 'last_list']},
          },
          'required': ['text'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'remind',
        'description': 'Set a reminder to follow up with a customer later: at that time the seller gets a notification and the chat waits in “today’s follow-ups” with this message ready in the box; nothing is sent until the seller sends it. Use for “remind me tomorrow to message Sara”, “in 2 hours ask Ali about the payment”. minutes = how many minutes from now (e.g. 120; tomorrow morning ≈ until 10:00 tomorrow). text = the message to send then (in the customer’s language), may be empty.',
        'parameters': {
          'type': 'object',
          'properties': {'name': {'type': 'string'}, 'minutes': {'type': 'integer'}, 'text': {'type': 'string'}},
          'required': ['name', 'minutes'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'press',
        'description': 'Press something on the screen by its label (a button, a row, a Settings page, a chip like «رسمی‌تر»), exactly as the user would tap it. Use the labels listed under «روی صفحه» in the context.',
        'parameters': {'type': 'object', 'properties': {'label': {'type': 'string'}}, 'required': ['label']},
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'scroll',
        'description': 'Scroll the list or chat on screen: down, up, top, end.',
        'parameters': {'type': 'object', 'properties': {'dir': {'type': 'string', 'enum': ['down', 'up', 'top', 'end']}}, 'required': ['dir']},
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'back',
        'description': 'Go back one screen.',
        'parameters': {'type': 'object', 'properties': {}},
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'rewrite',
        'description': 'Rewrite the text in the open chat’s message box: shorter, formal, friendly, better, en (to English), fa (to Persian).',
        'parameters': {'type': 'object', 'properties': {'how': {'type': 'string', 'enum': ['shorter', 'formal', 'friendly', 'better', 'en', 'fa']}}, 'required': ['how']},
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'record_voice',
        'description': 'The seller wants to send a voice message (e.g. «ویس بگیر»، «می‌خوام براش ویس بدم»): opens that chat and records; it is sent by itself after 2 s of quiet. name = the customer (empty = the open chat); channel optional (telegram, instagram…).',
        'parameters': {
          'type': 'object',
          'properties': {'name': {'type': 'string'}, 'channel': {'type': 'string'}},
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'go_to',
        'description': 'Go to a part of the app: chats, orders, contacts, studio, settings, an inbox tab (all, waiting, mine, unpaid), or one messenger’s chats tab (telegram, instagram, whatsapp, bale, eitaa, rubika).',
        'parameters': {
          'type': 'object',
          'properties': {'where': {'type': 'string'}},
          'required': ['where'],
        },
      },
    },
    {
      'type': 'function',
      'function': {
        'name': 'send_message',
        'description': 'Send a message to a customer (by name, or the open chat when name is empty). The seller sees one approval card and confirms once; nothing else to do. Call it right away when the seller asks you to write, reply, thank or tell someone something — do not ask first. text is ONLY the message itself, exactly as it should arrive: no label, no colon, no quotes, no name in front (e.g. for «بهش بگو: سلام دارم تست می‌کنم» text is «سلام دارم تست می‌کنم»). channels: when the seller names messengers («تو تلگرام و اینستا», «همه‌جا») list them (telegram, instagram, whatsapp, bale, eitaa, rubika, all); the same person on each named messenger gets it.',
        'parameters': {
          'type': 'object',
          'properties': {
            'name': {'type': 'string'},
            'text': {'type': 'string'},
            'channels': {'type': 'array', 'items': {'type': 'string'}},
          },
          'required': ['text'],
        },
      },
    },
  ];

  /// The answer, or null when the smart assistant isn't reachable (then the
  /// local "I can't do that yet" stays).
  Future<AsstReply?> ask(String text, {void Function(String soFar)? onPiece}) async {
    if (!await AiPrivacy.ensure(fa: fa)) {
      return AsstReply(t('بدون موافقتت چیزی برای هوش مصنوعی فرستاده نمی‌شه', 'Nothing goes to AI without your OK'), unsure: true);
    }
    _asked = AssistantBrain.norm(text);
    // spoken commands never lean on old turns (an old text went to the wrong person);
    // typed chats keep a short memory, but not one that's gone stale
    if (DateTime.now().difference(_historyAt) > Duration(minutes: voice ? 1 : 10)) _history.clear();
    final past = voice ? _history.sublist(_history.length > 2 ? _history.length - 2 : 0) : _history;
    final msgs = <Map<String, dynamic>>[...past, {'role': 'user', 'content': text}];
    List<AsstItem> shown = const [];
    for (var step = 0; step < 4; step++) {
      final Map<String, dynamic> j;
      try {
        final body = {'messages': msgs, 'tools': [..._toolsHere, AsstJobs.tool(personal: store.settings.personal)], 'lang': fa ? 'fa' : 'en', 'context': _context(), 'mode': voice ? 'voice' : 'chat'};
        // RT4 (22-12): typed questions get their answer as it's written (an older server answers in one piece)
        j = onPiece == null ? await Server.call('POST', '/assistant/chat', body: body, wait: const Duration(seconds: 45)) : await _streamed(body, onPiece);
      } on ApiError catch (e) {
        if (e.code == 'off' || e.code == 'no_model') return null;
        return AsstReply(_why(e), unsure: true);
      } catch (_) {
        return AsstReply(t('دستیار هوشمند الان جواب نداد؛ چند لحظه دیگه دوباره بپرس', 'The smart assistant didn’t answer — ask again in a moment'), unsure: true);
      }
      final m = (j['message'] as Map?)?.cast<String, dynamic>() ?? const {};
      final calls = (m['tool_calls'] as List?) ?? const [];
      final content = (m['content'] ?? '').toString().trim();
      if (calls.isEmpty) {
        _remember(text, content);
        if (content.isEmpty) return null;
        return AsstReply(content, items: shown);
      }
      msgs.add({'role': 'assistant', 'content': content, 'tool_calls': calls});
      for (final raw in calls) {
        final call = (raw as Map).cast<String, dynamic>();
        final fn = ((call['function'] as Map?) ?? const {}).cast<String, dynamic>();
        final name = (fn['name'] ?? '').toString();
        Map<String, dynamic> args = const {};
        try {
          args = (jsonDecode((fn['arguments'] ?? '{}').toString()) as Map).cast<String, dynamic>();
        } catch (_) {}
        // C12 (24-12): the job table, by the model
        final _Result r;
        if (name == 'do_jobs') {
          final o = await AsstJobs.steps(store, args['steps'], fa: fa, chatId: chatId);
          final area = [for (final x in (args['steps'] as List? ?? const []).whereType<Map>()) AsstJobs.byId('${x['job']}')?.area ?? ''];
          r = o.bad && o.chips.isEmpty && o.open == null && step < 3
              ? _Result(jsonEncode({'error': o.say, ...?o.data}))
              : _Result('shown to the user', reply: AsstJobs.reply(store, o, fa: fa, area: area.length == 1 ? area.first : ''));
        } else {
          r = _run(name, args);
        }
        // something to confirm or a chat to open ends the turn here
        if (r.reply != null) {
          _remember(text, r.reply!.say);
          return r.reply;
        }
        if (r.items.isNotEmpty) shown = r.items;
        msgs.add({'role': 'tool', 'tool_call_id': (call['id'] ?? '').toString(), 'content': r.result});
      }
    }
    return null;
  }

  Future<Map<String, dynamic>> _streamed(Map<String, dynamic> body, void Function(String soFar) onPiece) async {
    final b = StringBuffer();
    var calls = const <dynamic>[];
    await for (final j in Server.stream('/assistant/chat', {...body, 'stream': true})) {
      final t = j['t'];
      if (t is String && t.isNotEmpty) {
        b.write(t);
        onPiece(b.toString());
      }
      if (j['tool_calls'] is List) calls = j['tool_calls'] as List;
    }
    return {
      'message': {'content': b.toString(), 'tool_calls': calls},
    };
  }

  /// What went wrong, in the language you spoke (not the app's).
  String _why(ApiError e) => switch (e.code) {
        'limit' => t('سقف امروزِ دستیار هوشمند پر شده؛ فردا دوباره', 'Today’s limit for the smart assistant is used up — try tomorrow'),
        'timeout' => t('جواب دستیار طول کشید؛ یه بار دیگه بپرس', 'The answer took too long — ask once more'),
        'offline' => t('به سرور اینزو وصل نشد؛ اینترنت رو چک کن و دوباره بپرس', 'Couldn’t reach Inzo — check your internet and ask again'),
        'network' => t('ارتباط وسط کار قطع شد؛ یه بار دیگه بپرس', 'The connection dropped — ask once more'),
        _ => t('دستیار هوشمند الان جواب نداد؛ چند لحظه دیگه دوباره بپرس', 'The smart assistant didn’t answer — ask again in a moment'),
      };

  void _remember(String asked, String answer) {
    _historyAt = DateTime.now();
    _history
      ..add({'role': 'user', 'content': asked})
      ..add({'role': 'assistant', 'content': answer});
    while (_history.length > 6) {
      _history.removeAt(0);
    }
  }

  /// What the model should know without asking: who's open, how many wait.
  String _context() {
    final waiting = store.conversations.where(store.needsYou).length;
    final unread = store.conversations.where((c) => !c.muted && !c.archived && c.unread > 0).length;
    final open = chatId == null ? null : store.conversation(chatId!);
    final who = open == null ? '' : ' چت باز: ${store.customer(open.customerId).show(fa)} (${open.channel.nameFa}).';
    // the names too, so most questions take one answer instead of a tool call and a second answer
    final names = store.sortedConversations.where(store.needsYou).take(8).map((c) => store.customer(c.customerId).show(fa)).join('، ');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sold = store.orders.where((o) => o.status != OrderStatus.canceled && !o.createdAt.isBefore(today)).toList();
    final sum = Books.sold(store.orders, today);
    final personal = store.settings.personal;
    final facts = personal ? '' : store.settings.shopFactsFa();
    final low = personal ? '' : store.products.where((p) => p.totalStock > 0 && p.totalStock < 2).map((p) => p.name).take(5).join('، ');
    final out = personal ? '' : store.products.where((p) => p.stock.isNotEmpty && p.totalStock == 0).map((p) => p.name).take(5).join('، ');
    final note = projectNote.isEmpty ? '' : 'دستورالعمل پروژه (همیشه رعایت کن): $projectNote. ';
    // what can be pressed on screen right now: any of these can be done with the press tool
    final onScreen = AsstScreen.labels(max: 40, states: true).join(' | ');
    return '${note}منتظر جواب: $waiting نفر${names.isEmpty ? '' : ' ($names)'}. چت‌های خوانده‌نشده: $unread.${personal ? '' : ' امروز: ${sold.length} سفارش ثبت شده، $sum تومان فروش که پولش اومده.'}$who'
        '${facts.isEmpty ? '' : ' فروشگاه: $facts.'}${low.isEmpty ? '' : ' رو به اتمام: $low.'}${out.isEmpty ? '' : ' تموم شده: $out.'}'
        '${onScreen.isEmpty ? '' : ' روی صفحه (قابل زدن با press): $onScreen.'}'
        ' هر کاری که کاربر با دست می‌تونه بکنه رو با ابزارها انجام بده (press، scroll، back، rewrite، go_to)؛ هیچ‌وقت نگو «نمی‌تونم». جواب‌ها حداکثر یه جمله‌ی کوتاه.';
  }

  static final _sendWords = RegExp(r'بفرست|بنویس|بگو|پیام بده|جواب|بپرس|تشکر|send|write|tell|reply|answer|ask');
  static final _makeWords = RegExp(r'جواب|یه پیام|یه متن|مودبانه|محترمانه|عذرخواهی|تشکر|تبریک|پیگیری|answer|reply|polite|apolog|thank');

  /// The text came from this sentence (or you asked it to write one), not from an old turn.
  bool _fromThisSentence(String text) {
    if (_makeWords.hasMatch(_asked)) return true;
    final w = AssistantBrain.norm(text).split(' ').where((x) => x.length > 1).toList();
    if (w.isEmpty) return false;
    final hit = w.where((x) => _asked.contains(x)).length;
    return hit / w.length >= 0.5;
  }

  _Result _run(String name, Map<String, dynamic> a) {
    // sending only when THIS sentence asks for it (13-12, O1)
    if (const {'send_messages', 'send_same', 'send_message'}.contains(name)) {
      if (!_sendWords.hasMatch(_asked)) return _Result('{"error":"the seller did not ask to send anything in this sentence; do not send"}');
      final txt = (a['text'] ?? '').toString();
      if (name != 'send_messages' && txt.trim().isNotEmpty && !_fromThisSentence(txt)) {
        return _Result('ask', reply: AsstReply(t('چی بنویسم؟ متنش رو بگو', 'What should I write? Say the text')));
      }
    }
    switch (name) {
      case 'waiting_customers':
        return _fromBrain(fa ? 'کیا منتظر جوابن' : 'who is waiting for a reply');
      case 'unread_chats':
        return _fromBrain(fa ? 'خوانده نشده' : 'unread');
      case 'today_summary':
        return _fromBrain(fa ? 'خلاصه امروز' : 'today summary');
      case 'report':
        if (store.settings.personal) return _Result('{"error":"personal mode: no sales here"}');
        final what = switch (a['what']) { 'orders' => fa ? 'سفارش' : 'orders', 'receipts' => fa ? 'رسید' : 'receipts', _ => fa ? 'فروش' : 'sales' };
        final when = switch (a['period']) {
          'yesterday' => fa ? 'دیروز' : 'yesterday',
          'last_night' => fa ? 'از دیشب' : 'last night',
          'week' => fa ? 'این هفته' : 'this week',
          'month' => fa ? 'این ماه' : 'this month',
          _ => fa ? 'امروز' : 'today',
        };
        return _fromBrain('$what $when');
      case 'search_messages':
        return _search((a['query'] ?? '').toString());
      case 'read_chat':
        final c = _find((a['name'] ?? '').toString());
        if (c == null) return _Result('{"error":"not found"}');
        final last = c.messages.where((m) => !m.service).toList();
        final few = last.sublist(last.length > 12 ? last.length - 12 : 0);
        final said = AiPrivacy.redactAll([for (final m in few) m.show(fa)]);
        final rows = few.indexed.map((x) => {
              'from': x.$2.mine ? (store.settings.personal ? 'user' : 'seller') : (x.$2.fromName ?? (store.settings.personal ? 'them' : 'customer')),
              'text': said[x.$1].replaceAll('\n', ' '),
              'at': x.$2.at.toIso8601String().substring(0, 16),
            });
        return _Result(jsonEncode({store.settings.personal ? 'person' : 'customer': store.customer(c.customerId).show(fa), 'channel': c.channel.nameEn, 'messages': rows.toList()}));
      case 'open_chat':
        final name0 = (a['name'] ?? '').toString();
        final c = _find(name0);
        if (c == null) return _Result('{"error":"not found"}');
        // AS9 (22-12): not sure who → the seller picks («کدوم؟»), never a guess
        final close = _close(name0);
        if (close.length > 1 && close.first.$2 - close[1].$2 < 0.08 && close.first.$2 < 0.97) {
          final some = [for (final x in close.take(3)) x.$1];
          AssistantBrain.choose([for (final x in some) x.id], name0);
          return _Result('asked which one',
              reply: AsstReply(t('کدوم؟ بگو «اولی، دومی…» یا بزن روش', 'Which one? Say “first, second…” or tap it'), items: [
                for (final x in some)
                  AsstItem(title: store.customer(x.customerId).show(fa), subtitle: fa ? x.channel.nameFa : x.channel.nameEn, customer: store.customer(x.customerId), channel: x.channel, convId: x.id),
              ]));
        }
        return _Result('ok', reply: AsstReply(t('چت ${store.customer(c.customerId).show(fa)} رو باز کردم', 'Opened ${store.customer(c.customerId).show(fa)}’s chat'), openConv: c.id));
      case 'send_messages':
        final plan = <(Conversation, String, String)>[];
        for (final x in (a['messages'] as List? ?? const [])) {
          if (x is! Map) continue;
          final c = _find((x['name'] ?? '').toString());
          final text = (x['text'] ?? '').toString().trim();
          if (c == null || text.isEmpty || plan.any((p) => p.$1.id == c.id)) continue;
          plan.add((c, store.customer(c.customerId).show(fa), text));
          if (plan.length >= 20) break;
        }
        if (plan.isEmpty) return _Result('{"error":"no customers found"}');
        return _Result(
          'waiting for the seller',
          reply: AsstReply(
            t('این ${plan.length} پیام رو بفرستم؟', 'Send these ${plan.length} messages?'),
            confirm: AsstConfirm(
              title: t('${plan.length} پیام', '${plan.length} messages'),
              preview: plan.map((p) => '${p.$2}: ${p.$3}').join('\n\n'),
              recipients: [for (final p in plan) p.$2],
              convIds: [for (final p in plan) p.$1.id],
              yes: t('همه رو بفرست', 'Send all'),
              run: () async {
                for (final p in plan) {
                  store.send(p.$1, p.$3);
                }
                return t('${plan.length} پیام فرستاده شد ✓', '${plan.length} messages sent ✓');
              },
            ),
          ),
        );
      case 'send_same':
        final text = (a['text'] ?? '').toString().trim();
        if (text.isEmpty) return _Result('{"error":"empty text"}');
        var convs = switch (a['who']) {
          'unread' => store.sortedConversations.where((c) => c.isPrivate && !c.muted && !c.archived && c.unread > 0).toList(),
          'last_list' => AssistantBrain.lastList.map(store.conversation).whereType<Conversation>().toList(),
          _ => store.sortedConversations.where(store.needsYou).toList(),
        };
        if (convs.isEmpty) convs = AssistantBrain.lastList.map(store.conversation).whereType<Conversation>().toList();
        convs = convs.take(30).toList();
        if (convs.isEmpty) return _Result('{"error":"nobody in that group"}');
        final names = [for (final c in convs) store.customer(c.customerId).show(fa)];
        return _Result(
          'waiting for the seller',
          reply: AsstReply(
            t('اینو برای ${convs.length} نفر بفرستم؟', 'Send this to ${convs.length}?'),
            confirm: AsstConfirm(
              title: t('پیام به ${convs.length} نفر', 'Message to ${convs.length}'),
              preview: text,
              recipients: names,
              convIds: [for (final c in convs) c.id],
              yes: t('بفرست', 'Send'),
              run: () async {
                for (final c in convs) {
                  store.send(c, text);
                }
                return t('برای ${convs.length} نفر فرستاده شد ✓', 'Sent to ${convs.length} ✓');
              },
            ),
          ),
        );
      case 'remind':
        final rc = _find((a['name'] ?? '').toString());
        final mins = ((a['minutes'] as num?)?.toInt() ?? 0).clamp(1, 60 * 24 * 30);
        if (rc == null) return _Result('{"error":"customer not found"}');
        final at = DateTime.now().add(Duration(minutes: mins));
        store.remind(rc, at, (a['text'] ?? '').toString().trim());
        final who = store.customer(rc.customerId).show(fa);
        final when = mins < 60 ? t('${faDigits('$mins')} دقیقه‌ی دیگه', 'in $mins min') : (mins < 1440 ? t('ساعت ${faDigits(hhmm(at.hour * 60 + at.minute, false))}', 'at ${hhmm(at.hour * 60 + at.minute, false)}') : t('${faDigits('${(mins / 1440).round()}')} روز دیگه', 'in ${(mins / 1440).round()} days'));
        return _Result('reminder set', reply: AsstReply(t('باشه؛ $when یادت می‌ندازم به $who پیام بدی. خودم چیزی نمی‌فرستم.', 'OK — I’ll remind you $when to message $who. I won’t send anything myself.')));
      case 'press':
        final l = (a['label'] ?? '').toString().trim();
        if (l.isEmpty) return _Result('{"error":"no label"}');
        // AS9 (22-12): only what's really on screen — otherwise the model has to pick again from the list
        final hit = AsstScreen.best(l);
        if (hit == null || hit.$2 < 0.6) {
          return _Result(jsonEncode({'error': 'not on screen; choose exactly one of on_screen, or answer that it is not here', 'on_screen': AsstScreen.labels(max: 40, states: false).toList()}));
        }
        return _Result('pressing', reply: AsstReply('', press: l));
      case 'scroll':
        return _Result('scrolled', reply: AsstReply('', scroll: (a['dir'] ?? 'down').toString()));
      case 'back':
        return _Result('went back', reply: AsstReply('', back: true));
      case 'rewrite':
        return _Result('rewriting', reply: AsstReply('', rewrite: (a['how'] ?? 'better').toString()));
      case 'record_voice':
        final want = (a['channel'] ?? '').toString().toLowerCase();
        final name = (a['name'] ?? '').toString();
        final vc = want.isEmpty ? _find(name) : _findAll(name, [want]).firstOrNull;
        if (vc == null) return _Result('{"error":"customer not found"}');
        final who = store.customer(vc.customerId).show(fa);
        return _Result('recording started',
            reply: AsstReply(t('بگو، ضبط می‌کنم برای $who؛ ۲ ثانیه ساکت بمونی خودش می‌ره', 'Go ahead, recording for $who — 2 s of quiet sends it'), speech: '', voice: AsstVoice(vc.id)));
      case 'go_to':
        final w = (a['where'] ?? '').toString().toLowerCase();
        const chs = {'telegram': 'tg', 'instagram': 'ig', 'whatsapp': 'wa', 'bale': 'bl', 'eitaa': 'et', 'rubika': 'rb'};
        final where = chs.containsKey(w)
            ? 'chats:${chs[w]}'
            : const {'all', 'waiting', 'mine', 'unpaid'}.contains(w)
                ? 'chats:$w'
                : (const {'chats', 'orders', 'contacts', 'studio', 'settings'}.contains(w) ? w : null);
        if (where == null || store.settings.personal && const {'orders', 'chats:mine', 'chats:unpaid'}.contains(where)) return _Result('{"error":"unknown place"}');
        return _Result('ok', reply: AsstReply(t('باشه', 'OK'), goTo: where));
      case 'send_message':
        final text = _clean((a['text'] ?? '').toString());
        final name = (a['name'] ?? '').toString();
        final want = [for (final x in (a['channels'] as List? ?? const [])) x.toString().toLowerCase()];
        if (text.isEmpty) return _Result('{"error":"empty text"}');
        // one chat, or the same person on every messenger the seller named
        // a chat is open and you didn't name anyone in THIS sentence: it's for this chat
        final named = name.trim().isNotEmpty && AssistantBrain.soundsIn(name, _asked);
        final one = want.isEmpty ? ((chatId != null && !named) ? store.conversation(chatId!) : _find(name)) : null;
        final targets = want.isEmpty ? [if (one != null) one] : _findAll(name, want);
        if (targets.isEmpty) return _Result('{"error":"customer not found on those messengers"}');
        final missing = want.isEmpty || want.contains('all')
            ? const <String>[]
            : [for (final w in want) if (!targets.any((c) => _chName(c.channel) == w)) w];
        final who = store.customer(targets.first.customerId).show(fa);
        String label(Conversation c) => '$who · ${fa ? c.channel.nameFa : c.channel.nameEn}';
        return _Result(
          'waiting for the seller (one approval)',
          reply: AsstReply(
            missing.isEmpty
                ? t('بفرستم؟', 'Send it?')
                : t('بفرستم؟ (تو ${missing.join('، ')} چتی با $who پیدا نکردم)', 'Send it? (no chat with $who on ${missing.join(', ')})'),
            confirm: AsstConfirm(
              title: targets.length == 1 ? label(targets.first) : t('$who · ${faDigits('${targets.length}')} پیام‌رسان', '$who · ${targets.length} messengers'),
              preview: text,
              recipients: [for (final c in targets) label(c)],
              yes: t('بفرست', 'Send'),
              run: () async {
                final done = <String>[];
                JobMemory.sent(text);
                for (final c in targets) {
                  store.send(c, text);
                  done.add(fa ? c.channel.nameFa : c.channel.nameEn);
                }
                return t('فرستاده شد ✓ (${done.join('، ')})', 'Sent ✓ (${done.join(', ')})');
              },
            ),
          ),
        );
    }
    return _Result('{"error":"unknown tool"}');
  }

  /// Runs one of the assistant's own answers and hands the model its gist.
  _Result _fromBrain(String q) {
    final r = _brain.handle(q);
    final rows = r.items.take(12).map((i) => {'name': i.title, if (i.subtitle.isNotEmpty) 'detail': AiPrivacy.redact(i.subtitle), if (i.trailing != null) 'when': i.trailing});
    return _Result(jsonEncode({'answer': r.say, 'rows': rows.toList()}), items: r.items);
  }

  _Result _search(String q) {
    final words = AssistantBrain.norm(q).split(' ').where((w) => w.length > 1).toList();
    if (words.isEmpty) return _Result('{"rows":[]}');
    final since = DateTime.now().subtract(const Duration(days: 30));
    final hits = <AsstItem>[];
    final rows = <Map<String, String>>[];
    for (final c in store.conversations) {
      if (c.archived || !c.isPrivate) continue;
      for (final m in c.messages.reversed) {
        if (m.at.isBefore(since)) break;
        final x = AssistantBrain.norm(m.text);
        if (!words.every(x.contains)) continue;
        final cust = store.customer(c.customerId);
        hits.add(AsstItem(title: cust.show(fa), subtitle: m.text.replaceAll('\n', ' '), customer: cust, channel: c.channel, convId: c.id));
        rows.add({'name': cust.show(fa), 'from': m.mine ? (store.settings.personal ? 'user' : 'seller') : (store.settings.personal ? 'them' : 'customer'), 'text': AiPrivacy.redact(m.text.replaceAll('\n', ' ')), 'at': m.at.toIso8601String().substring(0, 16)});
        break;
      }
      if (hits.length >= 8) break;
    }
    return _Result(jsonEncode({'rows': rows}), items: hits);
  }

  /// The message as it should arrive: no «:» line, quotes or label the model left in front.
  static String _clean(String t) {
    var s = t.trim();
    // «براش بنویس …» / «بهش بگو: …» left in front of the message
    // (however it was heard: «راش بنویس»، «هش بگو»…)
    s = s.replaceFirst(RegExp(r'^(?:\S{1,6}\s+)?(?:بنویس|بنویسش|بگو|بفرست|تایپ کن|پیام بده)\s*(?:که|:)?\s+'), '');
    s = s.replaceFirst(RegExp(r'^[:：«»"“”\s]+'), '').replaceFirst(RegExp(r'[«»"“”\s]+$'), '');
    return s.trim();
  }

  static String _chName(Channel c) => switch (c) {
        Channel.tg => 'telegram',
        Channel.ig => 'instagram',
        Channel.wa => 'whatsapp',
        Channel.bl => 'bale',
        Channel.et => 'eitaa',
        Channel.rb => 'rubika',
      };

  /// The same person on each messenger asked for («all» = every one they're on).
  List<Conversation> _findAll(String name, List<String> want) {
    final first = _find(name);
    if (first == null) return const [];
    final me = store.customer(first.customerId);
    final all = want.contains('all') || want.contains('همه');
    final out = <Conversation>[];
    for (final c in store.sortedConversations) {
      if (!c.isPrivate || c.kind == 'saved') continue;
      if (!all && !want.contains(_chName(c.channel))) continue;
      if (out.any((x) => x.channel == c.channel)) continue;
      final cust = store.customer(c.customerId);
      final same = c.customerId == first.customerId ||
          AssistantBrain.like(cust.name, me.name) >= 0.85 ||
          AssistantBrain.like(cust.name, name) >= 0.75 ||
          (cust.handle != null && AssistantBrain.like(cust.handle!, name) >= 0.75);
      if (same) out.add(c);
    }
    return out;
  }

  /// The chat with someone by (fuzzy) name; empty name = the open chat.
  /// The chats a name could mean, best first (≥ 0.6).
  List<(Conversation, double)> _close(String name) {
    if (name.trim().isEmpty || AsstMemory.I.chatFor(AssistantBrain.norm(name)) != null) return const [];
    final out = <(Conversation, double)>[];
    for (final c in store.sortedConversations) {
      if (!c.isPrivate || c.kind == 'saved') continue;
      final cust = store.customer(c.customerId);
      if (cust.special != null) continue;
      final s = [
        for (final n in {cust.name, cust.nameEn, if (cust.handle != null) cust.handle!}) ...[
          AssistantBrain.like(n, name),
          AssistantBrain.sounds(n, name),
        ],
      ].reduce((a, b) => a > b ? a : b);
      if (s >= 0.6) out.add((c, s));
    }
    out.sort((a, b) => b.$2.compareTo(a.$2));
    return out;
  }

  Conversation? _find(String name) {
    if (name.trim().isEmpty) return chatId == null ? null : store.conversation(chatId!);
    final learnt = AsstMemory.I.chatFor(AssistantBrain.norm(name));
    if (learnt != null && store.conversation(learnt) != null) return store.conversation(learnt);
    Conversation? best;
    var score = 0.0;
    for (final c in store.conversations) {
      if (!c.isPrivate || c.kind == 'saved') continue;
      final cust = store.customer(c.customerId);
      if (cust.special != null) continue;
      final s = [
        AssistantBrain.like(cust.name, name),
        AssistantBrain.like(cust.nameEn, name),
        if (cust.handle != null) AssistantBrain.like(cust.handle!, name),
        AssistantBrain.sounds(cust.name, name),
        if (cust.handle != null) AssistantBrain.sounds(cust.handle!, name),
      ].reduce((a, b) => a > b ? a : b);
      if (s > score || (s == score && best != null && c.lastAt.isAfter(best.lastAt))) {
        score = s;
        best = c;
      }
    }
    return score >= 0.6 ? best : null;
  }
}

class _Result {
  _Result(this.result, {this.items = const [], this.reply});

  final String result;
  final List<AsstItem> items;
  final AsstReply? reply;
}
