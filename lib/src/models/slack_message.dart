import 'package:dart_slack/src/models/slack_file.dart';
import 'package:dart_slack/src/models/slack_reaction.dart';

/// A posted Slack message.
class SlackMessage {
  /// Creates a [SlackMessage].
  const new({
    required this.channel,
    required this.ts,
    required this.text,
    this.user,
    this.threadTs,
    this.replyCount,
    this.reactions,
    this.files,
  });

  /// Deserializes from a `chat.postMessage` response.
  factory fromJson(Map<String, dynamic> json) {
    final message = json['message'] as Map<String, dynamic>?;
    return SlackMessage(
      channel: json['channel'] as String,
      ts: json['ts'] as String,
      text: message?['text'] as String? ?? '',
    );
  }

  /// Deserializes from a `conversations.history` or `conversations.replies`
  /// message object.
  factory fromHistory({
    required String channel,
    required Map<String, dynamic> json,
  }) {
    return SlackMessage(
      channel: channel,
      ts: json['ts'] as String,
      text: json['text'] as String? ?? '',
      user: json['user'] as String?,
      threadTs: json['thread_ts'] as String?,
      replyCount: json['reply_count'] as int?,
      reactions: (json['reactions'] as List<dynamic>?)
          ?.cast<Map<String, dynamic>>()
          .map(SlackReaction.fromJson)
          .toList(),
      files: (json['files'] as List<dynamic>?)
          ?.cast<Map<String, dynamic>>()
          .map(SlackFile.fromJson)
          .toList(),
    );
  }

  /// The channel the message was posted to.
  final String channel;

  /// The message timestamp (used for threading and identification).
  final String ts;

  /// The message text content.
  final String text;

  /// The user ID who posted the message.
  final String? user;

  /// The thread parent timestamp, if this message is in a thread.
  final String? threadTs;

  /// The number of replies, if this is a thread parent.
  final int? replyCount;

  /// Emoji reactions on the message.
  final List<SlackReaction>? reactions;

  /// Files attached to the message.
  final List<SlackFile>? files;

  /// A short display indicator for attached files, e.g.
  /// ` [attachment: report.pdf (F0123ABC)]`, or the empty string when
  /// [files] is empty or absent. The file ID is the argument for
  /// `dart_slack files download`.
  String get attachmentSuffix {
    if (files == null || files!.isEmpty) return '';
    return ' [attachment: ${files!.map((f) => f.label).join(', ')}]';
  }
}
