# dart_slack

[![style: very good analysis][very_good_analysis_badge]][very_good_analysis_link]
[![License: MIT][license_badge]][license_link]

A Dart package and CLI for interacting with the Slack Web API.

## Package API

Use `dart_slack` as a library in any Dart or Flutter app:

```dart
import 'package:dart_slack/dart_slack.dart';
```

### Slack

High-level facade with typed return values. This is the recommended entry point.

```dart
final slack = Slack(token: 'xoxp-...');

// Post a message
final msg = await slack.postMessage(channel: 'C0123ABCDEF', text: 'Hello!');
print(msg.ts); // message timestamp

// Reply to a thread
await slack.postMessage(
  channel: 'C0123ABCDEF',
  text: 'Thread reply',
  threadTs: '1234567890.123456',
);

// Send a DM (pass a user ID as the channel)
await slack.postMessage(channel: 'U0123ABCDEF', text: 'Hey!');

// List channels
final channels = await slack.listChannels();
for (final channel in channels) {
  print('${channel.name} (${channel.id})');
}

// Join a public channel
await slack.joinChannel('C0123ABCDEF');

// Search messages (user token with `search:read` only)
final results = await slack.searchMessages(query: 'deploy failed', limit: 10);
for (final match in results.items) {
  print('${match.channelLabel} ${match.ts} ${match.authorLabel}');
}

// Read a canvas's markdown body (returns null if the id is not a canvas)
final body = await slack.readCanvas(canvasId: 'F0123ABCDEF');
print(body);

// Download a message attachment by file ID (null when it has no URL)
final file = await slack.downloadFile(fileId: 'F0123ABC');
if (file != null) File(file.file.name).writeAsBytesSync(file.bytes);

// Set your custom status (user token only; expiration is a Unix timestamp)
await slack.setStatus(text: 'Working on a task', emoji: ':gear:');
await slack.clearStatus();

// Release resources when done
slack.close();
```

`postMessage` returns a `SlackMessage`, `listChannels` returns a `List<SlackChannel>`. All methods throw `SlackApiException` when the API returns an error. `postMessage` automatically joins the channel on `not_in_channel` and retries.

You can also create an instance from stored credentials:

```dart
final slack = Slack.fromStore(); // returns null if not logged in
```

### SlackApiClient

Lower-level HTTP client that returns raw `Map<String, dynamic>` responses. Use this when you need direct access to the full Slack API response.

```dart
final client = SlackApiClient(token: 'xoxp-...');
final json = await client.postMessage(channel: 'C0123ABCDEF', text: 'Hello!');
print(json['ts']);
client.close();
```

### SocketModeClient

Real-time event streaming over WebSocket using Slack's [Socket Mode](https://api.slack.com/apis/socket-mode). Requires an app-level token (`xapp-*`).

```dart
import 'package:dart_slack/dart_slack.dart';

final client = SocketModeClient(appToken: 'xapp-...');
await client.connect();

client.events.listen((event) {
  print('${event.channel}: <${event.user}> ${event.text}');
});

// Later...
await client.close();
```

Events are automatically acknowledged. The client reconnects with exponential backoff on disconnect.

### OAuthFlow

Runs the Slack OAuth 2.0 V2 authorization flow over a local HTTPS server.

```dart
final flow = OAuthFlow(
  clientId: 'your-client-id',
  clientSecret: 'your-client-secret',
  logger: Logger(),
);

final credentials = await flow.execute();
print('Token: ${credentials.accessToken}');
print('Team: ${credentials.teamName}');
```

Opens the user's browser, listens on `https://localhost:8585/callback`, and exchanges the authorization code for a user token. A self-signed TLS certificate is generated automatically in `~/.dart_slack/`. CSRF protection is handled via the OAuth `state` parameter.

### CredentialsStore

Persists OAuth credentials to `~/.dart_slack/credentials.json` with `0600` file permissions.

```dart
final store = CredentialsStore();

// Save after login
store.save(credentials);

// Load later
final loaded = store.load(); // returns null if not logged in

// Check existence
if (store.hasCredentials) { ... }

// Remove on logout
store.delete();
```

### Models

#### Credentials

Data class holding the access token and workspace metadata.

| Field | Type | Description |
|---|---|---|
| `accessToken` | `String` | OAuth user token (`xoxp-...`) |
| `teamId` | `String` | Workspace ID |
| `teamName` | `String` | Workspace name |
| `userId` | `String?` | Authenticated user ID |

Supports `fromJson` / `toJson` for serialization.

#### SlackMessage

Returned by `Slack.postMessage`.

| Field | Type | Description |
|---|---|---|
| `channel` | `String` | Channel the message was posted to |
| `ts` | `String` | Message timestamp (used for threading) |
| `text` | `String` | Message text content |

#### SlackChannel

Returned by `Slack.listChannels`.

| Field | Type | Description |
|---|---|---|
| `id` | `String` | Channel identifier (e.g. `C0123ABCDEF`) |
| `name` | `String` | Channel name without the `#` prefix |
| `isPrivate` | `bool` | Whether this is a private channel |

#### SlackSearchMatch

One message match, returned by `Slack.searchMessages` inside a `CursorPage`.

| Field | Type | Description |
|---|---|---|
| `ts` | `String` | Message timestamp |
| `text` | `String` | Message text content |
| `channelId` | `String?` | Channel identifier (e.g. `C0123ABCDEF`) |
| `channelName` | `String?` | Channel name without the `#` prefix |
| `user` | `String?` | Author's user ID |
| `username` | `String?` | Author's display name, as resolved by Slack |

`channelLabel` gives `#name`, then the channel ID, then `unknown`.
`authorLabel` gives the display name, then the user ID, then `unknown`.

---

## CLI

### Prerequisites

- Dart SDK `^3.13.0` (included with Flutter 3.47+)
- A Slack app with the required OAuth scopes (see [Slack App Setup](#slack-app-setup))

### Slack App Setup

1. Go to https://api.slack.com/apps and create a new app **From scratch**.
2. Under **OAuth & Permissions**, add these **User Token Scopes**:
   - `channels:history`
   - `channels:read`
   - `channels:write`
   - `chat:write`
   - `canvases:read` (read canvas content with `canvas read`)
   - `canvases:write` (create/edit/delete canvases)
   - `files:read` (read canvases and download attachments with `files download`)
   - `files:write` (attach a file with `send`/`reply`/`dm --file`)
   - `groups:read`
   - `im:read` (inspect direct-message conversations with `info`)
   - `im:write`
   - `search:read` (full-text message search with `search`)
   - `users:read`

   > **Already logged in?** A stored token does not gain a new scope on its
   > own. After `search:read` is added to the Slack app, every existing user
   > must run `dart_slack login` again, or `search` fails with
   > `missing_scope`. Run `dart_slack auth test` to see the active token and
   > its scopes.

   > **Reading huddle transcripts:** Slack provides no API for huddle *audio*
   > recordings or spoken transcripts — once a huddle ends, the spoken content
   > is permanently inaccessible. What *is* retrievable is the huddle **notes
   > canvas** (notes and links captured during a huddle are saved to a canvas),
   > which `canvas read` fetches, plus the huddle thread messages via `thread`.
3. Under **OAuth & Permissions** > **Redirect URLs**, add:
   ```
   https://localhost:8585/callback
   ```
4. Copy your **Client ID** and **Client Secret** from **Basic Information**.
5. Create a `.env` file in the project root (see `.env.example`):
   ```
   SLACK_CLIENT_ID=<your-client-id>
   SLACK_CLIENT_SECRET=<your-client-secret>
   ```
   Alternatively, set these as environment variables.

#### Socket Mode (optional, for `stream` command)

1. Under **Socket Mode**, toggle it on and generate an **App-Level Token** with the `connections:write` scope.
2. Under **Event Subscriptions**, enable events and subscribe to `message.channels`.
3. Add the token to your `.env` file:
   ```env
   SLACK_APP_TOKEN=xapp-...
   ```

### Getting Started

```sh
dart pub get
```

### Authentication

Authenticated commands resolve a token in this order:

1. `~/.dart_slack/credentials.json`, written by `dart_slack login`.
2. The `SLACK_TOKEN` environment variable — read from the process
   environment or a `.env` file in the current directory, the same way
   the OAuth secrets (`SLACK_CLIENT_ID`, etc.) are resolved.

The environment fallback lets the CLI run non-interactively — in CI,
containers, or agent workspaces — where a token is injected rather than
obtained through an interactive login. A token from the credentials file
always wins over the environment.

```sh
export SLACK_TOKEN=xoxp-…           # or add SLACK_TOKEN=xoxp-… to .env
dart run bin/dart_slack.dart channels   # no `login` step required
```

### Commands

```sh
# Authenticate
dart run bin/dart_slack.dart login

# Validate the current token (exits non-zero and prints a JSON error on failure)
dart run bin/dart_slack.dart auth test

# List channels
dart run bin/dart_slack.dart channels

# Show channel details
dart run bin/dart_slack.dart info -c <channel-id>

# List channel members
dart run bin/dart_slack.dart members -c <channel-id>

# Show recent messages
dart run bin/dart_slack.dart history -c <channel-id> -l 20

# Read older messages with the cursor that the last run printed
dart run bin/dart_slack.dart history -c <channel-id> --cursor <cursor>

# Read every message in a time range (Slack timestamps)
dart run bin/dart_slack.dart history -c <channel-id> --all \
  --oldest 1730000000 --latest 1730600000

# Show thread replies
dart run bin/dart_slack.dart thread -c <channel-id> --ts <thread_ts>

# Search messages across every channel you can see
dart run bin/dart_slack.dart search -q "deploy failed"

# Limit the number of matches
dart run bin/dart_slack.dart search -q "deploy failed" -l 20

# Read the next page of matches
dart run bin/dart_slack.dart search -q "deploy failed" --page 2

# Use Slack's own search modifiers in the query
dart run bin/dart_slack.dart search -q "in:#incidents from:@lee after:2026-08-01"

# Restrict the search to one channel, by ID or by name
dart run bin/dart_slack.dart search -q "deploy failed" -c C0123ABCDEF
dart run bin/dart_slack.dart search -q "deploy failed" -c incidents

# Send a message. Write the text to a file first, then pass the path.
# A shell runs backticks and $( ) inside a double-quoted argument, so
# inline -t can change the message before the CLI starts. See "Message text".
dart run bin/dart_slack.dart send -c <channel-id> --text-file ./message.md

# The same text from standard input
printf 'Hello from the CLI\n' |
  dart run bin/dart_slack.dart send -c <channel-id> --text-stdin

# Short text with no backtick, no $( and no newline is safe inline
dart run bin/dart_slack.dart send -c <channel-id> -t "Hello from the CLI"

# Send a message with a file attached. --file attaches, --text-file is the text.
dart run bin/dart_slack.dart send -c <channel-id> --text-file ./comment.md -f ./report.pdf

# Reply to a thread
dart run bin/dart_slack.dart reply -c <channel-id> -r <thread_ts> --text-file ./reply.md

# Edit a message
dart run bin/dart_slack.dart edit -c <channel-id> --ts <message_ts> --text-file ./new.md

# Post, reply with, or edit to a card (see "Cards" below)
dart run bin/dart_slack.dart reply -c <channel-id> -r <thread_ts> --card-file ./card.json

# Delete a message
dart run bin/dart_slack.dart delete -c <channel-id> --ts <message_ts>

# Create a canvas from markdown (standalone)
dart run bin/dart_slack.dart canvas create --title "Plan" -m "# Heading\n- item"

# Create a canvas tabbed into a channel, reading content from a file
dart run bin/dart_slack.dart canvas create -c <channel-id> -f ./plan.md

# Read a canvas's markdown body to stdout (e.g. a huddle's notes canvas)
dart run bin/dart_slack.dart canvas read --canvas <canvas-id>

# Read a canvas and save it to a file
dart run bin/dart_slack.dart canvas read --canvas <canvas-id> -o ./notes.md

# Download a message attachment. `history` and `thread` print the file ID:
#   [attachment: image.png (F0123ABC)]
# The file is saved as <dir>/<file-id>_<name>, and the path is printed.
dart run bin/dart_slack.dart files download F0123ABC -o ./attachments

# Edit a canvas (replace | append | prepend)
dart run bin/dart_slack.dart canvas edit --canvas <canvas-id> --mode append -m "More notes"

# Delete a canvas
dart run bin/dart_slack.dart canvas delete --canvas <canvas-id>

# Send a DM. The receipt prints the message ts, then a line
# "Permalink: <url>" with the message link.
dart run bin/dart_slack.dart dm -u <user-id> --text-file ./message.md

# Send a DM with a file attached
dart run bin/dart_slack.dart dm -u <user-id> --text-file ./comment.md -f ./notes.txt

# List workspace users
dart run bin/dart_slack.dart users

# Look up a user profile
dart run bin/dart_slack.dart whois -u <user-id>

# Set your custom status (expires automatically after 6 hours)
dart run bin/dart_slack.dart status set -t "Working on a task" -e ":gear:" -x 6h

# Clear your custom status
dart run bin/dart_slack.dart status clear

# Watch a channel (poll-based, uses user token)
dart run bin/dart_slack.dart watch -c <channel-id> -i 5 -n 10

# Stream a channel in real time (Socket Mode, uses app-level token)
dart run bin/dart_slack.dart stream -c <channel-id>

# Stream several channels through the same connection
dart run bin/dart_slack.dart stream -c <first-channel-id> -c <second-channel-id>

# Log out
dart run bin/dart_slack.dart logout
```

### History

`history` reads Slack's `conversations.history` method. It prints the
messages oldest first, one line for each message:

```
[1756719000.123456] <U012AB3CD> deploy failed on staging [4 replies]
```

| Option | Meaning |
| --- | --- |
| `-c`, `--channel` | The channel ID. Required. |
| `-l`, `--limit` | The most messages to show. The default is 20 and the maximum is 10000. A value above one Slack page (200) is filled by following cursors. |
| `--all` | Follow cursors until no more messages exist, or until the safety limit of 10000 messages (50 requests). Cannot be used with `--limit`. |
| `--cursor` | Start from this cursor. Use the cursor that a previous run printed. |
| `--oldest` | Only messages after this Slack timestamp. |
| `--latest` | Only messages before this Slack timestamp. |

The last line always gives the number of messages returned and tells you if
more exist. When more exist, it also gives the cursor for the next run and
the limit that stopped this run:

```
(20 messages returned; stopped at --limit 20; more messages available: use --cursor dXNlcjpVMDYxTkZUVDI=)
(10000 messages returned; stopped at the --all safety limit of 10000 messages; more messages available: use --cursor bmV4dF90czoxNzMw)
(3 messages returned; no more messages)
```

To find an old thread root, run `history` again with `--cursor` and the
printed cursor, or narrow the range with `--oldest` and `--latest`. Then use
`thread` with the root's timestamp to read the replies.

### Live monitoring

`watch` displays recent history and then polls for new messages. Each poll
reads all available pages before advancing its timestamp, and displays the
complete batch in chronological order. Messages arriving while that batch is
being read are picked up by a subsequent poll.

`stream` receives new events through one Socket Mode connection. Repeat `-c`
to monitor several channels; output includes the channel ID when more than
one channel is selected. It does not load history or backfill disconnected
periods.

Only one `stream` command can run per local configuration directory
(`~/.dart_slack`). A second listener exits with code 75 before connecting.
Stop the existing listener and include all desired channels in one command.
The listener slot is released automatically when the process exits, including
after a crash; the empty `stream.lock` file should be left in place.

Slack distributes events between connections for the same app, so listeners
on other machines or in other applications can still consume events. Use a
dedicated Slack app for this stream, with a single active listener across
machines. See [Slack's connection behavior](https://docs.slack.dev/apis/events-api/using-socket-mode/#using-multiple-connections).

### Search

`search` reads Slack's `search.messages` method. It prints one line for each
match:

```
[#incidents] [1756719000.123456] <lee> deploy failed on staging
```

The line holds the channel, the message timestamp, the author, and a snippet
of the text. A multi-line message is collapsed onto one line, and a snippet
longer than 200 characters is cut and marked with `…`. Use `history` or
`thread` to read a match in full.

When Slack has more matches than one page holds, the last line names the next
page, for example `(more results available: use --page 2)`. Run the same
command with that `--page` to read it. Each page holds `--limit` matches, so
keep `--limit` the same from page to page.

`-c` restricts the search to one channel. It adds the matching `in:` modifier
to the query and keeps the query itself: `-q "deploy failed" -c C0123ABCDEF`
searches for `deploy failed in:<#C0123ABCDEF>`. A value that is not a
conversation ID is treated as a channel name, so `-c incidents` and
`-c '#incidents'` both add `in:#incidents`.

`search` needs a user token with the `search:read` scope. That scope is new.
**An existing user must run `dart_slack login` again to receive it** — a
stored token does not gain a scope on its own. Without it, Slack answers
`missing_scope` and the CLI prints the `dart_slack login` hint. Run
`dart_slack auth test` to check the active token.

### Message text

`send`, `reply`, `dm`, and `edit` take the message text from exactly one of
three sources. Giving none of them, or more than one, is a usage error.

| Source | Passes through a shell | Bytes sent |
| --- | --- | --- |
| `--text-file <path>` | no | exactly the file contents |
| `--text-stdin` (or `--text-file -`) | no | exactly the standard input |
| `-t` / `--text` | YES | normalized, see below |

`--file` / `-f` is a different option. It attaches a file to the message.
`--text-file` supplies the text of the message.

#### Cards

`send`, `reply`, and `edit` also take `--card-file <path>` (or
`--card-file -` for standard input). The file holds one provider-neutral
`RichMessage` as JSON, as defined by the shared schema in
WAMF/WAAF_DigitalWorkforce
(`backend/convex/convex/rich_message/rich_message_schema.json`). Give
`--card-file` instead of the three text sources. The card's `fallbackText`
becomes the message `text`.

```json
{
  "fallbackText": "Draft task needs approval: Add Block Kit cards",
  "title": "Draft task needs approval",
  "summary": "Add Block Kit cards to draft notifications.",
  "fields": [{ "label": "Assignee", "value": "Riker" }],
  "links": [{ "label": "Open task", "url": "https://example.com/task" }]
}
```

- The CLI checks the card against the schema before it reads a credential or
  calls the API. A bad card exits 65 with an error that names the field, for
  example `RichMessage.links[0].url: must match ^https?://`, and a JSON line
  `{"ok":false,"error":"invalid_card","field":"links[0].url"}`.
- The card renders to Block Kit with the same rules as the backend renderer.
  The golden tests in `test/src/rich_message/` prove it.
- Slack escapes `&`, `<` and `>`, so a text can grow after the schema check.
  After escaping, the `summary` may have at most 3000 characters and each
  field (`*Label*` and value) at most 2000. A longer one exits 65 and names
  `summary` or `fields[<i>].value`, before any API call.
- Phase 1 cards are static. A card with `actions` or `choice` is refused. Use
  `links` for URL buttons.
- `--card-file` cannot be combined with `--file`.

The schema and golden files are copies. Refresh them with
`dart run tool/sync_rich_message.dart <path-to-WAAF_DigitalWorkforce>`.

#### Why the inline option is the unsafe one

A shell expands a backtick span and a `$( )` span inside a double-quoted
argument. It runs them BEFORE this CLI starts, so the CLI never sees the text
the author wrote:

```sh
python3 -c 'import sys; print(repr(sys.argv[1]))' "field is `printf changed`"
# 'field is changed'
```

The marked-up span is gone and the command output is spliced in. The send then
succeeds, so nothing reports the change. The CLI cannot detect this, because
the shell destroys the evidence before the process starts. The only fix is to
keep the text out of the argument list.

`--text` therefore prints a warning when its value contains `` ` ``, `$(` or
`${`. Read that warning as "this command line is a risky habit", not as "this
message was damaged": a marker that arrives intact proves the shell did NOT
run it that time.

```sh
# Safe. The bytes never meet a shell.
cat > message.md <<'EOF'
Run `dart test` and check $(pwd).
EOF
dart run bin/dart_slack.dart send -c C0123ABCDEF --text-file message.md

# Also safe, and no temporary file.
dart run bin/dart_slack.dart send -c C0123ABCDEF --text-stdin <<'EOF'
Run `dart test` and check $(pwd).
EOF
```

File and standard-input bytes are sent unchanged. They are NOT normalized: no
unescaping, no line-ending rewrite, no control-character stripping. There is no
shell between the author and those bytes, so there is nothing to repair, and
repairing would corrupt a file that deliberately holds the two characters `\`
and `n`.

#### Normalization of inline `--text`

The rest of this section applies to `-t` / `--text` only.

`send`, `reply`, `dm`, and `edit` normalize the `--text` argument before they
call the Slack API. A plain double-quoted shell string does not interpret
backslash escapes, so `-t "line1\nline2"` sends the two literal characters `\`
and `n`, and Slack shows them as text instead of a line break.

The normalization is a safety net for that case:

- The literal `\n`, `\r\n`, `\r`, and `\t` sequences become real control
  characters.
- `\r\n` and lone `\r` line endings become `\n`.
- Other non-printable control bytes (C0 and DEL) are removed. Newline and tab
  are kept.
- Every other backslash sequence is left alone.

#### Keeping a literal backslash-n

The escape hatch is a doubled backslash, but it must survive your shell first.
What the CLI acts on is the BYTES the argument arrives as, not how you spelled
it. In bash double quotes a backslash is only special before `$`, `` ` ``, `"`,
`\` and a newline, so `"\n"` and `"\\n"` pass the SAME two bytes:

| Spelling of `--text` | Bytes the CLI receives | What Slack shows |
| --- | --- | --- |
| `"a\nb"` | `a` `\` `n` `b` | two lines |
| `"a\\nb"` | `a` `\` `n` `b` | two lines — the same bytes, so this is NOT an escape hatch |
| `"a\\\\nb"` | `a` `\` `\` `n` `b` | the literal `\n` |
| `'a\\nb'` | `a` `\` `\` `n` `b` | the literal `\n` |

So use single quotes — `-t 'a\\nb'` — or four backslashes inside double quotes.

The same rule applies to any literal text where a backslash meets `n`, `r` or
`t`. A Windows path is the common one: `-t 'C:\new'` sends `C:`, a newline and
`ew`, because the shell passes `C:\new` and `\n` is then unescaped. Write
`-t 'C:\\new'` to keep the path.

`test/src/cli/message_text_test.dart` pins this table. It runs the spellings
above through `bash` and asserts the argument bytes, so the table cannot drift
from the behaviour.

Text that already holds real newlines, real tabs, and printable characters is
sent unchanged. To make a real newline in the shell, use ANSI-C quoting or a
heredoc:

```sh
dart run bin/dart_slack.dart send -c <channel-id> -t $'line1\nline2'
```

---

## Running Tests

```sh
dart test
```

### With coverage

```sh
dart pub global activate coverage 1.15.0
dart test --coverage=coverage
dart pub global run coverage:format_coverage --lcov --in=coverage --out=coverage/lcov.info
genhtml coverage/lcov.info -o coverage/
open coverage/index.html
```

---

[license_badge]: https://img.shields.io/badge/license-MIT-blue.svg
[license_link]: https://opensource.org/licenses/MIT
[very_good_analysis_badge]: https://img.shields.io/badge/style-very_good_analysis-B22C89.svg
[very_good_analysis_link]: https://pub.dev/packages/very_good_analysis
