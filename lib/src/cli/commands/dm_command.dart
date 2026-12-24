import 'dart:io';

import 'package:dart_slack/src/cli/commands/authenticated_command.dart';
import 'package:dart_slack/src/cli/message_text_input.dart';
import 'package:dart_slack/src/slack.dart';
import 'package:dart_slack/src/slack_api/slack_api_client.dart';
import 'package:mason_logger/mason_logger.dart';

/// `dart_slack dm --user <id> --text-file <path> [--file <path>]`
///
/// The message text comes from exactly one of `--text`, `--text-file` or
/// `--text-stdin`. `--file` attaches a file and is a different option.
///
/// Sends a direct message to a Slack user. A text DM prints its `ts` and,
/// on the next line, its `Permalink: <url>`.
class DmCommand extends AuthenticatedCommand with MessageTextCommand {
  /// Creates a [DmCommand].
  new({required super.logger, super.credentialsStore, super.httpClient}) {
    argParser
      ..addOption(
        'user',
        abbr: 'u',
        help: 'The user ID to message.',
        mandatory: true,
      )
      ..addOption('file', abbr: 'f', help: 'Path to a local file to attach.');
    addMessageTextOptions(argParser, help: 'The message text.');
  }

  @override
  String get description => 'Send a direct message to a Slack user.';

  @override
  String get name => 'dm';

  @override
  Future<int> runAuthenticated(Slack slack) async {
    final user = argResults!['user'] as String;
    final filePath = argResults!['file'] as String?;

    if (filePath != null) {
      if (!File(filePath).existsSync()) {
        logger.err('File not found: $filePath');
        return ExitCode.noInput.code;
      }
      final channel = await slack.openDirectMessage(user: user);
      final filename = await slack.uploadFile(
        channel: channel,
        path: filePath,
        comment: messageText,
      );
      logger.success('File "$filename" sent to $user.');
      return ExitCode.success.code;
    }

    final message = await slack.postMessage(channel: user, text: messageText);
    logger.success('DM sent to $user (ts: ${message.ts}).');
    // The DM is already delivered, so a failed permalink lookup is a
    // warning, not a failed command: a caller that retries on failure
    // would otherwise send the DM twice.
    try {
      final permalink = await slack.getPermalink(
        channel: message.channel,
        ts: message.ts,
      );
      logger.info('Permalink: $permalink');
    } on Exception catch (error) {
      final reason = error is SlackApiException ? error.error : '$error';
      logger.warn('Permalink unavailable: $reason');
    }
    return ExitCode.success.code;
  }
}
