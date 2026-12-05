import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart' show XFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/media_files.dart';
import 'core/design.dart';
import 'core/models.dart';
import 'core/workspace.dart';
import 'features/document_editor/editor_screen.dart';
import 'features/document_editor/draft_store.dart';
import 'features/document_library/file_screen.dart';
import 'features/document_library/library_screen.dart';
import 'features/document_library/library_store.dart';
import 'features/home/home_screen.dart';
import 'features/image_enhancer/photo_screen.dart';
import 'features/ocr/ocr_screen.dart';
import 'features/qr/qr_scanner_screen.dart';
import 'features/pdf_export/export_screen.dart';
import 'features/remove_background/remove_background_screen.dart';
import 'features/scanner/camera_screen.dart';
import 'features/scanner/crop_screen.dart';
import 'features/scanner/document_acquisition.dart';
import 'features/settings/preferences.dart';
import 'features/settings/help_screen.dart';
import 'features/settings/settings_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(
    Workspace.clearInactive(
      olderThan: const Duration(days: 1),
    ).catchError((Object error) => debugPrint('Temporary cleanup: $error')),
  );
  runApp(const ProviderScope(child: ScanFlow()));
}

final _router = Provider<GoRouter>((ref) {
  final router = GoRouter(
    onException: (_, _, router) => router.go('/'),
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => _Navigation(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/', builder: (_, _) => const HomeScreen())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/documents',
                builder: (_, _) => const LibraryScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/remove-background',
                builder: (_, _) => const RemoveBackgroundScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (_, _) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/edit',
        redirect: (_, state) {
          final session = state.extra;
          return session is DocumentSession && session.pages.isNotEmpty
              ? null
              : '/';
        },
        builder: (_, state) =>
            EditorScreen(session: state.extra as DocumentSession),
      ),
      GoRoute(
        path: '/camera',
        builder: (_, state) => CameraScreen(
          singlePage: state.uri.queryParameters['single'] == 'true',
          capture: state.extra is Future<CaptureJournal?>
              ? state.extra as Future<CaptureJournal?>
              : null,
        ),
      ),
      GoRoute(path: '/enhance', builder: (_, _) => const PhotoScreen()),
      GoRoute(path: '/help', builder: (_, _) => const HelpScreen()),
      GoRoute(
        path: '/qr',
        builder: (_, state) => QrScannerScreen(
          recoveredImage: state.extra is XFile ? state.extra as XFile : null,
        ),
      ),
      GoRoute(
        path: '/ocr',
        builder: (_, state) => OcrScreen(
          pages: state.extra is List<ScanPage>
              ? state.extra as List<ScanPage>
              : const [],
        ),
      ),
      GoRoute(
        path: '/crop',
        redirect: (_, state) => state.extra is ScanPage ? null : '/',
        builder: (_, state) => CropScreen(
          page: state.extra as ScanPage,
          review: state.uri.queryParameters['review'] == 'true',
        ),
      ),
      GoRoute(
        path: '/pdf',
        redirect: (_, state) => state.extra is PdfExportRequest ? null : '/',
        builder: (_, state) =>
            ExportScreen(request: state.extra as PdfExportRequest),
      ),
      GoRoute(
        path: '/file',
        redirect: (_, state) =>
            state.extra is LibraryItem ? null : '/documents',
        builder: (_, state) => FileScreen(
          key: ValueKey(state.extra),
          item: state.extra as LibraryItem,
          initialAction: FileAction.values
              .where(
                (action) => action.name == state.uri.queryParameters['action'],
              )
              .firstOrNull,
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

class ScanFlow extends ConsumerStatefulWidget {
  const ScanFlow({super.key});

  @override
  ConsumerState<ScanFlow> createState() => _ScanFlowState();
}

class _ScanFlowState extends ConsumerState<ScanFlow> {
  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_recoverPickerResults()),
      );
    }
  }

  Future<void> _recoverPickerResults() async {
    try {
      final qrPick = await takePendingQrGalleryPick();
      final files = (await gallery.retrieveLostData()).files;
      if (mounted && files != null && files.isNotEmpty) {
        final router = ref.read(_router);
        if (qrPick && files.length == 1) {
          unawaited(router.push<void>('/qr', extra: files.single));
          return;
        }
        final navigator = router.routerDelegate.navigatorKey.currentContext;
        if (navigator != null && navigator.mounted) {
          await ref
              .read(documentLaunchProvider.notifier)
              .open(navigator, recovered: files);
        }
      }
    } catch (error) {
      debugPrint('Image picker recovery: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(preferencesProvider);
    return MaterialApp.router(
      title: 'ScanFlow',
      debugShowCheckedModeBanner: false,
      theme: ScanDesign.theme(Brightness.light),
      darkTheme: ScanDesign.theme(Brightness.dark),
      themeMode: preferences.value?.theme ?? ThemeMode.system,
      routerConfig: ref.watch(_router),
    );
  }
}

class _Navigation extends ConsumerWidget {
  const _Navigation({required this.shell});
  final StatefulNavigationShell shell;
  static const _fabSize = 56.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final navigation = theme.navigationBarTheme;
    final launching = ref.watch(documentLaunchProvider);
    Widget destination(
      int index,
      String label,
      IconData icon,
      IconData selectedIcon,
    ) {
      final selected = shell.currentIndex == index;
      return Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: () => shell.goBranch(index),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 56,
                height: 30,
                decoration: BoxDecoration(
                  color: selected ? navigation.indicatorColor : null,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(selected ? selectedIcon : icon, size: 23),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium,
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      // BottomAppBar already consumes the bottom safe area. Reserve the half
      // of the docked FAB that projects above the bar for every tab.
      body: Padding(
        padding: const EdgeInsets.only(bottom: _fabSize / 2),
        child: shell,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: SizedBox.square(
        dimension: _fabSize,
        // Match the circle for hit testing while letting the shadow paint.
        child: ClipOval(
          clipBehavior: Clip.none,
          child: FloatingActionButton(
            tooltip: 'Scan',
            shape: const CircleBorder(),
            backgroundColor: colors.primary,
            foregroundColor: colors.onPrimary,
            elevation: 2,
            onPressed: launching
                ? null
                : () => ref
                      .read(documentLaunchProvider.notifier)
                      .open(context, camera: true),
            child: const Icon(Icons.camera_alt_outlined),
          ),
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        color: navigation.backgroundColor,
        elevation: 0,
        padding: EdgeInsets.zero,
        height: navigation.height ?? 64,
        shape: const CircularNotchedRectangle(),
        notchMargin: 5,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: destination(0, 'Home', Icons.home_outlined, Icons.home),
            ),
            Expanded(
              child: destination(
                1,
                'Documents',
                Icons.folder_outlined,
                Icons.folder,
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ExcludeSemantics(
                    child: Text('Scan', style: theme.textTheme.labelMedium),
                  ),
                ),
              ),
            ),
            Expanded(
              child: destination(
                2,
                'Remove BG',
                Icons.layers_clear_outlined,
                Icons.layers_clear,
              ),
            ),
            Expanded(
              child: destination(
                3,
                'Settings',
                Icons.settings_outlined,
                Icons.settings,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
