import 'package:dart_slack/src/models/slack_file.dart';
import 'package:test/test.dart';

void main() {
  group('SlackFile', () {
    test('fromJson parses name', () {
      final file = SlackFile.fromJson(const {
        'id': 'F123',
        'name': 'report.pdf',
        'mimetype': 'application/pdf',
      });

      expect(file.name, equals('report.pdf'));
      expect(file.id, equals('F123'));
      expect(file.mimetype, equals('application/pdf'));
    });

    test('label names the file and its ID', () {
      const file = SlackFile(name: 'image.png', id: 'F1');

      expect(file.label, equals('image.png (F1)'));
    });

    test('label is the name alone when the ID is missing', () {
      const file = SlackFile(name: 'image.png');

      expect(file.label, equals('image.png'));
    });

    test('fromJson defaults name to untitled when missing', () {
      final file = SlackFile.fromJson(const {'id': 'F456'});

      expect(file.name, equals('untitled'));
    });
  });
}
