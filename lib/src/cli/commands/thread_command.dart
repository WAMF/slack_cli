import 'package:dart_slack/src/cli/commands/authenticated_command.dart';
import 'package:dart_slack/src/models/models.dart';
import 'package:dart_slack/src/slack.dart';
import 'package:mason_logger/mason_logger.dart';
import 'package:meta/meta.dart';

/// `dart_slack thread --channel <id> --ts <ts>`
///
/// Shows thread replies for a message.
class ThreadCommand extends AuthenticatedCommand {
  /// Creates a [ThreadCommand].
  new({required super.logger, super.credentialsStore, super.httpClient}) {
    argParser
      ..addOption(
        'channel',
        abbr: 'c',
        help: 'The channel ID containing the thread.',
        mandatory: true,
      )
      ..addOption('ts', help: 'The thread parent timestamp.', mandatory: true);
  }

  @override
  String get description => 'Show replies in a message thread.';

  @override
  String get name => 'thread';

  @override
  Future<int> runAuthenticated(Slack slack) async {
    final channel = argResults!['channel'] as String;
    final ts = argResults!['ts'] as String;
    String? cursor;
    SlackMessage? root;
    final replies = <SlackMessage>[];

    do {
      final page = await slack.conversationsReplies(
        channel: channel,
        ts: ts,
        cursor: cursor,
      );

      for (final message in page.items) {
        // The root/parent message is repeated on every page. Keep only the
        // first copy; the pages can arrive in any order.
        if (message.ts == ts) {
          root ??= message;
          continue;
        }
        replies.add(message);
      }

      cursor = page.nextCursor;
    } while (cursor != null);

    // The root prints once, first, so a thin wake still delivers the root
    // context. Replies print in ascending ts order across all pages, so the
    // last line is always the newest reply (WAMF/WAAF_DigitalWorkforce#10321).
    if (root case final rootMessage?) {
      logger.info(_format(rootMessage));
    }
    replies.sort((a, b) => compareTs(a.ts, b.ts));
    for (final message in replies) {
      logger.info(_format(message));
    }

    if (replies.isEmpty) {
      logger
        ..info('(no replies yet)')
        ..info(
          'Context may be in channel history: dart_slack history -c $channel',
        );
    }

    return ExitCode.success.code;
  }
}

String _format(SlackMessage message) =>
    '[${message.ts}] <${message.user ?? 'unknown'}> ${message.text}'
    '${message.attachmentSuffix}';

/// Compares two Slack timestamps (`"<seconds>.<microseconds>"`) in numeric
/// order, not string order, so sorting works across every digit width.
@visibleForTesting
int compareTs(String a, String b) {
  final aParts = a.split('.');
  final bParts = b.split('.');
  final aSeconds = int.tryParse(aParts[0]) ?? 0;
  final bSeconds = int.tryParse(bParts[0]) ?? 0;
  if (aSeconds != bSeconds) return aSeconds.compareTo(bSeconds);
  // Compare the fractional part lexicographically after padding to a fixed
  // width; Slack always sends six digits, padding keeps malformed values safe.
  final aFraction = aParts.length > 1 ? aParts[1].padRight(6, '0') : '';
  final bFraction = bParts.length > 1 ? bParts[1].padRight(6, '0') : '';
  return aFraction.compareTo(bFraction);
}
