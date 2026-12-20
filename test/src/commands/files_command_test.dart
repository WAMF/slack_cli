import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:dart_slack/src/auth/credentials.dart';
import 'package:dart_slack/src/auth/credentials_store.dart';
import 'package:dart_slack/src/cli/commands/files_command.dart';
import 'package:http/http.dart' as http;
import 'package:mason_logger/mason_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockLogger extends Mock implements Logger;

class _MockCredentialsStore extends Mock implements CredentialsStore;

class _MockHttpClient extends Mock implements http.Client;

void main() {
  group('FilesCommand', () {
    late _MockLogger logger;
    late _MockCredentialsStore credentialsStore;
    late _MockHttpClient httpClient;
    late CommandRunner<int> runner;
    late Directory outDir;

    const credentials = Credentials(accessToken: 'xoxp-test', userId: 'U1');
    const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a];

    setUpAll(() {
      registerFallbackValue(Uri.parse('https://example.com'));
    });

    setUp(() {
      logger = _MockLogger();
      credentialsStore = _MockCredentialsStore();
      httpClient = _MockHttpClient();
      outDir = Directory.systemTemp.createTempSync('files_download');
      addTearDown(() => outDir.deleteSync(recursive: true));

      when(() => logger.success(any())).thenReturn(null);
      when(() => logger.info(any())).thenReturn(null);
      when(() => logger.err(any())).thenReturn(null);
      when(() => httpClient.close()).thenReturn(null);
      when(() => credentialsStore.load()).thenReturn(credentials);

      runner = CommandRunner<int>('test', 'test')
        ..addCommand(
          FilesCommand(
            logger: logger,
            credentialsStore: credentialsStore,
            httpClient: httpClient,
          ),
        );
    });

    /// Stubs `files.info` and the download of the file's URL.
    void stubDownload({
      String name = 'image.png',
      String? downloadUrl = 'https://files.slack.com/files-pri/T1-F1/image.png',
      http.Response? download,
    }) {
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer((invocation) async {
            final uri = invocation.positionalArguments.first as Uri;
            if (uri.host == 'slack.com' && uri.path.contains('files.info')) {
              return http.Response(
                jsonEncode({
                  'ok': true,
                  'file': {
                    'id': 'F1',
                    'name': name,
                    'mimetype': 'image/png',
                    'url_private_download': ?downloadUrl,
                  },
                }),
                200,
              );
            }
            return download ??
                http.Response.bytes(
                  png,
                  200,
                  headers: {'content-type': 'image/png'},
                );
          });
    }

    test('registers the download subcommand', () {
      expect(
        FilesCommand(logger: logger).subcommands.keys,
        contains('download'),
      );
    });

    test(
      'saves the file as <id>_<name> in --out and prints the path',
      () async {
        stubDownload();

        final code = await runner.run([
          'files',
          'download',
          'F1',
          '--out',
          outDir.path,
        ]);

        expect(code, equals(ExitCode.success.code));
        final path = '${outDir.path}/F1_image.png';
        expect(File(path).readAsBytesSync(), equals(png));
        verify(() => logger.info(path)).called(1);
      },
    );

    test('creates a missing --out directory', () async {
      stubDownload();
      final nested = '${outDir.path}/a/b';

      final code = await runner.run(['files', 'download', 'F1', '-o', nested]);

      expect(code, equals(ExitCode.success.code));
      expect(File('$nested/F1_image.png').existsSync(), isTrue);
    });

    test('keeps a hostile file name inside --out', () async {
      stubDownload(name: '../../evil.sh');

      final code = await runner.run([
        'files',
        'download',
        'F1',
        '-o',
        outDir.path,
      ]);

      expect(code, equals(ExitCode.success.code));
      expect(File('${outDir.path}/F1_evil.sh').existsSync(), isTrue);
    });

    test('never sends the token to a non-Slack host', () async {
      stubDownload(downloadUrl: 'https://evil.example.com/image.png');

      final code = await runner.run([
        'files',
        'download',
        'F1',
        '-o',
        outDir.path,
      ]);

      expect(code, equals(ExitCode.unavailable.code));
      final hosts = verify(
        () => httpClient.get(captureAny(), headers: any(named: 'headers')),
      ).captured.cast<Uri>().map((u) => u.host);
      expect(hosts, isNot(contains('evil.example.com')));
    });

    test(
      'reports the files:read scope when Slack answers its sign-in page',
      () async {
        stubDownload(
          download: http.Response(
            '<!DOCTYPE html><html></html>',
            200,
            headers: {'content-type': 'text/html'},
          ),
        );

        final code = await runner.run([
          'files',
          'download',
          'F1',
          '-o',
          outDir.path,
        ]);

        expect(code, equals(ExitCode.noPerm.code));
        verify(() => logger.err(any(that: contains('files:read')))).called(1);
      },
    );

    test('rejects a call without a file ID before resolving a token', () async {
      final code = await runner.run(['files', 'download']);

      expect(code, equals(ExitCode.usage.code));
      verifyNever(() => credentialsStore.load());
    });
  });

  group('FilesDownloadCommand.safeFileName', () {
    test('keeps a plain name', () {
      expect(FilesDownloadCommand.safeFileName('image.png'), 'image.png');
    });

    test('drops directory parts', () {
      expect(FilesDownloadCommand.safeFileName(r'a/b\c.txt'), 'c.txt');
    });

    test('falls back to "file" for an empty or dot name', () {
      expect(FilesDownloadCommand.safeFileName('..'), 'file');
      expect(FilesDownloadCommand.safeFileName(''), 'file');
    });
  });
}
