import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:dart_slack/src/auth/credentials_store.dart';
import 'package:dart_slack/src/cli/commands/authenticated_command.dart';
import 'package:dart_slack/src/slack.dart';
import 'package:dart_slack/src/slack_api/slack_api_client.dart';
import 'package:http/http.dart' as http;
import 'package:mason_logger/mason_logger.dart';

/// `dart_slack files <download>`
///
/// Groups the operations on files attached to Slack messages.
class FilesCommand extends Command<int> {
  /// Creates a [FilesCommand] and registers its subcommands.
  new({
    required Logger logger,
    CredentialsStore? credentialsStore,
    http.Client? httpClient,
  }) {
    addSubcommand(
      FilesDownloadCommand(
        logger: logger,
        credentialsStore: credentialsStore,
        httpClient: httpClient,
      ),
    );
  }

  @override
  String get description => 'Download files attached to Slack messages.';

  @override
  String get name => 'files';
}

/// `dart_slack files download <file-id> [--out <dir>]`
///
/// Saves a message attachment to disk. The file ID is the `F...` value that
/// `history` and `thread` print in `[attachment: name (F...)]`.
class FilesDownloadCommand extends AuthenticatedCommand {
  /// Creates a [FilesDownloadCommand].
  new({required super.logger, super.credentialsStore, super.httpClient}) {
    argParser.addOption(
      'out',
      abbr: 'o',
      help:
          'Directory to save the file in. It is created when missing. '
          'Defaults to the current directory.',
      defaultsTo: '.',
    );
  }

  @override
  String get description => 'Download a message attachment by file ID.';

  @override
  String get name => 'download';

  @override
  String get invocation => 'dart_slack files download <file-id> [--out <dir>]';

  @override
  int? validateArguments() {
    if (argResults!.rest.length != 1) {
      logger.err('Give exactly one file ID, for example F0123ABC.');
      return ExitCode.usage.code;
    }
    return null;
  }

  @override
  Future<int> runAuthenticated(Slack slack) async {
    final fileId = argResults!.rest.single;
    final SlackDownloadedFile? downloaded;
    try {
      downloaded = await slack.downloadFile(fileId: fileId);
    } on SlackApiException catch (e) {
      if (e.error != 'not_authorized') rethrow;
      logger.err(
        'Slack refused the download of $fileId. '
        "Check that the token has the 'files:read' scope.",
      );
      return ExitCode.noPerm.code;
    }
    if (downloaded == null) {
      logger.err('File $fileId has no downloadable content.');
      return ExitCode.unavailable.code;
    }

    final dir = Directory(argResults!['out'] as String);
    final path = '${dir.path}/${fileId}_${safeFileName(downloaded.file.name)}';
    try {
      dir.createSync(recursive: true);
      File(path).writeAsBytesSync(downloaded.bytes);
    } on FileSystemException catch (e) {
      logger.err('Failed to write file: $path (${e.message})');
      return ExitCode.cantCreate.code;
    }

    final type = downloaded.file.mimetype ?? 'unknown type';
    logger
      ..success(
        'Saved ${downloaded.file.name} ($type, '
        '${downloaded.bytes.length} bytes)',
      )
      ..info(path);
    return ExitCode.success.code;
  }

  /// Reduces a Slack file [name] to a single safe path segment, so a name
  /// such as `../../.bashrc` cannot write outside the output directory.
  static String safeFileName(String name) {
    final base = name.split(RegExp(r'[/\\]')).last;
    final cleaned = base.replaceAll(RegExp(r'[^\w.\- ]'), '_').trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return 'file';
    return cleaned;
  }
}
