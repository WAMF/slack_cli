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
/// Sends a direct message to a Slack user.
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
    final String link;
    try {
      link = await slack.getPermalink(
        channel: message.channel,
        messageTs: message.ts,
      );
    } on Exception catch (error) {
      // The DM is already sent. Do not report a failure that did not happen.
      final reason = error is SlackApiException ? error.error : '$error';
      logger
        ..warn('Could not get the message link: $reason')
        ..success('DM sent to $user (ts: ${message.ts}).');
      return ExitCode.success.code;
    }
    logger.success('DM sent to $user (ts: ${message.ts}, link: $link).');
    return ExitCode.success.code;
  }
}
