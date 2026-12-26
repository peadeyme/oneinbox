/// What happened in a Telegram chat, said the way it is («سارا، علی رو اضافه کرد»), in both
/// languages. Null = nothing to show for it. No Telegram library here, so it's tested on its own.
({String fa, String en})? tgNote(Map content, {required String who, required bool me, required String Function(int userId) user, int fromUser = 0, bool channel = false}) {
  final a = me ? 'شما' : who, e = me ? 'You' : who;
  // «سارا … کرد» / «شما … کردید»
  ({String fa, String en}) did(String fa, String en, {String verb = 'کرد'}) => (
        fa: '$a $fa ${me ? const {'کرد': 'کردید', 'شد': 'شدید', 'رفت': 'رفتید', 'پیوست': 'پیوستید', 'برداشت': 'برداشتید', 'ساخت': 'ساختید', 'بست': 'بستید'}[verb]! : verb}'.replaceAll('  ', ' '),
        en: '$e $en',
      );
  List<int> ids(Object? l) => [for (final x in (l is List ? l : const [])) if (x is num) x.toInt()];
  final place = channel ? 'کانال' : 'گروه', placeEn = channel ? 'channel' : 'group';
  final title = content['title']?.toString() ?? '';
  switch (content['@type']) {
    case 'messageChatAddMembers':
      final l = ids(content['member_user_ids']);
      // came in by themselves
      if (l.isEmpty || (l.length == 1 && l.first == fromUser)) return did('به $place', 'joined the $placeEn', verb: 'پیوست');
      return did('${l.map(user).join('، ')} رو اضافه', 'added ${l.map(user).join(', ')}');
    case 'messageChatJoinByLink':
      return did('با لینک دعوت به $place', 'joined by invite link', verb: 'پیوست');
    case 'messageChatJoinByRequest':
      return did('به $place', 'was accepted to the $placeEn', verb: 'پیوست');
    case 'messageChatDeleteMember':
      final x = (content['user_id'] as num?)?.toInt() ?? 0;
      return x == fromUser || x == 0 ? did('از $place', 'left the $placeEn', verb: 'رفت') : did('${user(x)} رو حذف', 'removed ${user(x)}');
    case 'messageBasicGroupChatCreate':
    case 'messageSupergroupChatCreate':
      return channel ? (fa: 'کانال ساخته شد', en: 'Channel created') : did('گروه «$title» رو', 'created the group “$title”', verb: 'ساخت');
    case 'messageChatChangeTitle':
      return channel ? (fa: 'اسم کانال شد «$title»', en: 'Channel name changed to “$title”') : did('اسم گروه رو به «$title» عوض', 'changed the group name to “$title”');
    case 'messageChatChangePhoto':
      return channel ? (fa: 'عکس کانال عوض شد', en: 'Channel photo changed') : did('عکس گروه رو عوض', 'changed the group photo');
    case 'messageChatDeletePhoto':
      return channel ? (fa: 'عکس کانال برداشته شد', en: 'Channel photo removed') : did('عکس گروه رو', 'removed the group photo', verb: 'برداشت');
    case 'messagePinMessage':
      return did('یه پیام رو پین', 'pinned a message');
    case 'messageVideoChatStarted':
      return channel ? (fa: 'پخش زنده شروع شد', en: 'Live stream started') : did('تماس گروهی رو شروع', 'started a video chat');
    case 'messageVideoChatEnded':
      return (fa: channel ? 'پخش زنده تموم شد' : 'تماس گروهی تموم شد', en: channel ? 'Live stream ended' : 'Video chat ended');
    case 'messageVideoChatScheduled':
      return (fa: channel ? 'پخش زنده زمان‌بندی شد' : 'تماس گروهی زمان‌بندی شد', en: channel ? 'Live stream scheduled' : 'Video chat scheduled');
    case 'messageInviteVideoChatParticipants':
      final l = ids(content['user_ids']).map(user);
      return did('${l.join('، ')} رو به تماس گروهی دعوت', 'invited ${l.join(', ')} to the video chat');
    case 'messageForumTopicCreated':
      return did('موضوع «${content['name'] ?? ''}» رو', 'created the topic “${content['name'] ?? ''}”', verb: 'ساخت');
    case 'messageForumTopicEdited':
      final n = content['name']?.toString() ?? '';
      return n.isEmpty ? did('آیکون موضوع رو عوض', 'changed the topic icon') : did('اسم موضوع رو به «$n» عوض', 'renamed the topic to “$n”');
    case 'messageForumTopicIsClosedToggled':
      return content['is_closed'] == true ? did('موضوع رو', 'closed the topic', verb: 'بست') : did('موضوع رو باز', 'reopened the topic');
    case 'messageChatSetMessageAutoDeleteTime':
      return ((content['message_auto_delete_time'] as num?) ?? 0) == 0 ? did('حذف خودکار پیام‌ها رو خاموش', 'turned off auto-delete') : did('حذف خودکار پیام‌ها رو روشن', 'turned on auto-delete');
    case 'messageChatSetTheme':
      return did('پوسته‌ی چت رو عوض', 'changed the chat theme');
    case 'messageChatSetBackground':
      return did('پس‌زمینه‌ی چت رو عوض', 'changed the chat wallpaper');
    case 'messageScreenshotTaken':
      return (fa: me ? 'شما اسکرین‌شات گرفتید' : '$a اسکرین‌شات گرفت', en: '$e took a screenshot');
    case 'messageChatUpgradeTo':
    case 'messageChatUpgradeFrom':
      return (fa: 'گروه به سوپرگروه تبدیل شد', en: 'The group became a supergroup');
    case 'messageContactRegistered':
      return did('به تلگرام', 'joined Telegram', verb: 'پیوست');
    case 'messageCustomServiceAction':
      final t = content['text']?.toString() ?? '';
      return t.isEmpty ? null : (fa: t, en: t);
  }
  return null;
}
