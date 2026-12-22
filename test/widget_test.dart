import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/main.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

void main() {
  testWidgets(
      'Hettat renders clean labels, 3-way theme & bug report in settings, and console wrap toggle',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final vm = HettatViewModel(
      repository: VideoRepository(ffmpegService: FfmpegService()),
    );

    expect(vm.autoMergeTinyTail, isTrue);
    expect(vm.consoleWordWrap, isFalse);
    expect(vm.themeMode, ThemeMode.system);

    await tester.pumpWidget(HettatApp(viewModel: vm));

    expect(find.text('Hettat'), findsOneWidget);
    expect(find.text('Input Recordings'), findsOneWidget);
    expect(find.text('Lossless'), findsOneWidget);
    expect(find.text('FFmpeg Ready'), findsNothing);

    // Console drawer is hidden by default
    expect(find.textContaining('FFmpeg Console'), findsNothing);

    // Open Console drawer and toggle line wrap
    await tester.tap(find.text('Console'));
    await tester.pumpAndSettle();
    expect(find.textContaining('FFmpeg Console'), findsOneWidget);

    await tester.tap(find.byTooltip('Enable line wrap'));
    await tester.pumpAndSettle();
    expect(vm.consoleWordWrap, isTrue);

    // Open Settings dialog and check FFmpeg Engine, 3-way theme, and Bug Report
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('FFmpeg Engine'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('Report on GitHub'), findsOneWidget);
    expect(find.text('Copy Report'), findsOneWidget);
  });
}
