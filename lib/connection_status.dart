import 'dart:async';

import 'package:flutter/material.dart';

import 'app_state.dart';
import 'channels/bots.dart';
import 'channels/telegram.dart';
import 'data.dart';
import 'theme.dart';
import 'widgets.dart';

/// How a channel's connection is doing, worst last.
enum Net {
  /// Not connected at all (nothing to show).
  off,
  ok,
  updating,
  connecting,
  proxy,
  offline,
}

extension NetX on Net {
  /// Higher = worse. Used to pick the state shown on the logo.
  int get rank => switch (this) {
        Net.off => 0,
        Net.ok => 1,
        Net.updating => 2,
        Net.connecting => 3,
        Net.proxy => 3,
        Net.offline => 4,
      };

  Color get color => switch (this) {
        Net.ok => const Color(0xFF2FBF71),
        Net.updating || Net.connecting || Net.proxy => const Color(0xFFF2B33D),
        Net.offline => const Color(0xFFE5484D),
        Net.off => Colors.transparent,
      };

  bool get busy => this == Net.updating || this == Net.connecting || this == Net.proxy;

  String label(bool fa) => switch (this) {
        Net.updating => fa ? 'در حال بروزرسانی' : 'Updating',
        Net.connecting => fa ? 'در حال اتصال' : 'Connecting',
        Net.proxy => fa ? 'اتصال به پروکسی' : 'Connecting to proxy',
        Net.offline => fa ? 'در انتظار شبکه' : 'Waiting for network',
        _ => '',
      };
}

class ConnStatus {
  /// Live channels Inzo can report on (Instagram / WhatsApp join once real).
  static const channels = [Channel.tg, Channel.bl, Channel.rb];

  static Net of(AppState store, Channel ch) {
    if (ch == Channel.tg) {
      if (!store.settings.tgConnected) return Net.off;
      final svc = TelegramService.I;
      if (svc.step == TgStep.error) return Net.offline;
      if (svc.step != TgStep.ready) return Net.connecting;
      final net = switch (svc.conn) {
        'ready' => Net.ok,
        'updating' => Net.updating,
        'connectingToProxy' => Net.proxy,
        'waitingForNetwork' => Net.offline,
        _ => Net.connecting,
      };
      final a = store.hub.adapterFor(Channel.tg);
      if (net == Net.ok && a is TelegramAdapter && a.syncing) return Net.updating;
      return net;
    }
    if (ch == Channel.bl || ch == Channel.rb) {
      if ((store.settings.botTokens[ch.id] ?? '').isEmpty) return Net.off;
      final a = store.hub.adapterFor(ch);
      if (a is! BotAdapter) return Net.connecting;
      if (!a.isLive) return a.lastError == 'TOKEN' ? Net.offline : Net.connecting;
      return a.lastError == null ? Net.ok : Net.connecting;
    }
    return Net.off;
  }

  /// The worst state among connected channels (shown on the logo).
  static Net overall(AppState store) {
    var worst = Net.off;
    for (final ch in channels) {
      final n = of(store, ch);
      if (n.rank > worst.rank) worst = n;
    }
    return worst;
  }

  /// Something to listen to for redraws: the app state and Telegram's own state.
  static Listenable listenable(AppState store) => Listenable.merge([store, TelegramService.I]);
}

/// Small status dot. Green shows for ~2 s after (re)connecting, then fades away;
/// yellow pulses while connecting or updating; red stays.
class StatusDot extends StatefulWidget {
  const StatusDot({super.key, required this.net, this.size = 9, this.ring});

  final Net net;
  final double size;

  /// Outline in the background colour so the dot reads on top of the logo.
  final Color? ring;

  @override
  State<StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<StatusDot> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _flashOk = false;
  Timer? _okTimer;
  Net? _last;

  @override
  void initState() {
    super.initState();
    _sync(initial: true);
  }

  @override
  void didUpdateWidget(StatusDot old) {
    super.didUpdateWidget(old);
    if (old.net != widget.net) _sync();
  }

  void _sync({bool initial = false}) {
    final n = widget.net;
    if (n.busy && !Motion.reduced) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
    // Back to normal after a problem: a short green "all good".
    if (n == Net.ok && !initial && _last != null && _last != Net.ok && _last != Net.off) {
      _flashOk = true;
      _okTimer?.cancel();
      _okTimer = Timer(const Duration(milliseconds: 2200), () {
        if (mounted) setState(() => _flashOk = false);
      });
    } else if (n != Net.ok) {
      _flashOk = false;
      _okTimer?.cancel();
    }
    _last = n;
  }

  @override
  void dispose() {
    _okTimer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.net;
    final visible = n == Net.ok ? _flashOk : n != Net.off;
    final color = n == Net.off ? Net.ok.color : n.color;
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: Motion.d(visible ? 180 : 600),
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: visible ? 1 : 0.4,
        duration: Motion.d(visible ? 320 : 500),
        curve: visible ? Curves.easeOutBack : Curves.easeIn,
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, __) {
            final t = Curves.easeInOut.transform(_pulse.value);
            return SizedBox(
              width: widget.size * 2.2,
              height: widget.size * 2.2,
              child: Stack(alignment: Alignment.center, children: [
                // soft halo while busy
                if (n.busy)
                  Container(
                    width: widget.size * (1.2 + 1.0 * t),
                    height: widget.size * (1.2 + 1.0 * t),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: color.withAlpha((90 * (1 - t)).round())),
                  ),
                AnimatedContainer(
                  duration: Motion.d(320),
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: widget.ring == null ? null : Border.all(color: widget.ring!, width: 1.6),
                  ),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// The "inzo" wordmark with the connection dot sitting on the "o".
class StatusWordmark extends StatelessWidget {
  const StatusWordmark({super.key, required this.store, this.fontSize = 24});

  final AppState store;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ConnStatus.listenable(store),
      builder: (context, _) {
        final net = ConnStatus.overall(store);
        final style = TextStyle(fontFamily: 'Poppins', fontSize: fontSize, fontWeight: FontWeight.w500, letterSpacing: -0.4, color: C.ink);
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(clipBehavior: Clip.none, children: [
            Text('inzo', style: style),
            // top-right of the final "o"
            Positioned(
              right: -fontSize * 0.42,
              top: fontSize * 0.02,
              child: Semantics(
                label: net.label(store.isFa),
                child: StatusDot(net: net, size: fontSize * 0.34, ring: C.bg),
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// "Connecting…" line under the logo, with dots that walk. Null when all is fine.
class StatusLine extends StatefulWidget {
  const StatusLine({super.key, required this.net, required this.fa, this.onTap});

  final Net net;
  final bool fa;
  final VoidCallback? onTap;

  @override
  State<StatusLine> createState() => _StatusLineState();
}

class _StatusLineState extends State<StatusLine> with SingleTickerProviderStateMixin {
  late final _dots = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();

  @override
  void dispose() {
    _dots.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.net;
    return Tap(
      scale: 0.98,
      onTap: widget.onTap ?? () {},
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 6),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AnimatedSwitcher(
              duration: Motion.d(260),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SizeTransition(sizeFactor: a, axis: Axis.horizontal, child: c)),
              child: AutoText(n.label(widget.fa), key: ValueKey(n), style: TextStyle(fontSize: 13, color: n == Net.offline ? n.color : C.sub)),
            ),
            AnimatedBuilder(
              animation: _dots,
              builder: (_, __) {
                final k = Motion.reduced ? 3 : (_dots.value * 4).floor().clamp(0, 3);
                return SizedBox(
                  width: 14,
                  child: Text('.' * k, style: TextStyle(fontSize: 13, color: n == Net.offline ? n.color : C.sub)),
                );
              },
            ),
            if (n == Net.offline) ...[
              const SizedBox(width: 6),
              AutoText(widget.fa ? '· پروکسی' : '· Proxy', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: C.accent)),
            ],
          ]),
        ),
      ),
    );
  }
}
