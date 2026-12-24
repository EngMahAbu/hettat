import 'package:flutter/material.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

import 'core/telemetry/sentry_config.dart';
import 'data/repositories/video_repository.dart';
import 'data/services/ffmpeg_service.dart';
import 'data/services/preferences_service.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/workspace/view_models/hettat_view_model.dart';
import 'ui/features/workspace/views/hettat_home_view.dart';

Future<void> main() async {
  SentryWidgetsFlutterBinding.ensureInitialized();

  final ffmpegService = FfmpegService();
  final preferencesService = PreferencesService();
  final videoRepository = VideoRepository(ffmpegService: ffmpegService);
  final viewModel = HettatViewModel(
    repository: videoRepository,
    preferencesService: preferencesService,
  );
  // Load saved preferences before Sentry initializes so opt-out takes effect immediately.
  await viewModel.loadPreferences();

  await SentryFlutter.init(
    (options) {
      options.dsn = SentryConfig.dsn;
      options.sendDefaultPii = false;
      options.tracesSampleRate = 0.2;
      options.beforeSend = SentryConfig.beforeSend;
    },
    appRunner: () {
      runApp(
        SentryWidget(
          child: HettatApp(viewModel: viewModel),
        ),
      );
      // Run after the first frame so native platform channels (Windows DWM,
      // Linux GTK, and macOS NSWindow window_theme) are guaranteed registered.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        viewModel.init();
      });
    },
  );
}

class HettatApp extends StatelessWidget {
  const HettatApp({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        return MaterialApp(
          title: 'Hettat',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode:
              viewModel.effectiveIsDark ? ThemeMode.dark : ThemeMode.light,
          home: HettatHomeView(viewModel: viewModel),
        );
      },
    );
  }
}
