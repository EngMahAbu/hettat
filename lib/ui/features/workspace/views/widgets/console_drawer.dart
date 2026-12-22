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
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ConsoleDrawer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  Color _colorForLevel(LogLevel level) {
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

  @override
  Widget build(BuildContext context) {
    final vm = widget.viewModel;
    final logs = vm.logs;

    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      child: !vm.isConsoleOpen
          ? const SizedBox.shrink()
          : Container(
              height: 230,
              decoration: BoxDecoration(
                color: const Color(0xFF090E1A),
                border: Border(
                  top: BorderSide(
                    color: Theme.of(context)
                        .colorScheme
                        .outlineVariant
                        .withValues(alpha: 0.4),
                  ),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    color: const Color(0xFF111827),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.terminal_rounded,
                          size: 16,
                          color: Color(0xFF38BDF8),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'FFmpeg Console (${logs.length})',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Copy all logs',
                          icon: const Icon(Icons.copy_rounded,
                              size: 15, color: Color(0xFF94A3B8)),
                          onPressed: logs.isEmpty
                              ? null
                              : () {
                                  final text = logs
                                      .map((e) =>
                                          '${Formatters.timestamp(e.timestamp)} ${_prefixForLevel(e.level)}${e.message}')
                                      .join('\n');
                                  Clipboard.setData(ClipboardData(text: text));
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
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 16, color: Color(0xFF94A3B8)),
                          onPressed: logs.isEmpty ? null : vm.clearLogs,
                        ),
                        IconButton(
                          tooltip: 'Hide console',
                          icon: const Icon(Icons.keyboard_arrow_down_rounded,
                              size: 18, color: Color(0xFF94A3B8)),
                          onPressed: vm.toggleConsole,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: logs.isEmpty
                        ? const Center(
                            child: Text(
                              'No output yet. Commands and FFmpeg logs appear here.',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          )
                        : SelectionArea(
                            child: ListView.builder(
                              controller: _scrollController,
                              padding: const EdgeInsets.all(10),
                              itemCount: logs.length,
                              itemBuilder: (context, index) {
                                final entry = logs[index];
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 3),
                                  child: Text.rich(
                                    TextSpan(
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 12,
                                        height: 1.35,
                                      ),
                                      children: [
                                        TextSpan(
                                          text:
                                              '${Formatters.timestamp(entry.timestamp)} ',
                                          style: const TextStyle(
                                            color: Color(0xFF475569),
                                          ),
                                        ),
                                        TextSpan(
                                          text: _prefixForLevel(entry.level),
                                          style: TextStyle(
                                            color: _colorForLevel(entry.level),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        TextSpan(
                                          text: entry.message,
                                          style: TextStyle(
                                            color: _colorForLevel(entry.level),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}
