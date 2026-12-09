import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:torch_light/torch_light.dart';

void main() {
  runApp(const FlashlightApp());
}

class FlashlightApp extends StatelessWidget {
  const FlashlightApp({super.key});

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFFFFC857);

    return MaterialApp(
      title: 'Flashlight',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101216),
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const FlashlightPage(),
    );
  }
}

enum FlashMode { off, sos, strobe }

class _PulseStep {
  const _PulseStep(this.on, this.units);

  final bool on;
  final int units;
}

class FlashlightPage extends StatefulWidget {
  const FlashlightPage({super.key});

  @override
  State<FlashlightPage> createState() => _FlashlightPageState();
}

class _FlashlightPageState extends State<FlashlightPage>
    with WidgetsBindingObserver {
  static const _accent = Color(0xFFFFC857);
  static const _sosUnit = Duration(milliseconds: 180);
  static const _sosPattern = <_PulseStep>[
    _PulseStep(true, 1),
    _PulseStep(false, 1),
    _PulseStep(true, 1),
    _PulseStep(false, 1),
    _PulseStep(true, 1),
    _PulseStep(false, 3),
    _PulseStep(true, 3),
    _PulseStep(false, 1),
    _PulseStep(true, 3),
    _PulseStep(false, 1),
    _PulseStep(true, 3),
    _PulseStep(false, 3),
    _PulseStep(true, 1),
    _PulseStep(false, 1),
    _PulseStep(true, 1),
    _PulseStep(false, 1),
    _PulseStep(true, 1),
    _PulseStep(false, 7),
  ];

  bool _torchOn = false;
  bool _busy = false;
  FlashMode _mode = FlashMode.off;
  int _patternGeneration = 0;
  Future<void> _torchQueue = Future<void>.value();

  bool get _isOn => _torchOn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _stopAndReleaseTorch();
    }
  }

  Future<void> _enqueueTorch(bool enable) {
    final operation = _torchQueue.then((_) async {
      if (_torchOn == enable) return;
      if (enable) {
        await TorchLight.enableTorch();
      } else {
        await TorchLight.disableTorch();
      }
      _torchOn = enable;
      if (mounted) setState(() {});
    });

    // Keep later commands usable if this operation fails; the returned future
    // still carries the error to the caller for user-visible handling.
    _torchQueue = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );
    return operation;
  }

  Future<void> _ensureTorchAvailable() async {
    if (!await TorchLight.isTorchAvailable()) {
      throw Exception('This device does not have an available flashlight.');
    }

    final permission = await Permission.camera.request();
    if (!permission.isGranted) {
      final message = permission.isPermanentlyDenied
          ? 'Camera permission is disabled. Enable it in Android app settings '
                'to use the flashlight.'
          : 'Camera permission is required to use the flashlight.';
      throw Exception(message);
    }
  }

  Future<void> _toggleTorch() async {
    if (_busy) return;
    setState(() => _busy = true);
    _cancelPattern();

    try {
      if (_torchOn) {
        await _enqueueTorch(false);
      } else {
        await _ensureTorchAvailable();
        await _enqueueTorch(true);
      }
      if (mounted) setState(() => _mode = FlashMode.off);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _selectMode(FlashMode selectedMode) async {
    if (_busy) return;
    if (_mode == selectedMode) {
      await _turnOff();
      return;
    }

    setState(() => _busy = true);
    _cancelPattern();

    try {
      await _ensureTorchAvailable();
      await _enqueueTorch(true);
      if (!mounted) return;
      setState(() => _mode = selectedMode);
      _runPattern(selectedMode, _patternGeneration);
    } catch (error) {
      _showError(error);
      if (mounted) setState(() => _mode = FlashMode.off);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _turnOff() async {
    if (_busy) return;
    setState(() => _busy = true);
    _cancelPattern();
    try {
      await _enqueueTorch(false);
      if (mounted) setState(() => _mode = FlashMode.off);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _cancelPattern() {
    _patternGeneration++;
  }

  Future<void> _runPattern(FlashMode mode, int generation) async {
    if (mode == FlashMode.strobe) {
      var on = true;
      while (mounted && generation == _patternGeneration) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!mounted || generation != _patternGeneration) return;
        on = !on;
        try {
          await _enqueueTorch(on);
        } catch (error) {
          await _stopAfterPatternError(error);
          return;
        }
      }
      return;
    }

    while (mounted && generation == _patternGeneration) {
      for (final step in _sosPattern) {
        if (!mounted || generation != _patternGeneration) return;
        try {
          await _enqueueTorch(step.on);
        } catch (error) {
          await _stopAfterPatternError(error);
          return;
        }
        await Future<void>.delayed(
          Duration(milliseconds: _sosUnit.inMilliseconds * step.units),
        );
      }
    }
  }

  Future<void> _stopAfterPatternError(Object error) async {
    _showError(error);
    _cancelPattern();
    if (mounted) setState(() => _mode = FlashMode.off);
    try {
      await _enqueueTorch(false);
    } catch (releaseError) {
      _showError(releaseError);
    }
  }

  void _stopAndReleaseTorch() {
    _cancelPattern();
    if (mounted) {
      setState(() {
        _mode = FlashMode.off;
        _busy = false;
      });
    }
    _enqueueTorch(false).catchError((Object error, StackTrace stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'flashlight',
          context: ErrorDescription('while releasing the device flashlight'),
        ),
      );
    });
  }

  void _showError(Object error) {
    if (!mounted) return;
    final message = error.toString().replaceFirst('Exception: ', '');
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelPattern();
    _enqueueTorch(false).catchError((Object error, StackTrace stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'flashlight',
          context: ErrorDescription('while releasing the device flashlight'),
        ),
      );
    });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final diameter = (constraints.maxWidth * 0.56)
                .clamp(190.0, 250.0)
                .toDouble();
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 48,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const _TopLabel(),
                        const SizedBox(height: 34),
                        Text(
                          _mode == FlashMode.sos
                              ? 'SOS MODE'
                              : _mode == FlashMode.strobe
                              ? 'STROBE MODE'
                              : _isOn
                              ? 'FLASHLIGHT ON'
                              : 'FLASHLIGHT OFF',
                          style: TextStyle(
                            color: _isOn ? _accent : Colors.white70,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2.4,
                          ),
                        ),
                        const SizedBox(height: 30),
                        _PowerButton(
                          diameter: diameter,
                          isOn: _isOn,
                          busy: _busy,
                          onPressed: _toggleTorch,
                        ),
                        const SizedBox(height: 30),
                        Text(
                          _busy
                              ? 'PLEASE WAIT'
                              : _isOn
                              ? 'Tap to turn off'
                              : 'Tap to light your way',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 42),
                        Row(
                          children: [
                            Expanded(
                              child: _ModeButton(
                                label: 'SOS',
                                detail: 'Emergency signal',
                                icon: Icons.sos_rounded,
                                selected: _mode == FlashMode.sos,
                                enabled: !_busy,
                                onPressed: () => _selectMode(FlashMode.sos),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: _ModeButton(
                                label: 'STROBE',
                                detail: 'Blinking light',
                                icon: Icons.bolt_rounded,
                                selected: _mode == FlashMode.strobe,
                                enabled: !_busy,
                                onPressed: () => _selectMode(FlashMode.strobe),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 28),
                        const Text(
                          'SIMPLE  •  FAST  •  BRIGHT',
                          style: TextStyle(
                            color: Colors.white38,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TopLabel extends StatelessWidget {
  const _TopLabel();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.flashlight_on_rounded, color: Color(0xFFFFC857), size: 20),
        SizedBox(width: 9),
        Text(
          'FLASHLIGHT',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: 4,
          ),
        ),
      ],
    );
  }
}

class _PowerButton extends StatelessWidget {
  const _PowerButton({
    required this.diameter,
    required this.isOn,
    required this.busy,
    required this.onPressed,
  });

  final double diameter;
  final bool isOn;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = isOn ? const Color(0xFFFFC857) : const Color(0xFF252930);

    return Semantics(
      button: true,
      label: isOn ? 'Turn flashlight off' : 'Turn flashlight on',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isOn
                ? const [Color(0xFFFFE6A3), Color(0xFFFFBD3D)]
                : const [Color(0xFF30343D), Color(0xFF1D2026)],
          ),
          border: Border.all(
            color: isOn ? Colors.white.withValues(alpha: 0.6) : Colors.white12,
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: isOn
                  ? const Color(0x66FFC857)
                  : Colors.black.withValues(alpha: 0.45),
              blurRadius: isOn ? 65 : 28,
              spreadRadius: isOn ? 8 : 2,
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: busy ? null : onPressed,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: busy
                  ? const SizedBox.expand(
                      key: ValueKey('loading'),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF101216),
                          strokeWidth: 3,
                        ),
                      ),
                    )
                  : Icon(
                      Icons.power_settings_new_rounded,
                      key: ValueKey(isOn),
                      size: diameter * 0.42,
                      color: isOn ? const Color(0xFF17191D) : accent,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.label,
    required this.detail,
    required this.icon,
    required this.selected,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final String detail;
  final IconData icon;
  final bool selected;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF332B1B) : const Color(0xFF1B1E24),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: selected ? const Color(0xFFFFC857) : Colors.white10,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: selected ? const Color(0xFFFFC857) : Colors.white70,
                  size: 24,
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: selected
                              ? const Color(0xFFFFC857)
                              : Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
