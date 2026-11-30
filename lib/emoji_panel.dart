import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// The emoji panel under the message box on a computer (like Telegram Desktop):
/// category tabs, recently used first.
class EmojiPanel extends StatefulWidget {
  const EmojiPanel({super.key, required this.onPick});

  final ValueChanged<String> onPick;

  static const _kRecent = 'emoji.recent';

  static const cats = <(IconData, String)>[
    (Icons.access_time_rounded, ''),
    (Icons.emoji_emotions_outlined,
        '😀 😃 😄 😁 😆 😅 😂 🤣 🥲 ☺️ 😊 😇 🙂 🙃 😉 😌 😍 🥰 😘 😗 😙 😚 😋 😛 😝 😜 🤪 🤨 🧐 🤓 😎 🥸 🤩 🥳 😏 😒 😞 😔 😟 😕 🙁 ☹️ 😣 😖 😫 😩 🥺 😢 😭 😤 😠 😡 🤬 🤯 😳 🥵 🥶 😱 😨 😰 😥 😓 🤗 🤔 🫣 🤭 🫢 🤫 🤥 😶 😐 😑 😬 🙄 😯 😦 😧 😮 😲 🥱 😴 🤤 😪 😵 🤐 🥴 🤢 🤮 🤧 😷 🤒 🤕 🤑 🤠 😈 👿 👻 💀 🤡 💩 👽 🤖 🎃 😺 😸 😹 😻 😼 😽 🙀 😿 😾'),
    (Icons.back_hand_outlined,
        '👋 🤚 🖐 ✋ 🖖 👌 🤌 🤏 ✌️ 🤞 🫰 🤟 🤘 🤙 👈 👉 👆 👇 ☝️ 👍 👎 ✊ 👊 🤛 🤜 👏 🙌 🫶 👐 🤲 🤝 🙏 ✍️ 💅 💪 🦾 👀 👁 👄 💋 🫦 🧠 👶 👧 🧒 👦 👩 🧑 👨 👱‍♀️ 👱 🧔 👵 🧓 👴 👮 💂 👷 🤴 👸 👳 🧕 🤵 👰 🤰 🤱 👼 🎅 🤶 🙇 💁 🙅 🙆 🙋 🤦 🤷 💆 💇 🚶 🏃 💃 🕺 👯 🧘 🛀 🛌 👫 👭 👬 💏 💑 👪'),
    (Icons.favorite_border_rounded,
        '❤️ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 💔 ❤️‍🔥 ❤️‍🩹 ❣️ 💕 💞 💓 💗 💖 💘 💝 💟 ☮️ ✝️ ☪️ 🕉 ☸️ ✡️ 🔯 ☯️ ☦️ 🛐 ⛎ ♈ ♉ ♊ ♋ ♌ ♍ ♎ ♏ ♐ ♑ ♒ ♓ 🆔 ⚛️ ✅ ☑️ ✔️ ❌ ❎ ➕ ➖ ➗ ✖️ ♾ ‼️ ⁉️ ❓ ❔ ❕ ❗ 〰️ 💱 💲 ⚕️ ♻️ ⚜️ 🔱 📛 🔰 ⭕ 🟢 🔵 🟣 🟡 🟠 🔴 ⚫ ⚪ 🟤 🔶 🔷 🔸 🔹 🔺 🔻 💠 🔘 🔳 🔲 🏁 🚩 🎌 🏴 🏳️'),
    (Icons.pets_rounded,
        '🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐻‍❄️ 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🙈 🙉 🙊 🐒 🐔 🐧 🐦 🐤 🦆 🦅 🦉 🦇 🐺 🐗 🐴 🦄 🐝 🪱 🐛 🦋 🐌 🐞 🐜 🐢 🐍 🦎 🐙 🦑 🦀 🐡 🐠 🐟 🐬 🐳 🐋 🦈 🐊 🐅 🐆 🦓 🦍 🐘 🦒 🐫 🐪 🐃 🐂 🐄 🐎 🐖 🐏 🐑 🐐 🦌 🐕 🐈 🐓 🦃 🦚 🦜 🕊 🐇 🌵 🎄 🌲 🌳 🌴 🌱 🌿 ☘️ 🍀 🎍 🍃 🍂 🍁 🍄 🌾 💐 🌷 🌹 🥀 🌺 🌸 🌼 🌻 🌞 🌝 🌛 🌚 🌙 🌎 🪐 💫 ⭐ 🌟 ✨ ⚡ 🔥 💥 ☀️ 🌤 ⛅ 🌥 ☁️ 🌧 ⛈ 🌩 ❄️ ☃️ ⛄ 🌬 💨 💧 💦 ☔ 🌊 🌈'),
    (Icons.restaurant_rounded,
        '🍏 🍎 🍐 🍊 🍋 🍌 🍉 🍇 🍓 🫐 🍈 🍒 🍑 🥭 🍍 🥥 🥝 🍅 🍆 🥑 🥦 🥬 🥒 🌶 🫑 🌽 🥕 🧄 🧅 🥔 🍠 🥐 🥯 🍞 🥖 🥨 🧀 🥚 🍳 🧈 🥞 🧇 🥓 🥩 🍗 🍖 🌭 🍔 🍟 🍕 🥪 🥙 🧆 🌮 🌯 🥗 🥘 🍝 🍜 🍲 🍛 🍣 🍱 🥟 🍤 🍙 🍚 🍘 🍥 🥠 🍢 🍡 🍧 🍨 🍦 🥧 🧁 🍰 🎂 🍮 🍭 🍬 🍫 🍿 🍩 🍪 🌰 🥜 🍯 🥛 ☕ 🫖 🍵 🧃 🥤 🧋 🍶 🍺 🍻 🥂 🍷 🥃 🍸 🍹 🧉 🧊 🥄 🍴 🍽'),
    (Icons.sports_soccer_rounded,
        '⚽ 🏀 🏈 ⚾ 🥎 🎾 🏐 🏉 🥏 🎱 🏓 🏸 🏒 🥅 ⛳ 🏹 🎣 🥊 🥋 🎽 🛹 ⛸ 🎿 🏂 🏋️ 🤸 ⛹️ 🤺 🏌️ 🏇 🧘 🏄 🏊 🚴 🏆 🥇 🥈 🥉 🏅 🎖 🎗 🎫 🎟 🎪 🎭 🎨 🎬 🎤 🎧 🎼 🎹 🥁 🎷 🎺 🎸 🪕 🎻 🎲 ♟ 🎯 🎳 🎮 🎰 🧩 🚗 🚕 🚙 🚌 🏎 🚓 🚑 🚒 🚚 🚛 🚜 🛵 🏍 🚲 🛴 🚨 🚔 🚍 🚘 🚖 ✈️ 🛫 🛬 🚀 🛸 🚁 ⛵ 🚤 🛳 🚢 ⚓ ⛽ 🚧 🚦 🗺 🗿 🗽 🗼 🏰 🏯 🏟 🎡 🎢 🎠 ⛲ 🏖 🏝 🏜 🌋 ⛰ 🏔 🏕 🏠 🏡 🏘 🏢 🏬 🏣 🏥 🏦 🏨 🏪 🏫 🏩 💒 🕌 🕍 ⛪ 🕋'),
    (Icons.lightbulb_outline_rounded,
        '⌚ 📱 💻 ⌨️ 🖥 🖨 🖱 💽 💾 💿 📀 📷 📸 📹 🎥 📞 ☎️ 📟 📠 📺 📻 🎙 ⏱ ⏰ ⌛ ⏳ 📡 🔋 🔌 💡 🔦 🕯 🧯 💸 💵 💴 💶 💷 🪙 💰 💳 💎 ⚖️ 🧰 🔧 🔨 🛠 ⛏ 🔩 ⚙️ 🧱 ⛓ 🧲 🔫 💣 🧨 🔪 🗡 ⚔️ 🛡 🔮 📿 🧿 💈 ⚗️ 🔭 🔬 💊 💉 🩸 🧬 🦠 🧫 🧪 🌡 🧹 🧺 🧻 🚽 🚿 🛁 🧼 🪥 🧽 🧴 🛎 🔑 🗝 🚪 🪑 🛋 🛏 🧸 🖼 🛍 🛒 🎁 🎈 🎏 🎀 🪄 🎊 🎉 🎎 🏮 🎐 🧧 ✉️ 📩 📨 📧 💌 📥 📤 📦 🏷 📪 📫 📬 📭 📮 📯 📜 📃 📄 📑 🧾 📊 📈 📉 🗒 🗓 📆 📅 🗑 📇 🗃 🗳 🗄 📋 📁 📂 🗂 🗞 📰 📓 📔 📒 📕 📗 📘 📙 📚 📖 🔖 🧷 🔗 📎 🖇 📐 📏 🧮 📌 📍 ✂️ 🖊 🖋 ✒️ 🖌 🖍 📝 ✏️ 🔍 🔎 🔏 🔐 🔒 🔓'),
  ];

  @override
  State<EmojiPanel> createState() => _EmojiPanelState();
}

class _EmojiPanelState extends State<EmojiPanel> {
  int _cat = 1;
  List<String> _recent = [];

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      final r = p.getStringList(EmojiPanel._kRecent) ?? const [];
      if (!mounted) return;
      setState(() {
        _recent = r;
        if (r.isNotEmpty) _cat = 0;
      });
    });
  }

  void _pick(String e) {
    widget.onPick(e);
    final r = [e, ..._recent.where((x) => x != e)].take(32).toList();
    setState(() => _recent = r);
    SharedPreferences.getInstance().then((p) => p.setStringList(EmojiPanel._kRecent, r));
  }

  @override
  Widget build(BuildContext context) {
    final list = _cat == 0 ? _recent : EmojiPanel.cats[_cat].$2.split(' ').where((e) => e.isNotEmpty).toList();
    return Container(
      height: 290,
      margin: const EdgeInsets.fromLTRB(10, 0, 10, 4),
      decoration: squircle(color: C.card, radius: 18, shadows: const [BoxShadow(color: Color(0x22000000), blurRadius: 18, offset: Offset(0, 6))]),
      child: Column(children: [
        Expanded(
          child: list.isEmpty
              ? Center(child: AutoText(context.tr('هنوز ایموجی‌ای استفاده نکردی', 'No recent emoji yet'), style: TextStyle(color: C.sub, fontSize: 13)))
              : GridView.builder(
                  padding: const EdgeInsets.all(8),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 40, mainAxisSpacing: 2, crossAxisSpacing: 2),
                  itemCount: list.length,
                  itemBuilder: (_, i) => Tap(
                    scale: 0.85,
                    haptic: false,
                    onTap: () => _pick(list[i]),
                    child: Center(child: Text(list[i], style: const TextStyle(fontSize: 24))),
                  ),
                ),
        ),
        Container(height: 1, color: C.line),
        SizedBox(
          height: 42,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (var i = 0; i < EmojiPanel.cats.length; i++)
              Tap(
                haptic: false,
                onTap: () => setState(() => _cat = i),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(EmojiPanel.cats[i].$1, size: 20, color: _cat == i ? C.accent : C.sub),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}
