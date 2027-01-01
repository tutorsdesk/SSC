import 'package:flutter/material.dart';

import '../theme/design_tokens.dart';
import '../widgets/td_ui.dart';
import 'more_screen.dart';
import 'papers_library_screen.dart';
import 'results_tab_screen.dart';
import 'teacher_home_screen.dart';

/// The four-tab workspace: Home · Papers · Results · More.
///
/// One shell, two shapes — a bottom bar on a phone, a slim left rail on a
/// Windows desktop — so a teacher moving from phone to laptop finds the same
/// four doors in the same order. Every tab keeps its own state, which is why
/// the pages sit in an [IndexedStack] instead of being rebuilt on each tap.
class WorkspaceShell extends StatefulWidget {
  /// Opens the shell on a specific tab (0 Home, 1 Papers, 2 Results, 3 More).
  final int initialIndex;

  const WorkspaceShell({super.key, this.initialIndex = 0});

  @override
  State<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends State<WorkspaceShell> {
  late int _index = widget.initialIndex.clamp(0, 3).toInt();

  late final List<Widget> _pages = <Widget>[
    // Home is the one tab that switches tabs itself (See all → Papers).
    TeacherHomeScreen(embedded: true, onNavigate: _select),
    const PapersLibraryScreen(embedded: true),
    const ResultsTabScreen(),
    const MoreTabScreen(),
  ];

  void _select(int index) {
    if (!mounted || index == _index) return;
    setState(() => _index = index.clamp(0, 3).toInt());
  }

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 900;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (desktop) TdSideRail(index: _index, onTap: _select),
            Expanded(
              child: SafeArea(
                top: false,
                bottom: !desktop,
                child: IndexedStack(
                  index: _index,
                  children: [
                    for (var i = 0; i < _pages.length; i++)
                      // Tabs refresh on the visible transition (Results reloads
                      // the history the moment it is shown again).
                      TdTabScope(visible: i == _index, child: _pages[i]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar:
          desktop ? null : TdBottomBar(index: _index, onTap: _select),
    );
  }
}
