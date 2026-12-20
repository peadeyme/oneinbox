import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// C42 (20-12): the bottom bar's filled icons, Telegram-like — a solid shape with its inner
/// mark cut out (the bar shows through it).
///   contacts — Solar «user-circle-bold» (480 Design, CC BY 4.0)
///   chats    — Griddy «chat-circle-dots-filled» (Zuzana Benova, MIT)
///   studio   — Iconoven «assistant-orb» made solid (Appic Marketing, MIT)
class TabIcons {
  static const contacts =
      '<svg viewBox="0 0 24 24"><path fill="#000" fill-rule="evenodd" d="M22 12C22 17.5228 17.5228 22 12 22C6.47715 22 2 17.5228 2 12C2 6.47715 6.47715 2 12 2C17.5228 2 22 6.47715 22 12ZM15 9C15 10.6569 13.6569 12 12 12C10.3431 12 9 10.6569 9 9C9 7.34315 10.3431 6 12 6C13.6569 6 15 7.34315 15 9ZM12 20.5C13.784 20.5 15.4397 19.9504 16.8069 19.0112C17.4108 18.5964 17.6688 17.8062 17.3178 17.1632C16.59 15.8303 15.0902 15 11.9999 15C8.90969 15 7.40997 15.8302 6.68214 17.1632C6.33105 17.8062 6.5891 18.5963 7.19296 19.0111C8.56018 19.9503 10.2159 20.5 12 20.5Z" clip-rule="evenodd"/></svg>';
  static const chats =
      '<svg viewBox="0 0 24 24"><path fill="#000" d="M12 2c5.524 0 10 4.476 10 10s-4.476 10-10 10c-1.77 0-3.423-.47-4.861-1.274l-3.29.98a1.25 1.25 0 0 1-1.554-1.556l.978-3.289A9.9 9.9 0 0 1 2 12C2 6.476 6.476 2 12 2m-4.5 8.5a1.5 1.5 0 1 0 0 3a1.5 1.5 0 0 0 0-3m4.5 0a1.5 1.5 0 1 0 0 3a1.5 1.5 0 0 0 0-3m4.5 0a1.5 1.5 0 1 0 0 3a1.5 1.5 0 0 0 0-3"/></svg>';
  static const studio =
      '<svg viewBox="0 0 24 24"><path fill="#000" fill-rule="evenodd" d="M12 1.75a10.25 10.25 0 1 0 0 20.5a10.25 10.25 0 1 0 0-20.5ZM12 6.4q.66 4.94 5.6 5.6q-4.94.66-5.6 5.6q-.66-4.94-5.6-5.6q4.94-.66 5.6-5.6Z"/></svg>';

  static Widget svg(String s, Color color, double size) => SvgPicture.string(s,
      width: size, height: size, colorFilter: ColorFilter.mode(color, BlendMode.srcIn));
}

/// The settings tab: the shop's own photo; with none, the first letter of its name in a circle.
/// Selected = a thin accent ring around it.
class ShopTabAvatar extends StatelessWidget {
  const ShopTabAvatar({super.key, required this.photo, required this.name, required this.selected, required this.accent, this.size = 26});

  final String photo;
  final String name;
  final bool selected;
  final Color accent;
  final double size;

  static const _tones = [Color(0xFF5A4BDB), Color(0xFF2F9E7A), Color(0xFFE0733A), Color(0xFF3B82C4), Color(0xFFC2457A), Color(0xFF8A5A3C)];

  @override
  Widget build(BuildContext context) {
    final t = name.trim();
    final letter = t.isEmpty ? '؟' : String.fromCharCode(t.runes.first).toUpperCase();
    final tone = _tones[t.isEmpty ? 0 : t.runes.first % _tones.length];
    final f = photo.isEmpty ? null : File(photo);
    final hasPhoto = f != null && f.existsSync();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: size,
      height: size,
      padding: EdgeInsets.all(selected ? 1.6 : 0),
      decoration: BoxDecoration(shape: BoxShape.circle, border: selected ? Border.all(color: accent, width: 1.8) : null),
      child: ClipOval(
        child: hasPhoto
            ? Image.file(f, fit: BoxFit.cover, cacheWidth: 96, errorBuilder: (_, __, ___) => _letter(letter, tone))
            : _letter(letter, tone),
      ),
    );
  }

  Widget _letter(String l, Color tone) => DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [tone, Color.lerp(tone, Colors.black, .25)!])),
        child: Center(child: Text(l, style: TextStyle(color: Colors.white, fontSize: size * .46, fontWeight: FontWeight.w800, height: 1))),
      );
}
