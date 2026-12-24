import 'dart:io';

import 'package:dart_slack/src/auth/credentials_store.dart';
import 'package:dart_slack/src/models/models.dart';
import 'package:dart_slack/src/rich_message/rich_message.dart';
import 'package:dart_slack/src/slack_api/slack_api_client.dart';
import 'package:http/http.dart' as http;

/// How [Slack.editCanvas] applies new content to an existing canvas.
enum CanvasEditMode {
  /// Replace the entire canvas body.
  replace('replace'),

  /// Append the content after the existing body.
  append('insert_at_end'),

  /// Insert the content before the existing body.
  prepend('insert_at_start');

  new(this.operation);

  /// The Slack `canvases.edit` operation name.
  final String operation;

  /// Resolves a CLI `--mode` value, defaulting to [replace] for any unknown
  /// value.
  static CanvasEditMode fromName(String? name) => switch (name) {
    'append' => CanvasEditMode.append,
    'prepend' => CanvasEditMode.prepend,
    _ => CanvasEditMode.replace,
  };
}

/// A file fetched by [Slack.downloadFile]: its metadata and its content.
class SlackDownloadedFile {
  /// Creates a [SlackDownloadedFile].
  const new({required this.file, required this.bytes});

  /// The file metadata from `files.info`.
  final SlackFile file;

  /// The raw file content.
  final List<int> bytes;
}

/// High-level facade for the Slack Web API.
///
/// Wraps [SlackApiClient] with typed return values for common operations.
///
/// ```dart
/// final slack = Slack(token: 'xoxp-...');
/// final msg = await slack.postMessage(channel: 'C123', text: 'Hello!');
/// print(msg.ts);
/// slack.close();
/// ```
class Slack {
  /// Creates a [Slack] instance authenticated with [token].
  new({required String token, http.Client? httpClient})
    : _client = SlackApiClient(token: token, httpClient: httpClient);

  /// Creates a [Slack] instance from a [SlackApiClient].
  ///
  /// Useful for testing or when you already have a configured client.
  new fromClient(SlackApiClient client) : _client = client;

  /// Creates a [Slack] instance from stored credentials.
  ///
  /// Returns `null` if no credentials are saved.
  static Slack? fromStore({CredentialsStore? store, http.Client? httpClient}) {
    final credentials = (store ?? CredentialsStore()).load();
    if (credentials == null) return null;
    return Slack(token: credentials.accessToken, httpClient: httpClient);
  }

  final SlackApiClient _client;

  /// Posts a message to [channel].
  ///
  /// Pass a user ID as [channel] to send a DM.
  /// Pass [threadTs] to reply in a thread.
  /// Pass [card] to post a Block Kit card; its `text` is the notification
  /// text and [text] is ignored.
  /// Automatically joins the channel if the user is not a member.
  Future<SlackMessage> postMessage({
    required String channel,
    required String text,
    String? threadTs,
    SlackCardPayload? card,
  }) async {
    final json = await _client.postMessage(
      channel: channel,
      text: card?.text ?? text,
      threadTs: threadTs,
      blocks: card?.blocks,
      unfurlLinks: card == null ? null : false,
    );
    return SlackMessage.fromJson(json);
  }

  /// Uploads the local file at [path] and attaches it to [channel].
  ///
  /// Pass a user ID as [channel] to send it as a DM, [threadTs] to attach it
  /// within a thread, and [comment] to include text alongside the upload
  /// (equivalent to [postMessage]'s `text`). Returns the uploaded file's
  /// name.
  ///
  /// Drives Slack's current (non-deprecated) three-step external upload
  /// flow: request a pre-signed URL, upload the bytes to it, then finalize
  /// the upload against [channel].
  Future<String> uploadFile({
    required String channel,
    required String path,
    String? threadTs,
    String? comment,
  }) async {
    final bytes = await File(path).readAsBytes();
    final filename = _basename(path);

    final uploadInfo = await _client.getUploadUrlExternal(
      filename: filename,
      length: bytes.length,
    );
    await _client.uploadFileBytes(
      uploadUrl: Uri.parse(uploadInfo['upload_url'] as String),
      bytes: bytes,
      filename: filename,
    );
    await _client.completeUploadExternal(
      fileId: uploadInfo['file_id'] as String,
      filename: filename,
      channel: channel,
      threadTs: threadTs,
      initialComment: comment,
    );

    return filename;
  }

  /// Opens (or looks up) the direct-message conversation with [user] and
  /// returns its channel ID (`D...`).
  ///
  /// `chat.postMessage` accepts a user ID as `channel` and auto-opens the DM,
  /// but `files.completeUploadExternal` does not — it validates `channel_id`
  /// against real conversation IDs, so callers attaching a file to a DM must
  /// resolve this first and pass the result to [uploadFile].
  Future<String> openDirectMessage({required String user}) async {
    final json = await _client.conversationsOpen(user: user);
    final channel = json['channel'] as Map<String, dynamic>;
    return channel['id'] as String;
  }

  /// The final path segment of [path], tolerating both `/` and `\` as
  /// separators regardless of host platform.
  static String _basename(String path) {
    final segments = path.replaceAll(r'\', '/').split('/');
    return segments.last.isEmpty ? path : segments.last;
  }

  /// Lists channels the authenticated user has access to.
  Future<List<SlackChannel>> listChannels({bool excludeArchived = true}) async {
    final channels = await _client.listChannels(
      excludeArchived: excludeArchived,
    );
    return channels.map(SlackChannel.fromJson).toList();
  }

  /// Verifies the token is valid and returns identity details.
  ///
  /// Throws [SlackApiException] (e.g. `invalid_auth`, `token_revoked`,
  /// `token_expired`) when the token cannot authenticate.
  Future<SlackAuthIdentity> authTest() async {
    final json = await _client.authTest();
    return SlackAuthIdentity.fromJson(json);
  }

  /// Updates an existing message.
  ///
  /// Pass [card] to replace the message with a Block Kit card; its `text`
  /// is the notification text and [text] is ignored.
  Future<SlackMessage> updateMessage({
    required String channel,
    required String ts,
    required String text,
    SlackCardPayload? card,
  }) async {
    final json = await _client.updateMessage(
      channel: channel,
      ts: ts,
      text: card?.text ?? text,
      blocks: card?.blocks,
    );
    return SlackMessage.fromJson(json);
  }

  /// Deletes a message.
  Future<void> deleteMessage({required String channel, required String ts}) =>
      _client.deleteMessage(channel: channel, ts: ts);

  /// Gets the permanent link to the message [ts] in [channel].
  ///
  /// Throws [SlackApiException] (`invalid_response`) when Slack answers
  /// without a string `permalink`.
  Future<String> getPermalink({
    required String channel,
    required String ts,
  }) async {
    final json = await _client.getPermalink(channel: channel, ts: ts);
    final permalink = json['permalink'];
    if (permalink is! String) {
      throw const SlackApiException('invalid_response');
    }
    return permalink;
  }

  /// Joins a public channel by [channelId].
  Future<void> joinChannel(String channelId) => _client.joinChannel(channelId);

  /// Fetches message history for [channel].
  Future<CursorPage<SlackMessage>> conversationsHistory({
    required String channel,
    int limit = 100,
    String? cursor,
    String? oldest,
    String? latest,
  }) async {
    final json = await _client.conversationsHistory(
      channel: channel,
      limit: limit,
      cursor: cursor,
      oldest: oldest,
      latest: latest,
    );
    final messages = (json['messages'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map((m) => SlackMessage.fromHistory(channel: channel, json: m))
        .toList();
    return CursorPage(
      items: messages,
      hasMore: json['has_more'] as bool? ?? false,
      nextCursor: _nextCursor(json),
    );
  }

  /// Fetches thread replies for [channel] starting at [ts].
  Future<CursorPage<SlackMessage>> conversationsReplies({
    required String channel,
    required String ts,
    int limit = 100,
    String? cursor,
  }) async {
    final json = await _client.conversationsReplies(
      channel: channel,
      ts: ts,
      limit: limit,
      cursor: cursor,
    );
    final messages = (json['messages'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map((m) => SlackMessage.fromHistory(channel: channel, json: m))
        .toList();
    return CursorPage(
      items: messages,
      hasMore: json['has_more'] as bool? ?? false,
      nextCursor: _nextCursor(json),
    );
  }

  /// Gets detailed information about [channel].
  Future<SlackChannel> conversationsInfo({required String channel}) async {
    final json = await _client.conversationsInfo(channel: channel);
    return SlackChannel.fromJson(json['channel'] as Map<String, dynamic>);
  }

  /// Lists member user IDs for [channel].
  Future<CursorPage<String>> conversationsMembers({
    required String channel,
    int limit = 100,
    String? cursor,
  }) async {
    final json = await _client.conversationsMembers(
      channel: channel,
      limit: limit,
      cursor: cursor,
    );
    final members = (json['members'] as List<dynamic>).cast<String>();
    final next = _nextCursor(json);
    return CursorPage(items: members, hasMore: next != null, nextCursor: next);
  }

  /// Searches messages the authenticated user can see for [query].
  ///
  /// [query] accepts Slack's search modifiers, for example `in:#incidents`,
  /// `from:@lee`, `before:2026-08-01`. [limit] caps the matches per page and
  /// [page] selects the 1-based page.
  ///
  /// Requires a user token (`xoxp-...`) with the `search:read` scope. A token
  /// stored before that scope was added throws [SlackApiException] with
  /// `missing_scope` until the user runs `dart_slack login` again.
  Future<CursorPage<SlackSearchMatch>> searchMessages({
    required String query,
    int limit = 20,
    int page = 1,
  }) async {
    final json = await _client.searchMessages(
      query: query,
      count: limit,
      page: page,
    );
    final messages = json['messages'] as Map<String, dynamic>?;
    final matches = (messages?['matches'] as List<dynamic>? ?? <dynamic>[])
        .cast<Map<String, dynamic>>()
        .map(SlackSearchMatch.fromJson)
        .toList();
    return CursorPage(items: matches, hasMore: _hasMorePages(messages));
  }

  /// Whether `search.messages` reports a page after the one just returned.
  ///
  /// The method pages by number rather than by cursor, so the answer comes
  /// from `paging.page` and `paging.pages` instead of `response_metadata`.
  static bool _hasMorePages(Map<String, dynamic>? messages) {
    final paging = messages?['paging'] as Map<String, dynamic>?;
    final page = paging?['page'] as int?;
    final pages = paging?['pages'] as int?;
    if (page == null || pages == null) return false;
    return page < pages;
  }

  /// Lists all users in the workspace.
  Future<CursorPage<SlackUser>> usersList({
    int limit = 100,
    String? cursor,
  }) async {
    final json = await _client.usersList(limit: limit, cursor: cursor);
    final users = (json['members'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(SlackUser.fromJson)
        .toList();
    final next = _nextCursor(json);
    return CursorPage(items: users, hasMore: next != null, nextCursor: next);
  }

  /// Gets detailed information about a [user].
  Future<SlackUser> usersInfo({required String user}) async {
    final json = await _client.usersInfo(user: user);
    return SlackUser.fromJson(json['user'] as Map<String, dynamic>);
  }

  /// Creates a canvas containing [markdown] and returns its ID.
  ///
  /// Pass [title] to name the canvas, and [channel] to tab the canvas into
  /// that channel instead of creating a standalone one.
  Future<String> createCanvas({
    required String markdown,
    String? title,
    String? channel,
  }) async {
    final json = await _client.createCanvas(
      content: markdown,
      title: title,
      channel: channel,
    );
    return json['canvas_id'] as String;
  }

  /// Updates the canvas [canvasId] with [markdown].
  ///
  /// [mode] selects whether the content replaces the body or is appended /
  /// prepended.
  Future<void> editCanvas({
    required String canvasId,
    required String markdown,
    CanvasEditMode mode = CanvasEditMode.replace,
  }) => _client.editCanvas(
    canvasId: canvasId,
    changes: [
      {
        'operation': mode.operation,
        'document_content': {'type': 'markdown', 'markdown': markdown},
      },
    ],
  );

  /// Reads the markdown body of the canvas [canvasId].
  ///
  /// Slack has no `canvases.get` method, so a canvas is read by looking up
  /// its backing file with `files.info` and downloading the body from the
  /// file's `url_private_download` URL. Returns the canvas content as served
  /// by Slack (markdown).
  ///
  /// Returns `null` when the looked-up file is not a canvas, or carries no
  /// downloadable URL — e.g. the ID is not a canvas — so the caller can report
  /// it cleanly.
  Future<String?> readCanvas({required String canvasId}) async {
    final json = await _client.filesInfo(file: canvasId);
    final file = json['file'] as Map<String, dynamic>?;
    if (file == null || !_isCanvasFile(file)) return null;
    final url = _fileDownloadUrl(file);
    if (url == null) return null;
    try {
      return await _client.downloadFile(url);
    } on SlackApiException catch (e) {
      // A non-authorized download answers 200 with an HTML sign-in page;
      // [SlackApiClient.downloadFile] surfaces that as `not_authorized`.
      // Treat it as unreadable so the caller reports the clean scope hint
      // rather than emitting a login page as canvas content.
      if (e.error == 'not_authorized') return null;
      rethrow;
    }
  }

  /// Downloads the file [fileId], for example an image a human attached to
  /// a message.
  ///
  /// Looks the file up with `files.info`, then fetches its
  /// `url_private_download` URL with the bearer token. Requires the
  /// `files:read` scope. Returns `null` when the file carries no
  /// downloadable URL on a Slack-owned HTTPS host. Throws
  /// [SlackApiException] (`not_authorized`) when Slack answers with its
  /// sign-in page instead of the file.
  Future<SlackDownloadedFile?> downloadFile({required String fileId}) async {
    final json = await _client.filesInfo(file: fileId);
    final file = json['file'] as Map<String, dynamic>?;
    if (file == null) return null;
    final url = _fileDownloadUrl(file);
    if (url == null) return null;
    final bytes = await _client.downloadFileBytes(url);
    return SlackDownloadedFile(file: SlackFile.fromJson(file), bytes: bytes);
  }

  /// Resolves the authenticated download URL for [file],
  /// or `null` when it carries no usable URL.
  ///
  /// Never send the bearer token to a host Slack didn't vouch for. The URL
  /// comes from the `files.info` response, but a malformed or unexpected
  /// value must not leak the token off-platform, so require HTTPS and a
  /// Slack-owned download host before authenticating the GET.
  static Uri? _fileDownloadUrl(Map<String, dynamic> file) {
    final rawUrl =
        (file['url_private_download'] ?? file['url_private']) as String?;
    if (rawUrl == null || rawUrl.isEmpty) return null;
    final url = Uri.tryParse(rawUrl);
    if (url == null ||
        url.scheme != 'https' ||
        !_isSlackDownloadHost(url.host)) {
      return null;
    }
    return url;
  }

  /// Whether [host] is a Slack-owned host that serves authenticated file
  /// downloads. Used to gate the bearer-authenticated canvas download so the
  /// token is never sent to an unexpected host.
  static bool _isSlackDownloadHost(String host) {
    final normalized = host.toLowerCase();
    return normalized == 'slack.com' ||
        normalized.endsWith('.slack.com') ||
        normalized == 'slack-files.com' ||
        normalized.endsWith('.slack-files.com');
  }

  /// Whether the `files.info` [file] object describes a Slack canvas.
  ///
  /// Canvases are served as ordinary files, so `files.info` will happily
  /// return any file id — including non-canvas attachments that also carry a
  /// `url_private_download` URL. Guarding on the canvas markers keeps
  /// [readCanvas] from downloading an arbitrary non-canvas file. Slack tags a
  /// canvas with `filetype: "canvas"` (legacy: `"quip"`), `pretty_type:
  /// "Canvas"`, and, for channel canvases, `mode: "canvas"`.
  static bool _isCanvasFile(Map<String, dynamic> file) {
    final filetype = (file['filetype'] as String?)?.toLowerCase();
    final prettyType = (file['pretty_type'] as String?)?.toLowerCase();
    final mode = (file['mode'] as String?)?.toLowerCase();
    return filetype == 'canvas' ||
        filetype == 'quip' ||
        prettyType == 'canvas' ||
        mode == 'canvas';
  }

  /// Deletes the canvas [canvasId].
  Future<void> deleteCanvas({required String canvasId}) =>
      _client.deleteCanvas(canvasId: canvasId);

  /// Sets the authenticated user's custom status.
  ///
  /// [expiration] is a Unix timestamp (seconds) after which Slack clears
  /// the status automatically; `0` keeps it until cleared. Requires a user
  /// token (`xoxp-...`) with the `users.profile:write` scope.
  Future<void> setStatus({
    required String text,
    String emoji = '',
    int expiration = 0,
  }) => _client.usersProfileSet(
    statusText: text,
    statusEmoji: emoji,
    statusExpiration: expiration,
  );

  /// Clears the authenticated user's custom status.
  Future<void> clearStatus() =>
      _client.usersProfileSet(statusText: '', statusEmoji: '');

  /// Releases the underlying HTTP client resources.
  void close() => _client.close();

  /// Extracts `next_cursor` from `response_metadata`, treating empty
  /// strings as absent.
  static String? _nextCursor(Map<String, dynamic> json) {
    final metadata = json['response_metadata'] as Map<String, dynamic>?;
    final cursor = metadata?['next_cursor'] as String?;
    return (cursor != null && cursor.isNotEmpty) ? cursor : null;
  }
}
