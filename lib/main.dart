import 'package:flutter/material.dart';

import 'data/repositories/video_repository.dart';
import 'data/services/ffmpeg_service.dart';
import 'ui/core/theme/app_theme.dart';
import 'ui/features/workspace/view_models/hettat_view_model.dart';
import 'ui/features/workspace/views/hettat_home_view.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final ffmpegService = FfmpegService();
  final videoRepository = VideoRepository(ffmpegService: ffmpegService);
  final viewModel = HettatViewModel(repository: videoRepository)..init();

  runApp(HettatApp(viewModel: viewModel));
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
