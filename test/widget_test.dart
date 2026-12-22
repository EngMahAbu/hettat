import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/main.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

void main() {
  testWidgets(
      'Hettat renders clean labels, defaults auto-merge on, opens settings & console',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final vm = HettatViewModel(
      repository: VideoRepository(ffmpegService: FfmpegService()),
    );

    expect(vm.autoMergeTinyTail, isTrue);

    await tester.pumpWidget(HettatApp(viewModel: vm));

    expect(find.text('Hettat'), findsOneWidget);
    expect(find.text('Input Recordings'), findsOneWidget);
    expect(find.text('Lossless'), findsOneWidget);
    expect(find.text('FFmpeg Ready'), findsNothing);
    expect(find.textContaining('(-c copy)'), findsNothing);
    expect(find.textContaining('(in order)'), findsNothing);

    // Console drawer is hidden by default
    expect(find.textContaining('FFmpeg Console'), findsNothing);

    // Open Console drawer
    await tester.tap(find.text('Console'));
    await tester.pumpAndSettle();
    expect(find.textContaining('FFmpeg Console'), findsOneWidget);

    // Open Settings dialog
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('FFmpeg Engine'), findsOneWidget);
  });
}
