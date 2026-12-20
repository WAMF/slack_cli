import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:cli_completion/cli_completion.dart';
import 'package:dart_slack/src/cli/commands/commands.dart';
import 'package:dart_slack/src/cli/version.dart';
import 'package:mason_logger/mason_logger.dart';

const executableName = 'dart_slack';
const description =
    'A CLI for reading and writing messages, browsing channels, '
    'and looking up users in Slack.';

/// {@template dart_slack_command_runner}
/// A [CommandRunner] for the CLI.
///
/// ```bash
/// $ dart_slack --version
/// ```
/// {@endtemplate}
class DartSlackCommandRunner extends CompletionCommandRunner<int> {
  /// {@macro dart_slack_command_runner}
  new({Logger? logger})
    : _logger = logger ?? Logger(),
      super(executableName, description) {
    // Add root options and flags
    argParser
      ..addFlag(
        'version',
        abbr: 'v',
        negatable: false,
        help: 'Print the current version.',
      )
      ..addFlag(
        'verbose',
        help: 'Noisy logging, including all shell commands executed.',
      );

    // Add sub commands
    addCommand(AuthCommand(logger: _logger));
    addCommand(CanvasCommand(logger: _logger));
    addCommand(ChannelsCommand(logger: _logger));
    addCommand(ConfigureCommand(logger: _logger));
    addCommand(DeleteCommand(logger: _logger));
    addCommand(DmCommand(logger: _logger));
    addCommand(EditCommand(logger: _logger));
    addCommand(FilesCommand(logger: _logger));
    addCommand(HistoryCommand(logger: _logger));
    addCommand(InfoCommand(logger: _logger));
    addCommand(LoginCommand(logger: _logger));
    addCommand(LogoutCommand(logger: _logger));
    addCommand(MembersCommand(logger: _logger));
    addCommand(ReplyCommand(logger: _logger));
    addCommand(SearchCommand(logger: _logger));
    addCommand(SendCommand(logger: _logger));
    addCommand(StatusCommand(logger: _logger));
    addCommand(StreamCommand(logger: _logger));
    addCommand(ThreadCommand(logger: _logger));
    addCommand(UsersCommand(logger: _logger));
    addCommand(WatchCommand(logger: _logger));
    addCommand(WhoisCommand(logger: _logger));
  }

  @override
  void printUsage() => _logger.info(usage);

  final Logger _logger;

  @override
  Future<int> run(Iterable<String> args) async {
    try {
      final topLevelResults = parse(args);
      if (topLevelResults['verbose'] == true) {
        _logger.level = Level.verbose;
      }
      return await runCommand(topLevelResults) ?? ExitCode.success.code;
    } on FormatException catch (e, stackTrace) {
      // On format errors, show the commands error message, root usage and
      // exit with an error code
      _logger
        ..err(e.message)
        ..err('$stackTrace')
        ..info('')
        ..info(usage);
      return ExitCode.usage.code;
    } on UsageException catch (e) {
      // On usage errors, show the commands usage message and
      // exit with an error code
      _logger
        ..err(e.message)
        ..info('')
        ..info(e.usage);
      return ExitCode.usage.code;
    }
  }

  @override
  Future<int?> runCommand(ArgResults topLevelResults) async {
    // Fast track completion command
    if (topLevelResults.command?.name == 'completion') {
      await super.runCommand(topLevelResults);
      return ExitCode.success.code;
    }

    // Verbose logs
    _logger
      ..detail('Argument information:')
      ..detail('  Top level options:');
    for (final option in topLevelResults.options) {
      if (topLevelResults.wasParsed(option)) {
        _logger.detail('  - $option: ${topLevelResults[option]}');
      }
    }
    if (topLevelResults.command != null) {
      final commandResult = topLevelResults.command!;
      _logger
        ..detail('  Command: ${commandResult.name}')
        ..detail('    Command options:');
      for (final option in commandResult.options) {
        if (commandResult.wasParsed(option)) {
          _logger.detail('    - $option: ${commandResult[option]}');
        }
      }
    }

    // Run the command or show version
    final int? exitCode;
    if (topLevelResults['version'] == true) {
      _logger.info(packageVersion);
      exitCode = ExitCode.success.code;
    } else {
      _checkMandatoryOptions(topLevelResults);
      exitCode = await super.runCommand(topLevelResults);
    }

    return exitCode;
  }

  /// Throws a [UsageException] when the chosen command misses a mandatory
  /// option.
  ///
  /// `package:args` does not reject a missing `mandatory: true` option when
  /// it parses. It throws an `ArgumentError` later, when the command reads
  /// the option, and that error reached the user as a Dart stack trace. This
  /// check runs before any command starts, so the user gets the command
  /// usage and exit code 64, and no credential is read first. See issue #42.
  void _checkMandatoryOptions(ArgResults topLevelResults) {
    // `dart_slack --help <command>` also prints the command usage.
    if (topLevelResults.flag('help')) return;
    var results = topLevelResults.command;
    var available = commands;
    while (results != null) {
      final command = available[results.name];
      if (command == null) return;
      // `--help` prints the usage. A missing option must not block it.
      if (results.options.contains('help') && results.flag('help')) return;
      for (final option in command.argParser.options.values) {
        if (option.mandatory && !results.wasParsed(option.name)) {
          command.usageException('Option ${option.name} is mandatory.');
        }
      }
      available = command.subcommands;
      results = results.command;
    }
  }
}
