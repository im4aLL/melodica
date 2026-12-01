import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/persistence_failure.dart';
import '../../core/platform/audio_engine/audio_engine_models.dart';
import '../../features/downloads/downloads_controller.dart';
import '../../features/downloads/downloads_tab_screen.dart';
import '../../features/library/library_controller.dart';
import '../../features/library/library_tab_screen.dart';
import '../../features/player/mock_playback_controller.dart';
import '../../features/player/widgets/mini_player.dart';
import '../../features/player/widgets/now_playing_sheet.dart';
import '../../features/playlists/playlists_tab_screen.dart';
import '../../features/search/search_tab_screen.dart';
import '../theme/melodica_colors.dart';
import '../theme/melodica_spacing.dart';
import '../theme/melodica_theme.dart';
import 'melodica_bottom_nav_bar.dart';
import 'melodica_shell_scope.dart';
import 'melodica_tab.dart';

/// Main application shell hosting Melodica's 4 independent tab navigators,
/// custom bottom navigation bar, and persistent floating mini-player.
class MelodicaShell extends StatefulWidget {
  /// Creates a [MelodicaShell].
  const MelodicaShell({
    required this.controller,
    required this.themeMode,
    required this.onThemeModeChanged,
    this.libraryController,
    this.downloadsController,
    super.key,
  });

  /// Shared playback controller driving the mini-player and tab interactions.
  final MockPlaybackController controller;

  /// Active app-wide [ThemeMode] (`dark`, `light`, or `system`).
  final ThemeMode themeMode;

  /// Callback to update the active app-wide [ThemeMode].
  final ValueChanged<ThemeMode> onThemeModeChanged;

  /// Optional controller managing runtime permissions, MediaStore sync, and
  /// device file deletion.
  final LibraryController? libraryController;

  /// Optional live downloads controller backed by SQLite and HTTP staging.
  final DownloadsController? downloadsController;

  @override
  State<MelodicaShell> createState() => _MelodicaShellState();
}

/// Manages active tab selection, per-tab [NavigatorState] keys, and back-stack
/// observability for [PopScope].
class _MelodicaShellState extends State<MelodicaShell>
    with WidgetsBindingObserver {
  MelodicaTab _activeTab = MelodicaTab.library;
  final ValueNotifier<bool> _activeTabCanPop = ValueNotifier<bool>(false);
  StreamSubscription<AudioPlaybackFailure>? _playbackFailureSub;
  StreamSubscription<PersistenceFailure>? _catalogFailureSub;
  StreamSubscription<PersistenceFailure>? _downloadsFailureSub;

  late final Map<MelodicaTab, GlobalKey<NavigatorState>> _navigatorKeys =
      <MelodicaTab, GlobalKey<NavigatorState>>{
        for (final MelodicaTab tab in MelodicaTab.values)
          tab: GlobalKey<NavigatorState>(debugLabel: 'tab_${tab.name}'),
      };

  late final Map<MelodicaTab, _TabNavigatorObserver> _observers =
      <MelodicaTab, _TabNavigatorObserver>{
        for (final MelodicaTab tab in MelodicaTab.values)
          tab: _TabNavigatorObserver(
            onStackChanged: () => _syncActiveTabCanPop(),
          ),
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _attachPlaybackFailureListener();
    _triggerInitialSync();
  }

  @override
  void didUpdateWidget(covariant MelodicaShell oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.controller != oldWidget.controller ||
        widget.downloadsController != oldWidget.downloadsController) {
      _attachPlaybackFailureListener();
    }

    if (widget.libraryController != oldWidget.libraryController ||
        widget.downloadsController != oldWidget.downloadsController) {
      _triggerInitialSync();
    }
  }

  /// Listens for non-fatal playback, catalog, and download persistence errors
  /// and surfaces a brief snackbar.
  void _attachPlaybackFailureListener() {
    unawaited(_playbackFailureSub?.cancel());
    unawaited(_catalogFailureSub?.cancel());
    unawaited(_downloadsFailureSub?.cancel());
    _playbackFailureSub = widget.controller.playbackFailureStream.listen((
      AudioPlaybackFailure failure,
    ) {
      _showFailureSnackBar(failure.message);
    });
    _catalogFailureSub = widget.controller.catalog.failureStream.listen((
      PersistenceFailure failure,
    ) {
      _showFailureSnackBar(failure.message);
    });
    _downloadsFailureSub = widget.downloadsController?.failureStream.listen((
      PersistenceFailure failure,
    ) {
      _showFailureSnackBar(failure.message);
    });
  }

  /// Displays a non-fatal error [message] in the shell snackbar.
  void _showFailureSnackBar(String message) {
    if (!mounted) {
      return;
    }

    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.libraryController?.refreshPermissionOnResume();
      final DownloadsController? downloadsController =
          widget.downloadsController;

      if (downloadsController != null) {
        unawaited(downloadsController.syncNotification());
      }

      return;
    }

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      unawaited(widget.controller.persistPlaybackStateNow());
    }
  }

  /// Triggers the initial SQLite load and lightweight MediaStore sync on launch.
  void _triggerInitialSync() {
    final LibraryController? libraryController = widget.libraryController;

    if (libraryController != null && !libraryController.hasInitialized) {
      libraryController.initializeAndSync();
    }

    final DownloadsController? downloadsController = widget.downloadsController;

    if (downloadsController != null && !downloadsController.hasInitialized) {
      unawaited(downloadsController.initialize());
    }
  }

  @override
  void dispose() {
    unawaited(_playbackFailureSub?.cancel());
    unawaited(_catalogFailureSub?.cancel());
    unawaited(_downloadsFailureSub?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _activeTabCanPop.dispose();
    super.dispose();
  }

  /// Synchronizes [_activeTabCanPop] with the active tab's [NavigatorState].
  void _syncActiveTabCanPop() {
    final bool canPop =
        _navigatorKeys[_activeTab]?.currentState?.canPop() ?? false;

    if (_activeTabCanPop.value != canPop) {
      _activeTabCanPop.value = canPop;
    }
  }

  /// Switches to [tab], or pops its nested stack to root if already active.
  void _handleSelectTab(MelodicaTab tab) {
    if (tab == _activeTab) {
      _navigatorKeys[tab]?.currentState?.popUntil(
        (Route<dynamic> r) => r.isFirst,
      );
      _syncActiveTabCanPop();
      return;
    }

    setState(() {
      _activeTab = tab;
    });
    _syncActiveTabCanPop();
  }

  /// Handles system back navigation by popping the active tab's nested
  /// navigator when it has pushed routes.
  Future<void> _handleBackNavigation() async {
    final NavigatorState? activeNav = _navigatorKeys[_activeTab]?.currentState;

    if (activeNav != null && activeNav.canPop()) {
      await activeNav.maybePop();
      _syncActiveTabCanPop();
    }
  }

  /// Builds the root screen for a given [tab].
  Widget _buildTabRoot(MelodicaTab tab) {
    return switch (tab) {
      MelodicaTab.library => LibraryTabScreen(
        controller: widget.controller,
        onNavigateToDownloads: () => _handleSelectTab(MelodicaTab.downloads),
      ),
      MelodicaTab.playlists => PlaylistsTabScreen(
        controller: widget.controller,
      ),
      MelodicaTab.search => SearchTabScreen(controller: widget.controller),
      MelodicaTab.downloads => DownloadsTabScreen(
        controller: widget.downloadsController,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final MelodicaColors colors = context.melodicaColors;
    final double bottomClearance = MelodicaShellScope.computeBottomInset(
      context,
    );
    final SystemUiOverlayStyle overlayStyle =
        MelodicaTheme.systemOverlayStyleFor(colors.brightness);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: ValueListenableBuilder<bool>(
        valueListenable: _activeTabCanPop,
        builder: (BuildContext context, bool nestedCanPop, Widget? child) {
          return PopScope(
            canPop: !nestedCanPop,
            onPopInvokedWithResult: (bool didPop, Object? result) {
              if (!didPop) {
                _handleBackNavigation();
              }
            },
            child: child!,
          );
        },
        child: Scaffold(
          backgroundColor: colors.background,
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: <Widget>[
              MelodicaShellScope(
                bottomInset: bottomClearance,
                themeMode: widget.themeMode,
                onThemeModeChanged: widget.onThemeModeChanged,
                libraryController: widget.libraryController,
                child: IndexedStack(
                  index: _activeTab.index,
                  children: MelodicaTab.values
                      .map((MelodicaTab tab) {
                        return _TabNavigator(
                          navigatorKey: _navigatorKeys[tab]!,
                          observer: _observers[tab]!,
                          rootBuilder: () => _buildTabRoot(tab),
                        );
                      })
                      .toList(growable: false),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceTranslucent,
                    border: Border(
                      top: BorderSide(
                        color: colors.borderHairline,
                        width: MelodicaSpacing.hairline,
                      ),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: ListenableBuilder(
                      listenable: widget.controller,
                      builder: (BuildContext context, Widget? child) {
                        final bool hasActiveTrack =
                            widget.controller.currentTrack != null;
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            MiniPlayer(
                              controller: widget.controller,
                              onOpenNowPlaying: () => showNowPlayingSheet(
                                context: context,
                                controller: widget.controller,
                              ),
                            ),
                            if (hasActiveTrack)
                              Divider(
                                height: MelodicaSpacing.hairline,
                                color: colors.borderHairline,
                              ),
                            MelodicaBottomNavBar(
                              activeTab: _activeTab,
                              onSelectTab: _handleSelectTab,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hosts an independent nested [Navigator] for a single [MelodicaTab].
class _TabNavigator extends StatelessWidget {
  /// Creates a [_TabNavigator] with its own [navigatorKey], [observer], and
  /// [rootBuilder].
  const _TabNavigator({
    required this.navigatorKey,
    required this.observer,
    required this.rootBuilder,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final NavigatorObserver observer;
  final Widget Function() rootBuilder;

  @override
  Widget build(BuildContext context) {
    return Navigator(
      key: navigatorKey,
      observers: <NavigatorObserver>[observer],
      onGenerateRoute: (RouteSettings settings) {
        return MaterialPageRoute<void>(
          settings: settings,
          builder: (BuildContext routeContext) => rootBuilder(),
        );
      },
    );
  }
}

/// Observes route stack mutations inside a tab's nested [Navigator].
class _TabNavigatorObserver extends NavigatorObserver {
  /// Creates a [_TabNavigatorObserver] that invokes [onStackChanged].
  _TabNavigatorObserver({required this.onStackChanged});

  final VoidCallback onStackChanged;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) {
      onStackChanged();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    onStackChanged();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    onStackChanged();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    onStackChanged();
  }
}
