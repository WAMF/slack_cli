/// A file attached to a Slack message.
class SlackFile {
  /// Creates a [SlackFile].
  const new({required this.name, this.id, this.mimetype, this.size});

  /// Deserializes from a Slack API file object.
  factory fromJson(Map<String, dynamic> json) {
    return SlackFile(
      name: json['name'] as String? ?? 'untitled',
      id: json['id'] as String?,
      mimetype: json['mimetype'] as String?,
      size: json['size'] as int?,
    );
  }

  /// The file name.
  final String name;

  /// The Slack file ID (`F...`), used by `files download`. Absent on some
  /// payloads, for example a file that was deleted.
  final String? id;

  /// The MIME type, for example `image/png`.
  final String? mimetype;

  /// The file size in bytes.
  final int? size;

  /// The display label: the name, followed by the file ID when known, e.g.
  /// `image.png (F0123ABC)`.
  String get label => id == null || id!.isEmpty ? name : '$name ($id)';
}
