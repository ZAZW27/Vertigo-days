import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:remah/core/theme/remah_theme.dart';
import 'package:remah/core/ui/remah_motion.dart';

class _TutorialStep {
  const _TutorialStep({
    required this.title,
    required this.body,
    required this.assetPath,
    this.showCopyLink = false,
  });

  final String title;
  final String body;
  final String assetPath;
  final bool showCopyLink;
}

const List<_TutorialStep> _kSteps = [
  _TutorialStep(
    title: '1. Sign in & create a key',
    body:
        'Open aistudio.google.com in your browser and sign in with your Google account. Tap "API Keys" on the left, then tap "Create API key" on the top right.',
    assetPath: 'assets/tutorial/step_1.webp',
    showCopyLink: true,
  ),
  _TutorialStep(
    title: '2. Name your key',
    body:
        'Give it a simple name (like "Vertigo"), leave "Default Gemini Project" selected, and tap "Create key".',
    assetPath: 'assets/tutorial/step_2.webp',
  ),
  _TutorialStep(
    title: '3. Copy your API key',
    body:
        'Tap "Copy key" at the bottom right. Keep this key private — never share it or post it publicly.',
    assetPath: 'assets/tutorial/step_3.webp',
  ),
  _TutorialStep(
    title: '4. Paste it in Vertigo',
    body:
        'Back in Vertigo Settings, tap the API key field, paste your copied key, and tap "Change" (or "Save"). Vertigo auto-detects Gemini, Claude, GPT, Groq, and more.',
    assetPath: 'assets/tutorial/step_4.webp',
  ),
  _TutorialStep(
    title: '5. Pick a model & tap Check',
    body:
        'Select a fast free-tier model (like gemini-3.5-flash-lite) and tap "Check" to confirm everything works!',
    assetPath: 'assets/tutorial/step_5.webp',
  ),
];

Future<void> showApiKeyTutorialModal(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => const _ApiKeyTutorialModal(),
  );
}

class _ApiKeyTutorialModal extends StatefulWidget {
  const _ApiKeyTutorialModal();

  @override
  State<_ApiKeyTutorialModal> createState() => _ApiKeyTutorialModalState();
}

class _ApiKeyTutorialModalState extends State<_ApiKeyTutorialModal> {
  final PageController _pageController = PageController();
  int _page = 0;
  bool _copiedLink = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goTo(int index) {
    _pageController.animateToPage(
      index.clamp(0, _kSteps.length - 1),
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _copyStudioLink() async {
    await Clipboard.setData(
      const ClipboardData(text: 'https://aistudio.google.com/apikey'),
    );
    HapticFeedback.selectionClick();
    if (!mounted) return;
    setState(() => _copiedLink = true);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copiedLink = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _page == _kSteps.length - 1;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.84,
      ),
      decoration: const BoxDecoration(
        color: RemahColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: RemahColors.onSurface40,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'How to get a free API key',
                          style: RemahTypography.title.copyWith(
                            color: RemahColors.onSurface,
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Step ${_page + 1} of ${_kSteps.length} · Swipe or tap Next',
                          style: RemahTypography.caption.copyWith(
                            color: RemahColors.onSurface72,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: RemahColors.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 390,
              child: PageView.builder(
                controller: _pageController,
                itemCount: _kSteps.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, index) {
                  final step = _kSteps[index];
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: RemahColors.text.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: RemahColors.onSurface14,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.asset(
                                step.assetPath,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          step.title,
                          style: RemahTypography.bodyStrong.copyWith(
                            color: RemahColors.accent,
                            fontSize: 15.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          step.body,
                          style: RemahTypography.body.copyWith(
                            color: RemahColors.onSurface,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        if (step.showCopyLink) ...[
                          const SizedBox(height: 10),
                          RemahTapScale(
                            onTap: _copyStudioLink,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: RemahColors.onSurface14,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _copiedLink
                                        ? Icons.check_rounded
                                        : Icons.copy_rounded,
                                    size: 14,
                                    color: RemahColors.accent,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _copiedLink
                                        ? 'Copied aistudio.google.com/apikey'
                                        : 'Copy aistudio.google.com/apikey',
                                    style: RemahTypography.caption.copyWith(
                                      color: RemahColors.onSurface,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            // Dot indicators
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(_kSteps.length, (i) {
                final active = i == _page;
                return AnimatedContainer(
                  duration: RemahMotion.fast,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: active ? 20 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color:
                        active ? RemahColors.accent : RemahColors.onSurface40,
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Row(
                children: [
                  if (_page > 0)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _goTo(_page - 1),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: RemahColors.onSurface,
                          side: const BorderSide(
                            color: RemahColors.onSurface40,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text('Back'),
                      ),
                    ),
                  if (_page > 0) const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ElevatedButton(
                      onPressed: isLast
                          ? () => Navigator.of(context).pop()
                          : () => _goTo(_page + 1),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: RemahColors.accent,
                        foregroundColor: RemahColors.text,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: Text(isLast ? 'Got it' : 'Next step'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
