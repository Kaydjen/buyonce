import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/kit_tokens.dart';
import '../home/home_notice.dart';
import '../kit/kit_notice.dart';
import '../kit/kit_page_header.dart';

/// A full page of the menu: the header, the body and the short notices, which the
/// main screen under it cannot show.
class PageShell extends ConsumerWidget {
  const PageShell({super.key, required this.title, required this.body});

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = ref.watch(homeNoticeProvider);
    return Scaffold(
      backgroundColor: context.kit.ground,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KitPageHeader(
                  title: title,
                  backLabel: MaterialLocalizations.of(context)
                      .backButtonTooltip,
                ),
                Expanded(child: body),
              ],
            ),
            KitNoticeSlot(
              bottom: 16,
              notice: notice == null
                  ? null
                  : KitNotice(
                      text: notice.text,
                      actionLabel: notice.actionLabel,
                      onAction: ref.read(homeNoticeProvider.notifier).act,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The quiet middle of a page that has nothing to list yet.
class PageMessage extends StatelessWidget {
  const PageMessage(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final kit = context.kit;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: kit.body.copyWith(color: kit.muted),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}
