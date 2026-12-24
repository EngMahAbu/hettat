import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hettat/core/utils/formatters.dart';
import 'package:hettat/domain/models/console_log_entry.dart';
import 'package:hettat/ui/features/workspace/view_models/hettat_view_model.dart';

class ConsoleDrawer extends StatefulWidget {
  const ConsoleDrawer({super.key, required this.viewModel});

  final HettatViewModel viewModel;

  @override
  State<ConsoleDrawer> createState() => _ConsoleDrawerState();
}

class _ConsoleDrawerState extends State<ConsoleDrawer> {
  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();

  double _height = 230.0;
  double _lastComfortableHeight = 230.0;
  bool _isResizing = false;

  static const double _closeThreshold = 75.0;
  static const double _minComfortableHeight = 120.0;

  @override
  void dispose() {
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ConsoleDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.viewModel.isConsoleOpen && _height < _minComfortableHeight) {
      _height = _lastComfortableHeight;
    }
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_verticalController.hasClients) {
        _verticalController.jumpTo(
          _verticalController.position.maxScrollExtent,
        );
      }
    });
  }

  Color _colorForLevel(LogLevel level, bool isDark) {
    if (isDark) {
      switch (level) {
        case LogLevel.command:
          return const Color(0xFF38BDF8);
        case LogLevel.warning:
          return const Color(0xFFFBBF24);
        case LogLevel.error:
          return const Color(0xFFF87171);
        case LogLevel.success:
          return const Color(0xFF34D399);
        case LogLevel.info:
          return const Color(0xFFE2E8F0);
        case LogLevel.output:
          return const Color(0xFF94A3B8);
      }
    } else {
      switch (level) {
        case LogLevel.command:
          return const Color(0xFF0369A1);
        case LogLevel.warning:
          return const Color(0xFFB45309);
        case LogLevel.error:
          return const Color(0xFFDC2626);
        case LogLevel.success:
          return const Color(0xFF047857);
        case LogLevel.info:
          return const Color(0xFF0F172A);
        case LogLevel.output:
          return const Color(0xFF475569);
      }
    }
  }

  String _prefixForLevel(LogLevel level) {
    switch (level) {
      case LogLevel.command:
        return r'$ ';
      case LogLevel.warning:
        return '[WARN] ';
      case LogLevel.error:
        return '[ERR]  ';
      case LogLevel.success:
        return '[OK]   ';
      case LogLevel.info:
        return '[INFO] ';
      case LogLevel.output:
        return '       ';
    }
  }

  Widget _buildLogRow(
    ConsoleLogEntry entry,
    bool isDark,
    bool wordWrap,
  ) {
    final timestampColor =
        isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8);
    final levelColor = _colorForLevel(entry.level, isDark);

    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Text.rich(
        TextSpan(
          style: const TextStyle(
            fontFamily: 'monospace',
            fontFamilyFallback: [
              'SF Mono',
              'Menlo',
              'Consolas',
              'Liberation Mono',
              'Courier New',
            ],
            fontSize: 12,
            height: 1.35,
          ),
          children: [
            TextSpan(
              text: '${Formatters.timestamp(entry.timestamp)} ',
              style: TextStyle(color: timestampColor),
            ),
            TextSpan(
              text: _prefixForLevel(entry.level),
              style: TextStyle(
                color: levelColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(
              text: entry.message,
              style: TextStyle(color: levelColor),
            ),
          ],
        ),
        softWrap: wordWrap,
        overflow: wordWrap ? TextOverflow.clip : TextOverflow.visible,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final logs = vm.logs;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final bodyBg = isDark ? const Color(0xFF090E1A) : const Color(0xFFF1F5F9);
    final headerBg = isDark ? const Color(0xFF111827) : const Color(0xFFE2E8F0);
    final headerText =
        isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A);
    final iconColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
    final gripColor =
        isDark ? const Color(0xFF475569) : const Color(0xFF94A3B8);

    final maxHeight =
        math.max(240.0, MediaQuery.sizeOf(context).height * 0.72);
    final effectiveHeight = _height.clamp(0.0, maxHeight);
    final willCloseOnRelease = _isResizing && effectiveHeight < _closeThreshold;

    return AnimatedSize(
      duration: _isResizing
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      child: !vm.isConsoleOpen
          ? const SizedBox.shrink()
          : Container(
              height: effectiveHeight,
              decoration: BoxDecoration(
                color: bodyBg,
                border: Border(
                  top: BorderSide(
                    color: willCloseOnRelease
                        ? scheme.error
                        : _isResizing
                            ? scheme.primary
                            : scheme.outlineVariant.withValues(alpha: 0.45),
                    width: _isResizing ? 1.5 : 1,
                  ),
                ),
              ),
              child: Column(
                children: [
                  // Draggable resize handle (drag below 75px to snap closed like VS Code)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeRow,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart: (_) =>
                          setState(() => _isResizing = true),
                      onVerticalDragUpdate: (details) {
                        setState(() {
                          _height =
                              (_height - details.delta.dy).clamp(0.0, maxHeight);
                          if (_height >= _minComfortableHeight) {
                            _lastComfortableHeight = _height;
                          }
                        });
                      },
                      onVerticalDragEnd: (_) {
                        final shouldClose = _height < _closeThreshold;
                        setState(() {
                          _isResizing = false;
                          if (shouldClose) {
                            _height = _lastComfortableHeight;
                          } else if (_height < _minComfortableHeight) {
                            _height = _minComfortableHeight;
                            _lastComfortableHeight = _minComfortableHeight;
                          }
                        });
                        if (shouldClose) {
                          vm.closeConsole();
                        }
                      },
                      onVerticalDragCancel: () =>
                          setState(() => _isResizing = false),
                      child: Container(
                        height: 8,
                        color: headerBg,
                        alignment: Alignment.center,
                        child: Container(
                          width: 40,
                          height: 3,
                          decoration: BoxDecoration(
                            color: willCloseOnRelease
                                ? scheme.error
                                : _isResizing
                                    ? scheme.primary
                                    : gripColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Header bar (only show if tall enough while dragging)
                  if (effectiveHeight >= 44)
                    Container(
                      height: 34,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      color: headerBg,
                      child: Row(
                        children: [
                          Icon(
                            Icons.terminal_rounded,
                            size: 16,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            willCloseOnRelease
                                ? 'Release to close console'
                                : 'FFmpeg Console (${logs.length})',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: willCloseOnRelease
                                  ? scheme.error
                                  : headerText,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            tooltip: vm.consoleWordWrap
                                ? 'Disable line wrap'
                                : 'Enable line wrap',
                            icon: Icon(
                              Icons.wrap_text_rounded,
                              size: 16,
                              color: vm.consoleWordWrap
                                  ? scheme.primary
                                  : iconColor,
                            ),
                            onPressed: vm.toggleConsoleWordWrap,
                          ),
                          IconButton(
                            tooltip: 'Copy all logs',
                            icon: Icon(Icons.copy_rounded,
                                size: 15, color: iconColor),
                            onPressed: logs.isEmpty
                                ? null
                                : () {
                                    final text = logs
                                        .map((e) =>
                                            '${Formatters.timestamp(e.timestamp)} ${_prefixForLevel(e.level)}${e.message}')
                                        .join('\n');
                                    Clipboard.setData(
                                      ClipboardData(text: text),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Console log copied'),
                                        duration: Duration(seconds: 2),
                                      ),
                                    );
                                  },
                          ),
                          IconButton(
                            tooltip: 'Clear logs',
                            icon: Icon(Icons.delete_outline_rounded,
                                size: 16, color: iconColor),
                            onPressed: logs.isEmpty ? null : vm.clearLogs,
                          ),
                          IconButton(
                            tooltip: 'Hide console',
                            icon: Icon(Icons.keyboard_arrow_down_rounded,
                                size: 18, color: iconColor),
                            onPressed: vm.closeConsole,
                          ),
                        ],
                      ),
                    ),

                  // Log body
                  if (effectiveHeight >= 60)
                    Expanded(
                      child: logs.isEmpty
                          ? Center(
                              child: Text(
                                'No output yet. Commands and FFmpeg logs appear here.',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontFamilyFallback: const [
                                    'SF Mono',
                                    'Menlo',
                                    'Consolas',
                                    'Liberation Mono',
                                    'Courier New',
                                  ],
                                  fontSize: 12,
                                  color: iconColor,
                                ),
                              ),
                            )
                          : SelectionArea(
                              child: vm.consoleWordWrap
                                  ? Scrollbar(
                                      controller: _verticalController,
                                      child: ListView.builder(
                                        controller: _verticalController,
                                        padding: const EdgeInsets.all(10),
                                        itemCount: logs.length,
                                        itemBuilder: (context, index) =>
                                            _buildLogRow(
                                          logs[index],
                                          isDark,
                                          true,
                                        ),
                                      ),
                                    )
                                  : Scrollbar(
                                      controller: _horizontalController,
                                      thumbVisibility: true,
                                      notificationPredicate: (n) =>
                                          n.depth == 0,
                                      child: SingleChildScrollView(
                                        controller: _horizontalController,
                                        scrollDirection: Axis.horizontal,
                                        child: IntrinsicWidth(
                                          child: Scrollbar(
                                            controller: _verticalController,
                                            child: SingleChildScrollView(
                                              controller: _verticalController,
                                              padding:
                                                  const EdgeInsets.all(10),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  for (final entry in logs)
                                                    _buildLogRow(
                                                      entry,
                                                      isDark,
                                                      false,
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                    ),
                ],
              ),
            ),
    );
  }
}
