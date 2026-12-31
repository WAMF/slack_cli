import 'dart:convert';

import 'package:args/command_runner.dart';
import 'package:dart_slack/src/auth/credentials.dart';
import 'package:dart_slack/src/auth/credentials_store.dart';
import 'package:dart_slack/src/cli/commands/thread_command.dart';
import 'package:http/http.dart' as http;
import 'package:mason_logger/mason_logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockLogger extends Mock implements Logger;

class _MockCredentialsStore extends Mock implements CredentialsStore;

class _MockHttpClient extends Mock implements http.Client;

void main() {
  group('ThreadCommand', () {
    late _MockLogger logger;
    late _MockCredentialsStore credentialsStore;
    late _MockHttpClient httpClient;
    late CommandRunner<int> runner;

    const credentials = Credentials(accessToken: 'xoxp-test', userId: 'U123');

    setUpAll(() {
      registerFallbackValue(Uri.parse('https://example.com'));
    });

    setUp(() {
      logger = _MockLogger();
      credentialsStore = _MockCredentialsStore();
      httpClient = _MockHttpClient();

      when(() => logger.info(any())).thenReturn(null);
      when(() => httpClient.close()).thenReturn(null);

      runner = CommandRunner<int>('test', 'test')
        ..addCommand(
          ThreadCommand(
            logger: logger,
            credentialsStore: credentialsStore,
            httpClient: httpClient,
          ),
        );
    });

    test('has correct name and description', () {
      final command = ThreadCommand(logger: logger);
      expect(command.name, equals('thread'));
      expect(command.description, isNotEmpty);
    });

    test('echoes the root message then the replies with ts', () async {
      when(() => credentialsStore.load()).thenReturn(credentials);
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer(
            (_) async => http.Response(
              jsonEncode({
                'ok': true,
                'messages': [
                  {'ts': '1.0', 'text': 'Parent', 'user': 'U1'},
                  {'ts': '1.1', 'text': 'Reply', 'user': 'U2'},
                ],
                'has_more': false,
              }),
              200,
            ),
          );

      await runner.run(['thread', '-c', 'C1', '--ts', '1.0']);

      verify(() => logger.info('[1.0] <U1> Parent')).called(1);
      verify(() => logger.info('[1.1] <U2> Reply')).called(1);
    });

    test('shows an attachment indicator for messages with files', () async {
      when(() => credentialsStore.load()).thenReturn(credentials);
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer(
            (_) async => http.Response(
              jsonEncode({
                'ok': true,
                'messages': [
                  {'ts': '1.0', 'text': 'Parent', 'user': 'U1'},
                  {
                    'ts': '1.1',
                    'text': 'See attached',
                    'user': 'U2',
                    'files': [
                      {'name': 'log.txt'},
                    ],
                  },
                ],
                'has_more': false,
              }),
              200,
            ),
          );

      await runner.run(['thread', '-c', 'C1', '--ts', '1.0']);

      verify(() => logger.info('[1.1] <U2> See attached [attachment: log.txt]'))
          .called(1);
    });

    test('paginates replies and echoes the root only once', () async {
      when(() => credentialsStore.load()).thenReturn(credentials);
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer((invocation) async {
            final uri = invocation.positionalArguments.first as Uri;
            final cursor = uri.queryParameters['cursor'];

            if (cursor == null) {
              return http.Response(
                jsonEncode({
                  'ok': true,
                  'messages': [
                    {'ts': '1.0', 'text': 'Parent', 'user': 'U1'},
                    {'ts': '1.1', 'text': 'First reply', 'user': 'U2'},
                  ],
                  'has_more': true,
                  'response_metadata': {'next_cursor': 'page-2'},
                }),
                200,
              );
            }

            expect(cursor, equals('page-2'));
            return http.Response(
              jsonEncode({
                'ok': true,
                'messages': [
                  {'ts': '1.0', 'text': 'Parent', 'user': 'U1'},
                  {'ts': '1.2', 'text': 'Second reply', 'user': 'U3'},
                ],
                'has_more': false,
                'response_metadata': {'next_cursor': ''},
              }),
              200,
            );
          });

      await runner.run(['thread', '-c', 'C1', '--ts', '1.0']);

      verify(() => logger.info('[1.0] <U1> Parent')).called(1);
      verify(() => logger.info('[1.1] <U2> First reply')).called(1);
      verify(() => logger.info('[1.2] <U3> Second reply')).called(1);
      verify(() => httpClient.get(any(), headers: any(named: 'headers')))
          .called(2);
    });

    test('sorts replies by ts ascending across out-of-order pages', () async {
      when(() => credentialsStore.load()).thenReturn(credentials);
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer((invocation) async {
            final uri = invocation.positionalArguments.first as Uri;
            final cursor = uri.queryParameters['cursor'];

            if (cursor == null) {
              // Page 1 arrives newest-first: the root and a late reply lead.
              return http.Response(
                jsonEncode({
                  'ok': true,
                  'messages': [
                    {'ts': '1000.5', 'text': 'Late reply', 'user': 'U3'},
                    {'ts': '1.0', 'text': 'Parent', 'user': 'U1'},
                    {'ts': '1.2', 'text': 'Second reply', 'user': 'U2'},
                  ],
                  'has_more': true,
                  'response_metadata': {'next_cursor': 'page-2'},
                }),
                200,
              );
            }

            expect(cursor, equals('page-2'));
            return http.Response(
              jsonEncode({
                'ok': true,
                'messages': [
                  {'ts': '1.0', 'text': 'Parent', 'user': 'U1'},
                  {'ts': '1.1', 'text': 'First reply', 'user': 'U2'},
                  {'ts': '999.9', 'text': 'Old reply', 'user': 'U4'},
                ],
                'has_more': false,
                'response_metadata': {'next_cursor': ''},
              }),
              200,
            );
          });

      final lines = <String>[];
      when(() => logger.info(captureAny())).thenAnswer((invocation) {
        lines.add(invocation.positionalArguments[0] as String);
      });

      await runner.run(['thread', '-c', 'C1', '--ts', '1.0']);

      // The root prints once, first. Replies ascend across pages, so the
      // last line is the newest reply.
      expect(
        lines,
        containsAllInOrder([
          '[1.0] <U1> Parent',
          '[1.1] <U2> First reply',
          '[999.9] <U4> Old reply',
          '[1000.5] <U3> Late reply',
        ]),
      );
      expect(lines.last, equals('[1000.5] <U3> Late reply'));
      expect(lines.where((line) => line.startsWith('[1.0]')), hasLength(1));
    });

    test('compareTs orders timestamps numerically', () {
      final ts = ['1000.5', '1000.10', '999.9', '1.2']..sort(compareTs);
      expect(ts, equals(['1.2', '999.9', '1000.10', '1000.5']));
      expect(compareTs('1.2', '1.2'), equals(0));
      // Slack sends a fixed six-digit fraction; shorter forms pad equal.
      expect(compareTs('1.20', '1.2'), equals(0));
    });

    test(
      'echoes root and shows no-replies cue when thread only has the parent',
      () async {
        when(() => credentialsStore.load()).thenReturn(credentials);
        when(() => httpClient.get(any(), headers: any(named: 'headers')))
            .thenAnswer(
              (_) async => http.Response(
                jsonEncode({
                  'ok': true,
                  'messages': [
                    {'ts': '1.0', 'text': 'Parent', 'user': 'U1'},
                  ],
                  'has_more': false,
                }),
                200,
              ),
            );

        await runner.run(['thread', '-c', 'C1', '--ts', '1.0']);

        verify(() => logger.info('[1.0] <U1> Parent')).called(1);
        verify(() => logger.info('(no replies yet)')).called(1);
        verify(
          () => logger.info(
            'Context may be in channel history: dart_slack history -c C1',
          ),
        ).called(1);
        verifyNever(() => logger.info('No replies found.'));
      },
    );

    test('shows no-replies cue when thread is empty', () async {
      when(() => credentialsStore.load()).thenReturn(credentials);
      when(() => httpClient.get(any(), headers: any(named: 'headers')))
          .thenAnswer(
            (_) async => http.Response(
              jsonEncode({
                'ok': true,
                'messages': <Map<String, dynamic>>[],
                'has_more': false,
              }),
              200,
            ),
          );

      await runner.run(['thread', '-c', 'C1', '--ts', '1.0']);

      verify(() => logger.info('(no replies yet)')).called(1);
      verify(
        () => logger.info(
          'Context may be in channel history: dart_slack history -c C1',
        ),
      ).called(1);
    });
  });
}
