import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/spendwise_components.dart';
import '../onboarding/onboarding_screen.dart';
import '../shell/spendwise_view_model.dart';
import '../tour/spotlight.dart';
import 'help_figures.dart';
import 'help_topics.dart';

/// The manual.
///
/// An index rather than a book: help is scanned by somebody mildly annoyed
/// who wants one answer, not read front to back.
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final topics = helpTopics(viewModel);
    return Scaffold(
      appBar: AppBar(
        title: const Text('How SpendWise works'),
        actions: [
          CopyPromptButton(
            dense: true,
            title: 'The whole guide',
            brief: [
              for (final topic in topics) '## ${topic.title}\n${topic.brief}',
            ].join('\n\n'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          10,
          SpendWiseTheme.gutter,
          40 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        children: [
          SettingsGroup(
            children: [
              for (final topic in topics)
                SettingsRow(
                  icon: topic.glyph,
                  title: topic.title,
                  detail: topic.summary,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => _TopicScreen(topic: topic),
                    ),
                  ),
                ),
            ],
          ),
          SettingsGroup(
            title: 'Rather be shown',
            children: [
              SettingsRow(
                icon: Icons.near_me_outlined,
                title: 'Show me around the app',
                // Asked for, not sprung on anyone. A tour someone chose from
                // a list is the one that gets finished.
                onTap: () => walkthroughRequested.value++,
              ),
              SettingsRow(
                icon: Icons.replay_rounded,
                title: 'Replay the introduction',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (routeContext) => OnboardingScreen(
                      viewModel: viewModel,
                      // Replayed, not repeated: finishing here closes the
                      // screen rather than marking first run complete again.
                      onDone: () => Navigator.pop(routeContext),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TopicScreen extends StatelessWidget {
  const _TopicScreen({required this.topic});

  final HelpTopic topic;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(topic.title)),
    body: ListView(
      padding: EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        10,
        SpendWiseTheme.gutter,
        40 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      children: [
        ...topic.body(),
        const SizedBox(height: 14),
        // The app has no network and never will, so the most useful thing it
        // can do with a question is hand you a well-formed version of it.
        CopyPromptButton(title: topic.title, brief: topic.brief),
      ],
    ),
  );
}
