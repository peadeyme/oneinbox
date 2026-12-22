import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'widgets.dart';

/// Telegram-style settings building blocks.
class SettingsPage extends StatelessWidget {
  SettingsPage({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: C.settingsBg,
      body: SafeArea(
        bottom: false,
        child: Column(children: [
          BackHeader(title: title),
          Expanded(
            child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 40), children: children),
          ),
        ]),
      ),
    );
  }
}

class SGroup extends StatelessWidget {
  SGroup({super.key, required this.children, this.header, this.footer});

  final List<Widget> children;
  final String? header;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (header != null)
          Padding(
            padding: EdgeInsetsDirectional.only(start: 14, bottom: 7),
            child: AutoText(header!, style: TextStyle(fontSize: 13, color: C.sub, fontWeight: FontWeight.w500)),
          ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: squircle(color: C.card, radius: 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < children.length; i++) ...[
              children[i],
              if (i < children.length - 1)
                Padding(
                  padding: EdgeInsetsDirectional.only(start: 58),
                  child: Divider(height: 0.5, thickness: 0.5, color: C.line2),
                ),
            ],
          ]),
        ),
        if (footer != null)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(14, 7, 14, 0),
            child: AutoText(footer!, style: TextStyle(fontSize: 13, color: C.sub, height: 1.5)),
          ),
      ]),
    );
  }
}

/// One settings row with a colored square icon, like iOS / Telegram.
class STile extends StatefulWidget {
  STile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.value,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.destructive = false,
    this.leading,
  });

  /// In place of the coloured icon (e.g. a chat's photo).
  final Widget? leading;

  final IconData icon;
  final Color color;
  final String title;
  final String? value;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;

  @override
  State<STile> createState() => _STileState();
}

class _STileState extends State<STile> {
  bool _down = false;
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return MouseRegion(
      cursor: w.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: w.onTap == null ? null : (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: w.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: w.onTap == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              w.onTap!();
            },
      child: AnimatedContainer(
        duration: Duration(milliseconds: 120),
        color: _down ? C.pressed : (_hover ? Color.lerp(Colors.transparent, C.pressed, 0.55) : Colors.transparent),
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(children: [
          w.leading ??
              Container(
                width: 30,
                height: 30,
                decoration: squircle(color: w.color, radius: 9),
                child: Icon(w.icon, size: 18, color: Colors.white),
              ),
          SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AutoText(w.title, style: TextStyle(fontSize: 16, color: w.destructive ? C.red : C.ink)),
              if (w.subtitle != null)
                Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: AutoText(w.subtitle!, style: TextStyle(fontSize: 13, color: C.sub, height: 1.4)),
                ),
            ]),
          ),
          if (w.value != null)
            Padding(
              padding: EdgeInsetsDirectional.only(start: 8),
              child: AutoText(w.value!, style: TextStyle(fontSize: 15, color: C.sub)),
            ),
          if (w.trailing != null) w.trailing!,
          if (w.trailing == null && w.onTap != null) ...[
            SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: C.sub3, size: 22),
          ],
        ]),
      ),
    ),
    );
  }
}

/// A row with a switch.
class SSwitch extends StatelessWidget {
  SSwitch({super.key, required this.icon, required this.color, required this.title, required this.value, required this.onChanged, this.subtitle});

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => STile(
        icon: icon,
        color: color,
        title: title,
        subtitle: subtitle,
        onTap: () => onChanged(!value),
        trailing: OiSwitch(value: value),
      );
}

/// A text field row inside a group.
class SField extends StatelessWidget {
  SField({super.key, required this.label, required this.initial, required this.onChanged, this.ltr = false, this.lines = 1, this.formatters, this.keyboard});

  final String label;
  final String initial;
  final ValueChanged<String> onChanged;
  final bool ltr;
  final int lines;
  final List<TextInputFormatter>? formatters;
  final TextInputType? keyboard;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Directionality(textDirection: fieldDir(), child: TextFormField(
          textAlign: ltr && fieldDir() == TextDirection.rtl ? TextAlign.right : TextAlign.start,
          initialValue: initial,
          minLines: lines,
          maxLines: lines + 3,
          keyboardType: keyboard,
          inputFormatters: formatters,
          textDirection: ltr ? TextDirection.ltr : fieldDir(),
          onChanged: onChanged,
          style: TextStyle(fontSize: 16, color: C.ink, height: 1.5),
          decoration: InputDecoration(labelText: label, labelStyle: TextStyle(color: C.sub), border: InputBorder.none),
        )),
      );
}

void pushPage(BuildContext context, Widget page) => Navigator.of(context).push(CupertinoPageRoute(builder: (_) => page));
