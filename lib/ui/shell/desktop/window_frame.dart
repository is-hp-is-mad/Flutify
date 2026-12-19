import 'package:flutter/material.dart';

import '../shell_breakpoints.dart';
import 'desktop_window.dart';
import 'window_caption_buttons.dart';

/// Desktop window frame: makes sure the window can be moved, resized and closed
/// from any page (settings, sign-in, full-screen dialogs...). macOS shows the
/// native traffic lights (see windowButtonVisibility in DesktopWindow.init), so
/// the frame doesn't add Windows-style custom window buttons on top.
///
/// Placed in `MaterialApp.builder`, above all routes:
/// - Wide window (desktop layout): window buttons float at the top right; the
///   top bar only reserves space for them and handles dragging. macOS uses the
///   system's native traffic lights (top left) and renders no custom buttons;
/// - Narrow window (mobile layout): adds a 32px title strip at the top (drag
///   area + window buttons) and shifts all content down, simulating a phone
///   screen on desktop. On macOS the strip is taller with the app name
///   centered, to stay clear of the native traffic lights;
/// - In system full screen (immersive lyrics) both are hidden; when immersive
///   lyrics only fill the window, just the dark window buttons float;
/// - Returns the child unchanged when the custom title bar isn't enabled
///   (tests, mobile).
///
/// Brings its own [Overlay]: the builder sits outside the Navigator, and the
/// window buttons' Tooltips need one.
class WindowFrame extends StatefulWidget {
  final Widget child;

  const WindowFrame({super.key, required this.child});

  /// Height of the narrow-window title strip.
  static const double captionHeight = 32;

  /// Height of the macOS narrow-window title strip: matches
  /// [DesktopTopBar.height] so the native traffic lights (moved down natively
  /// to this height's center line) don't jump when switching between wide and
  /// narrow layouts.
  static const double captionHeightMac = 56;

  /// Width covered by the window buttons floating over the top-right corner of
  /// every page (wide Windows / Linux windows). 0 when nothing floats there:
  /// native macOS traffic lights, the narrow-window title strip, or no custom
  /// title bar. Full pages with their own top bar reserve this on the right.
  static double floatingButtonsWidthOf(BuildContext context) {
    if (!DesktopWindow.enabled || DesktopWindow.macNativeWindow) return 0;
    final wide = ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
    return wide ? WindowCaptionButtons.width : 0;
  }

  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends State<WindowFrame> {
  // Created only once; when the child changes, rebuild the entry instead of the
  // whole Overlay.
  late final OverlayEntry _entry = OverlayEntry(
    builder: (_) => _FrameBody(child: widget.child),
  );

  @override
  void didUpdateWidget(WindowFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != widget.child) _entry.markNeedsBuild();
  }

  // The frame lives as long as the app and the entry is disposed with the
  // Overlay, so no manual remove is needed.

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindow.enabled) return widget.child;
    return Overlay(initialEntries: [_entry]);
  }
}

class _FrameBody extends StatelessWidget {
  final Widget child;

  const _FrameBody({required this.child});

  @override
  Widget build(BuildContext context) {
    // macOS: the native traffic lights float at the top left, so no custom
    // window buttons are added in any layout.
    final macButtons = DesktopWindow.macNativeWindow;
    final wide = ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
    return ListenableBuilder(
      listenable: Listenable.merge([
        DesktopWindow.fullScreen,
        DesktopWindow.immersiveWindow,
      ]),
      child: child,
      builder: (context, child) {
        if (DesktopWindow.fullScreen.value) return child!;
        // Immersive lyrics filling the window: at any width only the window
        // buttons float, in the dark style to match the dark background; macOS
        // relies on the native traffic lights.
        if (DesktopWindow.immersiveWindow.value) {
          if (macButtons) return child!;
          return Stack(
            children: [
              Positioned.fill(child: child!),
              Positioned(
                top: 0,
                right: 0,
                child: Theme(
                  data: ThemeData(
                    brightness: Brightness.dark,
                    colorScheme: const ColorScheme.dark(),
                  ),
                  child: const WindowCaptionButtons(),
                ),
              ),
            ],
          );
        }
        if (wide) {
          if (macButtons) return child!;
          return Stack(
            children: [
              Positioned.fill(child: child!),
              const Positioned(top: 0, right: 0, child: WindowCaptionButtons()),
            ],
          );
        }
        // Below the title strip is the "phone screen": the MediaQuery size is
        // reduced by the strip height accordingly.
        final media = MediaQuery.of(context);
        final stripHeight = macButtons
            ? WindowFrame.captionHeightMac
            : WindowFrame.captionHeight;
        final screen = Size(media.size.width, media.size.height - stripHeight);
        return Column(
          children: [
            _CaptionStrip(mac: macButtons),
            Expanded(
              child: MediaQuery(
                data: media.copyWith(size: screen, padding: EdgeInsets.zero),
                child: child!,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Narrow-window title strip: app name on the left, drag area in between,
/// window buttons on the right. macOS branch: the native traffic lights float
/// at the top left, so there are no custom buttons; the app name is centered
/// and the whole strip is draggable.
class _CaptionStrip extends StatelessWidget {
  /// For native macOS traffic lights: center the app name, clear of the traffic
  /// lights on the left.
  final bool mac;

  const _CaptionStrip({required this.mac});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = Text(
      'Flutify',
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    );
    if (mac) {
      return Material(
        color: theme.scaffoldBackgroundColor,
        child: SizedBox(
          height: WindowFrame.captionHeightMac,
          child: WindowDragArea(child: Center(child: title)),
        ),
      );
    }
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: SizedBox(
        height: WindowFrame.captionHeight,
        child: Row(
          children: [
            Expanded(
              child: WindowDragArea(
                child: Padding(
                  padding: const EdgeInsets.only(left: 14),
                  child: Align(alignment: Alignment.centerLeft, child: title),
                ),
              ),
            ),
            const WindowCaptionButtons(height: WindowFrame.captionHeight),
          ],
        ),
      ),
    );
  }
}
