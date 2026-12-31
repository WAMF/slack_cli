## Unreleased

### Added

- `dm` prints the message link in its receipt: `DM sent to U1 (ts: 1.2,
  link: https://…)`. If Slack cannot give the link, the DM still counts as
  sent and `dm` prints a warning. See WAMF/WAAF_DigitalWorkforce#10525.
- `files download <file-id> [-o <dir>]` saves a message attachment (for
  example a screenshot) to disk. It needs the `files:read` scope. The token
  is only sent to Slack-owned HTTPS hosts, and the saved name cannot leave
  the output directory. See #77.
- `history`, `thread` and `watch` print the file ID beside each attachment
  name: `[attachment: image.png (F0123ABC)]`.

- `send`, `reply`, and `edit` take `--card-file <path>` to post a
  provider-neutral `RichMessage` card as Slack Block Kit. The card is checked
  against the shared schema before any API call, and an error names the
  field. The rendering matches the WAAF backend renderer (golden tests). A
  text that is too long for Slack after escaping is refused the same way. See
  WAMF/WAAF_DigitalWorkforce#8540.

### Breaking

- A second `stream` for the same config directory (`~/.dart_slack`) now exits
  with code 75 before it connects. Use one `stream` command with repeated `-c`
  instead.
- Login now requests `im:read`. Existing OAuth tokens must log in again before
  `info` works on a direct-message conversation.

### Fixed

- `thread` prints every reply in ascending `ts` order across all pages, so
  the last line is always the newest reply. Previously the output followed
  the order of the Slack API pages and could end on an old message. See
  WAMF/WAAF_DigitalWorkforce#10321.
- Socket Mode waits for the WebSocket handshake, contains connection errors,
  closes failed sockets, and preserves retry backoff until connected.
- `watch` reads every page in a polling window before advancing its timestamp,
  preserving chronological output without skipping bursts of messages.
- `stream` prevents competing local listeners and accepts repeated `--channel`
  options to monitor multiple channels through one connection.
- OAuth listens on both IPv4 and IPv6 loopback addresses on the same port,
  with cleanup and fallback for unavailable address families.
- Non-JSON HTTP failures and malformed API responses produce structured errors
  rather than parsing exceptions; Slack error codes and scopes are preserved.
- Direct-message conversation information no longer requires a channel name;
  `info` displays the participant and conversation ID. Login requests `im:read`
  for this operation; existing tokens need reauthorization to gain that scope.

## 0.3.0

### Breaking

- `history` now always ends with a summary line. The line gives the number of
  messages returned and tells you if more exist, also when a page is empty,
  for example `(20 messages returned; stopped at --limit 20; more messages
  available: use --cursor <cursor>)`. It replaces the old
  `(more messages available)` line, which was skipped on an empty page. A
  script that reads `history` output must expect this line. See
  WAMF/WAAF_DigitalWorkforce#4241.

### Added

- `history` takes `--cursor`, `--oldest` and `--latest`, and passes them to
  `conversations.history`. A thread root older than the first page is now
  reachable with the printed cursor or a time range.
- `history --limit` above one Slack page (200) is filled by following
  cursors until the limit is reached or no more messages exist. The maximum
  `--limit` is 10000.
- `history --all` follows cursors until no more messages exist, or until the
  safety limit of 10000 messages (50 requests). The summary line says which
  one stopped it.

## 0.2.0

### Breaking

- The minimum Dart SDK is now 3.13.0 (`environment: sdk: ^3.13.0`, was
  `^3.10.0`). Dart 3.10, 3.11 and 3.12 can no longer resolve this release;
  installs on those SDKs stay on 0.1.0. CI runs on Dart 3.13.0. See #49.
- `--text` is no longer `mandatory` on `send`, `reply`, `dm`, and `edit`.
  Exactly one of `--text`, `--text-file` and `--text-stdin` is now required,
  and giving none or more than one is a usage error (exit 64). Every existing
  command line that passes `--text` keeps working.
- OAuth flow now validates the `state` parameter (CSRF protection). Callbacks without a valid state are rejected.
- HTML characters in OAuth callback responses are now escaped.

### Added

- `search` takes `-p`/`--page` (default 1, a positive integer) and passes it
  to `Slack.searchMessages(page:)`. The `(more results available)` line now
  names the next page, for example `(more results available: use --page 2)`.
  Before this, `search` always read page 1, so the line pointed at results
  the user had no way to reach. See #45.
- `send`, `reply`, `dm`, and `edit` take the message text from a file with
  `--text-file <path>`, or from standard input with `--text-stdin`
  (`--text-file -` is the same thing). Those bytes never pass through a shell,
  so they are sent unchanged: no unescaping, no line-ending rewrite, no
  control-character stripping. Inline `--text` keeps the normalization it has
  today, because a shell-quoted argument is the case that normalization
  repairs. This closes the case where a backtick span or a `$( )` span in a
  double-quoted `--text` argument is run by the shell before the CLI starts,
  which changed the message while the send still reported success.
  `--file` / `-f` is unchanged: it attaches a file, it does not supply text.
- Inline `--text` warns when its value contains `` ` ``, `$(` or `${`. The
  warning names the habit, not a detected fault: a marker that reaches the CLI
  proves the shell did not expand it that time, and a span the shell did expand
  leaves no trace to detect. The message is sent either way.
- `search` command: full-text message search across every conversation the
  authenticated user can see, backed by Slack's `search.messages` method.
  Takes `-q`/`--query` (required), `-l`/`--limit` (default 20), and
  `-c`/`--channel`, which adds the matching `in:` modifier to the query
  without replacing it. Prints channel, timestamp, author, and a snippet for
  each match. Adds `Slack.searchMessages()`,
  `SlackApiClient.searchMessages()`, the `SlackSearchMatch` model, and the
  `search:read` OAuth scope. **Existing users must run `dart_slack login`
  again to receive `search:read`;** a stored token does not gain a new scope
  on its own.
- `AuthenticatedCommand.validateArguments()`: an optional hook that runs
  before any credential is resolved. A usage error does not depend on a
  token, so a command called with wrong arguments now answers the same way
  whether or not the user is logged in. The default accepts everything, so
  every existing command behaves exactly as before. `search` uses it.
- `send`, `reply`, and `dm` accept a `--file <path>` option to attach a local
  file to the posted message (with `--text` as the accompanying comment).
  Backed by `Slack.uploadFile()`, which drives Slack's current (non-deprecated)
  three-step external upload flow: `SlackApiClient.getUploadUrlExternal()`,
  `uploadFileBytes()`, and `completeUploadExternal()`. Adds the `files:write`
  OAuth scope.
- `history`, `thread`, and `watch` now show a `[attachment: <name>, ...]`
  indicator when a message carries files, via `SlackMessage.attachmentSuffix`.
  Previously an inbound attachment (screenshot, spec, log export) was silently
  dropped from the printed transcript even though `SlackMessage.files` already
  parsed it.
- `canvas read` command to fetch a canvas's markdown body. Slack has no
  `canvases.get` method, so the content is read by looking up the canvas's
  backing file with `files.info` and downloading its `url_private_download`
  body. Prints to stdout or writes to a file with `--output`. Backed by
  `Slack.readCanvas()`, `SlackApiClient.filesInfo()`, and
  `SlackApiClient.downloadFile()`. Adds the `canvases:read` and `files:read`
  OAuth scopes. Enables reading a huddle's notes canvas; note that Slack
  exposes no API for huddle *audio* transcripts.
- `status` command (`status set` / `status clear`) wrapping `users.profile.set`:
  set or clear the authenticated user's custom status with `--text`, `--emoji`,
  and `--expires-in` (a stale-status safety net mapped to `status_expiration`).
  Requires a user token with the `users.profile:write` scope (now requested by
  `login`); bot tokens get a descriptive `not_allowed_token_type` error.
- `Slack.setStatus()` / `Slack.clearStatus()` facade methods and
  `SlackApiClient.usersProfileSet()`.
- Authenticated commands fall back to the `SLACK_TOKEN` environment variable (read from the process environment or a `.env` file, like the OAuth secrets) when no `~/.dart_slack/credentials.json` is present, so the CLI works in non-interactive contexts (CI, containers, agent workspaces) without an interactive `login`.
- `Slack` facade with typed return values (`SlackMessage`, `SlackChannel`).
- `Slack.fromStore()` factory for creating an instance from saved credentials.
- CSRF protection via OAuth `state` parameter.
- HTML escaping in OAuth callback server responses.
- CLI commands: `history`, `thread`, `info`, `members`, `users`, `whois`, `edit`, `delete`.
- `canvas` command group (`create`, `edit`, `delete`) for Slack canvases, backed by `Slack.createCanvas`/`editCanvas`/`deleteCanvas` and the `canvases.create`/`canvases.edit`/`canvases.delete` API methods. `create` accepts inline `--content` or a `--file`, an optional `--title`, and an optional `--channel` to tab the canvas into a channel; `edit` supports `replace`/`append`/`prepend` modes. Adds the `canvases:write` OAuth scope.
- `watch` command for poll-based channel monitoring using a user token.
- `stream` command for real-time channel streaming via Socket Mode (`xapp-*` token).
- `SocketModeClient` library for WebSocket-based Socket Mode connections with automatic reconnection.
- Tests for `OAuthFlow`, `SlackApp`, `AuthenticatedCommand`, `ChannelsCommand`, `SocketModeClient`, `SocketModeEvent`, and `StreamCommand`.

### Changed

- Development: adopt `very_good_analysis` 11.0.0. Its formatter setting
  `trailing_commas: automate` reformats the sources, and its new lints are
  fixed. The format gate now gives the same result on Dart 3.13.0 and on the
  current stable SDK, which closes #40.
- `send`, `reply`, and `dm` now surface the posted message's `ts` on the
  success line (e.g. `Reply sent to thread <root> in <channel> (ts: <ts>).`).
  The `ts` was already fetched and modeled — it was just discarded before
  printing — so a coworker can now capture the reply's own `ts` for
  thread-affinity routing (`dw conversation record-reply -m <ts>`).
- `history` and `thread` now prefix each message line with its `ts`
  (`[<ts>] <user> text`), giving a machine-parseable timestamp column.
- `thread` now always echoes the root message first, then prints
  `(no replies yet)` plus a `dart_slack history -c <channel>` pointer when a
  thread has no replies (previously it printed a bare `No replies found.` with
  no root context, leaving thin-wake agents context-less).

- `OAuthFlow.execute()` now uses `return await` so errors from token exchange propagate through `try/finally` correctly.

### Changed

- GitHub Actions: upgraded `actions/checkout` to v4, pinned Dart SDK to `3.10.0`, added `permissions: read-all`, gated `semantic-pull-request` on PR events only, added `bin/**` to path triggers.
- Removed deprecated `enable-beta-ecosystems` from Dependabot config.

### Removed

- Removed the pub.dev update check and the `update` command. `dart_slack` is
  not published to pub.dev (it is distributed via GitHub + tool provisioning),
  so `pub_updater.getLatestVersion('dart_slack')` always 404'd: the
  post-command auto-check logged `Failed to check for updates.` to stderr on
  every invocation, and `dart_slack update` could never succeed. Dropped the
  `_checkForUpdates()` call, the `update` command, and the `pub_updater`
  dependency.

### Fixed

- `search` now cuts a long match after 200 user-visible characters
  (graphemes), not after 200 runes. A flag is two runes and a family emoji is
  seven, so a rune cut could split one and print the wrong glyphs. Text
  without multi-rune characters is cut at the same place as before. See #47.
- `search` now rejects a `--limit` above 100 with a usage error (exit 64).
  Slack documents `count` on `search.messages` in the range 1 to 100, so
  `-l 500` used to send `count=500` and return a different number of matches
  than asked for, without a warning. The `--limit` help text now names the
  range. See #46.
- `search` now rejects a `--channel` value that holds whitespace, or that is
  only `#`, with a usage error (exit 64). A Slack channel name cannot contain
  whitespace, so `-c "my channel"` used to build the broken modifier
  `in:#my channel` and search the wrong place without a warning. See #44.
- A command called without a mandatory option, such as `history` with no
  `--channel`, now prints that command's usage and exits 64 (#42). It used
  to crash with an unhandled `ArgumentError` and a Dart stack trace. The
  check runs before any credential is read, so the answer is the same with
  or without a login.
- The OAuth token, the Socket Mode app token and the local TLS key are no
  longer readable by other users, not even briefly, while they are written
  (#33). On macOS and Linux, `~/.dart_slack` is now set to mode 700 before
  anything is written into it. `credentials.json` and `config.json` are
  written to an empty temp file that is set to mode 600 first, then renamed
  into place. Before, the file was written with the default permissions and
  set to 600 only afterwards. `CredentialsStore` and `OAuthFlow` also fall
  back to `USERPROFILE` when `HOME` is not set, like `AppConfigStore` does.
- A save of `credentials.json` or `config.json` now fails with a clear error
  when `chmod` exits non-zero, and removes its temp file (#64). Before, the
  exit code was ignored, so a file could keep the default mode. A save also
  removes `<name>.<pid>.<random>.tmp` files that an interrupted save left in
  `~/.dart_slack`, but only when they are older than 1 hour and were not
  created by the same process. A save writes through a handle that it opens
  before `chmod`, so if another process removes its temp file, the save fails
  and never writes a file that is not 600.

- `send`, `reply`, `dm`, and `edit` now normalize `--text` before they build
  the Slack API request (#35). A plain double-quoted shell string does not
  interpret backslash escapes, so `-t "line1\nline2"` used to reach Slack as
  the literal characters `\` and `n` and rendered as broken text instead of a
  line break. The literal `\n`, `\r\n`, `\r`, and `\t` sequences now become
  real control characters, `\r\n` and lone `\r` line endings become `\n`, and
  stray non-printable control bytes (C0 and DEL) are stripped while newline
  and tab are kept. Text that already holds real newlines, real tabs, and
  printable characters is unchanged byte-for-byte. To keep a literal
  backslash-n, pass the three bytes `\\n`: in bash that is `-t 'a\\nb'` (single
  quotes) or `-t "a\\\\nb"` (four backslashes). Inside double quotes `"\\n"`
  passes the same two bytes as `"\n"`, so it is NOT an escape hatch.
- `info` reported `Members: 0` for channels that demonstrably have members,
  contradicting `members` run against the same channel (#27).
  `conversations.info`'s `num_members` field is frequently stale or
  unpopulated; `info` now counts members by paginating
  `conversations.members`, the same call `members` uses.
- Auth failures (`invalid_auth`, `token_revoked`, etc.) now also emit a
  machine-readable `{"ok": false, "error": "<code>"}` JSON line on stderr
  alongside the human-readable message, so "exit 0 = sent" style checks can
  branch on the error code instead of regex-matching text. Network failures
  emit `{"ok": false, "error": "network_error"}` the same way. Non-zero exit
  on these failures was already in place via `AuthenticatedCommand`'s shared
  error handling (#23).
- Added `auth test`, a first-class `auth.test` wrapper that validates the
  current token and exits non-zero on failure, so a pre-flight health check
  no longer has to piggyback on an unrelated command like `channels` (#23).
  Backed by `Slack.authTest()`, `SlackApiClient.authTest()`, and the new
  `SlackAuthIdentity` model.

## 0.1.0

- Initial release.
