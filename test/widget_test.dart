import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/main.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

void main() {
  testWidgets('Hettat renders workspace and toggles hidden console drawer',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final vm = HettatViewModel(
      repository: VideoRepository(ffmpegService: FfmpegService()),
    );

    await tester.pumpWidget(HettatApp(viewModel: vm));

    expect(find.text('Hettat'), findsOneWidget);
    expect(find.text('Merge & Split'), findsOneWidget);
    expect(find.text('Merge Only'), findsOneWidget);
    expect(find.text('Split Only'), findsOneWidget);

    // Console drawer is hidden by default
    expect(find.textContaining('FFmpeg Console'), findsNothing);

    // Open Console drawer
    await tester.tap(find.text('Console'));
    await tester.pumpAndSettle();

    expect(find.textContaining('FFmpeg Console'), findsOneWidget);
  });
}
