import 'package:flutter/material.dart';

enum Channel {
  ig('ig', 'IG', Color(0xFFC1356B), 'اینستاگرام', 'Instagram'),
  wa('wa', 'WA', Color(0xFF177A44), 'واتساپ', 'WhatsApp'),
  tg('tg', 'TG', Color(0xFF2271C3), 'تلگرام', 'Telegram');

  const Channel(this.id, this.letter, this.color, this.nameFa, this.nameEn);
  final String id;
  final String letter;
  final Color color;
  final String nameFa;
  final String nameEn;
}

enum ChatStatus { waiting, bot, done }

class Chat {
  const Chat({
    required this.id,
    required this.channel,
    required this.nameFa,
    required this.nameEn,
    required this.firstFa,
    required this.firstEn,
    required this.previewFa,
    required this.previewEn,
    required this.timeFa,
    required this.timeEn,
    required this.status,
    this.unread = 0,
    required this.tint,
    required this.ink,
  });

  final String id;
  final Channel channel;
  final String nameFa, nameEn, firstFa, firstEn, previewFa, previewEn, timeFa, timeEn;
  final ChatStatus status;
  final int unread;
  final Color tint, ink;
}

const demoChats = <Chat>[
  Chat(id: 'c1', channel: Channel.ig, nameFa: 'کوثر احمدی', nameEn: 'Kowsar Ahmadi', firstFa: 'کوثر', firstEn: 'Kowsar',
      previewFa: 'سایز ۴۲ مشکی موجوده؟', previewEn: 'Do you have size 42 in black?', timeFa: '۲ دقیقه', timeEn: '2m',
      status: ChatStatus.waiting, unread: 2, tint: Color(0xFFFCE7EF), ink: Color(0xFF8E1F4A)),
  Chat(id: 'c2', channel: Channel.wa, nameFa: 'سبحان محسنی', nameEn: 'Sobhan Mohseni', firstFa: 'سبحان', firstEn: 'Sobhan',
      previewFa: 'لینک پرداخت براتون ارسال شد', previewEn: 'Payment link sent', timeFa: '۵ دقیقه', timeEn: '5m',
      status: ChatStatus.bot, tint: Color(0xFFE2F4EA), ink: Color(0xFF145C33)),
  Chat(id: 'c3', channel: Channel.tg, nameFa: 'نیلوفر سلیمی', nameEn: 'Niloofar Salimi', firstFa: 'نیلوفر', firstEn: 'Niloofar',
      previewFa: 'رنگ کرم هم دارید؟', previewEn: 'Do you have it in cream?', timeFa: '۱۱ دقیقه', timeEn: '11m',
      status: ChatStatus.bot, unread: 1, tint: Color(0xFFE3EEFA), ink: Color(0xFF1A5794)),
  Chat(id: 'c4', channel: Channel.ig, nameFa: 'پدرام قزلباش', nameEn: 'Pedram Ghezelbash', firstFa: 'پدرام', firstEn: 'Pedram',
      previewFa: 'قیمت عمده رو بفرستید لطفاً', previewEn: 'Please send wholesale prices', timeFa: '۲۰ دقیقه', timeEn: '20m',
      status: ChatStatus.waiting, tint: Color(0xFFF1ECFD), ink: Color(0xFF4A2FB0)),
  Chat(id: 'c5', channel: Channel.wa, nameFa: 'سپهر نعمتی', nameEn: 'Sepehr Nemati', firstFa: 'سپهر', firstEn: 'Sepehr',
      previewFa: 'پیام صوتی · ۰:۲۴', previewEn: 'Voice message · 0:24', timeFa: '۳۵ دقیقه', timeEn: '35m',
      status: ChatStatus.bot, tint: Color(0xFFFFF1D6), ink: Color(0xFF7A4800)),
  Chat(id: 'c6', channel: Channel.tg, nameFa: 'مهدی قنبری', nameEn: 'Mahdi Ghanbari', firstFa: 'مهدی', firstEn: 'Mahdi',
      previewFa: 'فاکتور رو بفرستید لطفاً', previewEn: 'Could you send the invoice?', timeFa: '۱ ساعت', timeEn: '1h',
      status: ChatStatus.waiting, unread: 1, tint: Color(0xFFEAEAF0), ink: Color(0xFF3A3A44)),
  Chat(id: 'c7', channel: Channel.ig, nameFa: 'نیما بشیری', nameEn: 'Nima Bashiri', firstFa: 'نیما', firstEn: 'Nima',
      previewFa: 'ممنون، رسید دستم', previewEn: 'Thanks, got it', timeFa: '۳ ساعت', timeEn: '3h',
      status: ChatStatus.done, tint: Color(0xFFE6F3F7), ink: Color(0xFF155E6E)),
];
