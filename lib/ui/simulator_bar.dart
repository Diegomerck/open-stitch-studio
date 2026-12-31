import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../studio/studio_controller.dart';
import 'app_settings.dart';

/// Compact 48 px docked Slow Redraw / Stitch-Out Simulator bar allowing users
/// to watch the needle stitch out the active design step by step on the hoop.
class SimulatorBar extends StatefulWidget {
  const SimulatorBar({
    super.key,
    required this.controller,
  });

  final StudioController controller;

  @override
  State<SimulatorBar> createState() => _SimulatorBarState();
}

class _SimulatorBarState extends State<SimulatorBar>
    with SingleTickerProviderStateMixin {
  /// Base playback rate at 1× (Brother SE600 ~650 SPM ≈ 11–12 st/s).
  static const double _baseStitchesPerSecond = 12.0;

  late final Ticker _ticker;
  Duration? _lastTickElapsed;
  double _fractionalAcc = 0.0;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    widget.controller.addListener(_syncTicker);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant SimulatorBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncTicker);
      widget.controller.addListener(_syncTicker);
      _syncTicker();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncTicker);
    _ticker.stop();
    _ticker.dispose();
    super.dispose();
  }

  void _syncTicker() {
    final shouldRun = widget.controller.simulatorVisible &&
        widget.controller.simulatorPlaying &&
        widget.controller.simulatorTimeline.totalStitches > 0;
    if (shouldRun) {
      if (!_ticker.isActive) {
        _lastTickElapsed = null;
        _fractionalAcc = 0.0;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      _ticker.stop();
      _lastTickElapsed = null;
      _fractionalAcc = 0.0;
    }
  }

  void _onTick(Duration elapsed) {
    if (_lastTickElapsed == null) {
      _lastTickElapsed = elapsed;
      return;
    }
    final dtSec =
        (elapsed - _lastTickElapsed!).inMicroseconds / 1000000.0;
    _lastTickElapsed = elapsed;
    if (dtSec <= 0) return;

    // Clamp large frame gaps so scrubbing after a pause doesn't jump to the end.
    final safeDt = math.min(dtSec, 0.1);
    _fractionalAcc +=
        safeDt * _baseStitchesPerSecond * widget.controller.simulatorSpeed;
    final whole = _fractionalAcc.floor();
    if (whole >= 1) {
      _fractionalAcc -= whole;
      widget.controller.advanceSimulatorByStitches(whole);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final c = widget.controller;
    const tabular = [FontFeature.tabularFigures()];

    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final timeline = c.simulatorTimeline;
        final total = timeline.totalStitches;
        final playing = c.simulatorPlaying;
        final speed = c.simulatorSpeed;

        return Material(
          color: cs.surface,
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: cs.outlineVariant)),
            ),
            child: ValueListenableBuilder<int>(
              valueListenable: c.simulatorStitchNotifier,
              builder: (context, rawCurrent, _) {
                final current = rawCurrent.clamp(0, total);
                final info = timeline.cursorAt(current);

                return LayoutBuilder(
                  builder: (context, simConstraints) {
                    final maxW = simConstraints.maxWidth;
                    final compact = maxW < 660;
                    final colorPillMaxW = compact ? 96.0 : 145.0;
                    final speedSliderW = compact ? 64.0 : 92.0;

                    final timelineSlider = SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                      ),
                      child: Slider(
                        key: const ValueKey('simulator_timeline_slider'),
                        min: 0.0,
                        max: math.max(1, total).toDouble(),
                        value: current.toDouble().clamp(
                              0.0,
                              math.max(1, total).toDouble(),
                            ),
                        onChanged: total == 0
                            ? null
                            : (v) => c.setSimulatorStitchIndex(
                                  v.round(),
                                  pausePlayback: true,
                                ),
                      ),
                    );

                    final leadingControls = <Widget>[
                      // Play / Pause
                      IconButton.filledTonal(
                        tooltip: playing
                            ? s.simulatorPauseTooltip
                            : s.simulatorPlayTooltip,
                        onPressed:
                            total == 0 ? null : c.toggleSimulatorPlayback,
                        icon: Icon(
                          playing
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 20,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 2),
                      // Reset to stitch 0
                      IconButton(
                        tooltip: s.simulatorResetTooltip,
                        onPressed: total == 0 ? null : c.resetSimulator,
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 6),
                      // Active thread color pill
                      if (info != null)
                        Container(
                          constraints: BoxConstraints(maxWidth: colorPillMaxW),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainer,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: cs.outlineVariant),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: Color(info.argb),
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(color: cs.outline),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '#${info.brotherIndex} ${info.brotherName}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurface,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(width: 8),
                    ];

                    final trailingControls = <Widget>[
                      const SizedBox(width: 6),
                      // Exact stitch counter
                      Text(
                        s.simulatorStitchCounter(current, total),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                          fontFeatures: tabular,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 1,
                        height: 22,
                        color: cs.outlineVariant,
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: s.simulatorSpeedLabel,
                        child: Icon(
                          Icons.speed_rounded,
                          size: 16,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      SizedBox(
                        width: speedSliderW,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                          ),
                          child: Slider(
                            key: const ValueKey('simulator_speed_slider'),
                            min: 1.0,
                            max: 50.0,
                            divisions: 49,
                            value: speed.clamp(1.0, 50.0),
                            onChanged: c.setSimulatorSpeed,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 30,
                        child: Text(
                          '${speed.round()}×',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurfaceVariant,
                            fontFeatures: tabular,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: s.simulatorCloseTooltip,
                        onPressed: () => c.setSimulatorVisible(false),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                    ];

                    if (maxW < 520) {
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ...leadingControls,
                            SizedBox(width: 120, child: timelineSlider),
                            ...trailingControls,
                          ],
                        ),
                      );
                    }

                    return Row(
                      children: [
                        ...leadingControls,
                        Expanded(child: timelineSlider),
                        ...trailingControls,
                      ],
                    );
                  },
                );
              },
            ),
          ),
        );
      },
    );
  }
}
