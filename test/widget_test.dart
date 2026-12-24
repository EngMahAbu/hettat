import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hettat/data/repositories/video_repository.dart';
import 'package:hettat/data/services/ffmpeg_service.dart';
import 'package:hettat/domain/models/processing_result.dart';
import 'package:hettat/domain/models/video_file.dart';
import 'package:hettat/main.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

class _StubFfmpegService extends FfmpegService {
  _StubFfmpegService({this.ready = true});

  final bool ready;

  @override
  Future<ToolAvailability> checkAvailability() async {
    return ToolAvailability(
      ffmpegAvailable: ready,
      ffprobeAvailable: ready,
      ffmpegPath: ready ? '/usr/bin/ffmpeg' : null,
      ffprobePath: ready ? '/usr/bin/ffprobe' : null,
      ffmpegVersion: ready ? 'ffmpeg version 8.0' : null,
      errorMessage: ready ? null : 'ffmpeg not found',
    );
  }

  @override
  Future<VideoFile> probeVideo(String filePath) async {
    return VideoFile(
      path: filePath,
      fileSizeBytes: 10 * 1024 * 1024,
      duration: const Duration(minutes: 30),
      videoCodec: 'h264',
      audioCodec: 'aac',
      width: 1920,
      height: 1080,
      audioSampleRate: 48000,
    );
  }
}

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

  testWidgets(
      'Input recording card reorders on the very first drag without selecting first',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final vm = HettatViewModel(
      repository: VideoRepository(ffmpegService: _StubFfmpegService()),
    );
    await vm.addFilePaths(['/tmp/part_a.mp4', '/tmp/part_b.mp4']);

    await tester.pumpWidget(HettatApp(viewModel: vm));
    await tester.pumpAndSettle();

    expect(vm.inputFiles.map((f) => f.fileName).toList(), [
      'part_a.mp4',
      'part_b.mp4',
    ]);

    // Drag the first card's drag handle down by one slot height in a single gesture.
    final firstHandle = find.byIcon(Icons.drag_indicator_rounded).first;
    await tester.drag(firstHandle, const Offset(0, 90));
    await tester.pumpAndSettle();

    expect(vm.inputFiles.map((f) => f.fileName).toList(), [
      'part_b.mp4',
      'part_a.mp4',
    ]);
  });

  testWidgets(
      'Missing FFmpeg hides red banner, shows clickable chip that opens Download FFmpeg in Settings',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final vm = HettatViewModel(
      repository: VideoRepository(
        ffmpegService: _StubFfmpegService(ready: false),
      ),
    );
    await vm.recheckTools();

    await tester.pumpWidget(HettatApp(viewModel: vm));
    await tester.pumpAndSettle();

    // Red banner removed
    expect(
      find.textContaining('ffmpeg / ffprobe were not found'),
      findsNothing,
    );

    // Clicking the FFmpeg Missing chip opens Settings with Download FFmpeg CTA
    expect(find.text('FFmpeg Missing'), findsOneWidget);
    await tester.tap(find.text('FFmpeg Missing'));
    await tester.pumpAndSettle();

    expect(find.text('FFmpeg or FFprobe Missing'), findsOneWidget);
    expect(find.text('Download FFmpeg'), findsOneWidget);
  });

  testWidgets(
      'Settings shortcut (Ctrl+, / Cmd+,) opens Settings without stacking duplicate dialogs',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final vm = HettatViewModel(
      repository: VideoRepository(ffmpegService: _StubFfmpegService()),
    );

    await tester.pumpWidget(HettatApp(viewModel: vm));
    await tester.pumpAndSettle();

    final modifier = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;

    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();

    expect(find.text('FFmpeg Engine'), findsOneWidget);

    // Triggering shortcut again while Settings is open does not stack another dialog
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();

    expect(find.text('FFmpeg Engine'), findsOneWidget);
  });
}
