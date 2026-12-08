# Services and account adapters

## ChatGPT plan · 0.7.0-beta.1 Preview

1. In **Settings → Services**, choose **Continue with ChatGPT** and approve OMS in the browser. Account eligibility and limits are set by ChatGPT.
2. The connection is shared by AI Actions, the command builder, context actions and optional dictation proofreading. **Manage usage** opens your ChatGPT usage settings. **Disconnect** clears local credentials and attempts to revoke the grant.
3. AI requests go directly to the Responses API with storage disabled. Dictation uses TinyASR locally and offers separate consent for sending the recognized text. Windows DPAPI encrypts the OMS connection in the current user's local profile.

[Registration and sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) · [Models and inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference)

## Google desktop setup · 0.6.7 Experimental

1. Create a dedicated Google Cloud project and enable Gmail API, Google Calendar API and Google Drive API. Set up Google Auth Platform branding and add your account as a test user for an external Testing app.
2. Create a **Desktop app** OAuth client. Download its JSON and run `pwsh -File tools/configure-google.ps1 -DesktopJson <path>` from the repository. Keep the JSON private. Do not submit it to GitHub. OMS stores client settings and refresh credentials under the current Windows user's DPAPI protection.
3. Restart OMS, open Settings → Services, choose the services and sign in with Google. Testing mode may require a new sign-in after seven days. Disconnect clears the local grant and attempts remote revocation.
4. Gmail reads up to ten threads per search, defaulting to unread inbox messages. It shows plain text or snippets for HTML-only messages. Drafts are saved to OMS Notes, never sent. Calendar lists up to twenty events in your primary calendar. Optional reminders check every three minutes. Review the local time and title before creating a 30-minute event from mail. Drive lists up to twenty files by metadata. Linking a file replaces the project's previous Drive link. The name and URL remain in the local project JSON after disconnect.

## Notion sync

1. In [Notion developer settings](https://www.notion.so/my-integrations), create an internal connection with Read, Insert and Update content. Give it access only to a dedicated private parent page. Keep the secret out of chat, logs and issues. Pause clipboard recording in other applications before copying it.
2. Open Notes → sync arrows. Enter the connection secret and the parent page link. OMS stores the key and revision hashes in a Windows DPAPI vault. Imported notes use the same local notebook JSON as other notes.
3. Choose Preview → Create page and sync, or import an accessible text page by URL. Import grants ongoing two-way sync for that page. Bookmarks and pins stay local. Use ordinary Markdown notes. Avoid embeds, attachments and nested pages. Incomplete reads stop sync. Notion may normalize Markdown.
4. OMS checks at startup, after local saves and every three minutes while running. Offline edits stay in the notebook. Sync now retries manually. Compare conflicts and choose Keep both to keep an independent local copy and follow Notion on the linked note. Unlink before deleting to avoid a missing-page warning. Deletions never propagate. Disconnect removes the local mapping and key, leaving both copies intact. Revoke the connection in Notion to remove its workspace access.
5. Notion title and body writes are separate. Avoid editing during an active push. If a create request times out, check the destination before retrying to prevent duplicates.

## Telegram desktop setup

1. Register a Desktop app at [my.telegram.org/apps](https://my.telegram.org/apps) or use your existing personal application. Telegram limits each phone number to one API ID. If registration is rate limited, wait before trying again.
2. Open **Settings → Services → Telegram** in OMS. Enter your own API ID and API Hash locally. Scan the QR code from Telegram on your phone under **Settings → Devices → Link Desktop Device**. Enter your two-step password in OMS if asked. Never send keys, QR codes or passwords in chat.
3. Search loaded chats in the island or Launcher. Opening a conversation marks loaded messages as read when online. Select a message, compose a text reply, check its quote and destination, then confirm. If the result is uncertain, check Telegram before retrying. Drafts only last while the panel stays open. Channels are read-only. Attachments use captions or placeholders. Secret chats are excluded.
4. Enable notifications for individual chats. Previews are off initially. The preview switch affects the inbox and island. Mute alerts for an hour or dismiss an individual alert. Sign out from the island to disconnect.

This is a separate TDLib device session. Watching a chat only controls alerts. It does not limit account access to those chats. Windows DPAPI protects the local configuration and TDLib database key. The session database lives under `%LOCALAPPDATA%/IslandBot/telegram`. The release includes the [TDLib native package](https://github.com/ForNeVeR/tdlib.native) and notices in Telegram-LICENSE.txt. It contains no personal API keys.

## Browser shortcuts

Launcher opens an in-app Google search with previews. Only searches typed inside a selected Google service go to Google. ChatGPT, ChatGPT Dots and Notion also have web shortcuts. To use a native app such as Telegram Desktop or ChatGPT, select its installed application result in Launcher. Opening a shortcut does not sign OMS in.

In Notes, use the share icon on a text note, then choose **Copy and open**. OMS places the title and text on the Windows clipboard and opens a fixed web address. Choose a destination, paste with Ctrl+V, review and send or save there. The text can enter clipboard history. No note, query or account identifier goes into the URL. If a browser fails to open, the copy remains available.

## Adapter contract

[ConnectionService](../lib/connections.dart) declares the maximum permissions for each provider. No account provider ships enabled. An adapter binds one service and one account. The future account picker should create one ConnectionAccess per account after consent. Grant lists, full content and writes separately. Never share one account's search results, caches or drafts with another.

- Launcher requests summaries on demand. A detail view requests one body when opened. Keep private results out of the default search and show only a count on the island unless the user enables previews.
- A reply or publication uses a single-use draft. Show the exact service, account, destination and text before approval. Editing any of those fields requires a new draft. A timeout must lead to checking the remote state before another attempt.
- Disconnect disables local access immediately and discards late reads. The provider must cancel its workers, release its session and purge its local cache. A submitted operation might already be accepted remotely.
- Providers should use the system browser for consent, Windows account-protected storage for credentials and bounded background work with backoff. Never package a shared client secret. Local notes remain available offline.

## Proposed provider implementations

These are design targets. No live mailbox, cloud files or messages are loaded by this release.

| Service | First useful flow | Access boundary |
| --- | --- | --- |
| Google account | Choose one identity, then enable only the products wanted | [Desktop OAuth with PKCE](https://developers.google.com/identity/protocols/oauth2/native-app). Request additional access when activating a feature. |
| Gmail | Unread count → thread → read → review a reply | [gmail.readonly](https://developers.google.com/workspace/gmail/api/auth/scopes) for reading. A reply also needs send permission. Plan for Google's restricted-scope verification before public rollout. |
| Drive | Select a file and open it from search | Prefer [Google Picker and drive.file](https://developers.google.com/workspace/drive/api/guides/api-specific-auth) for chosen files. The scope can permit modifications, so OMS should expose read operations only. A whole-drive index requires separate consent. |
| Calendar | Show next event and open the calendar | [calendar.events.readonly](https://developers.google.com/workspace/calendar/api/auth). Keep attendees and details hidden in compact mode. |
| Notion | Choose a parent page and publish one note after preview | [Notion authorization](https://developers.notion.com/guides/authorization/overview). Keep the local note ID, remote page ID and last confirmed revisions together. On conflicting edits offer a comparison or a copy. Never propagate a deletion automatically. |
| Telegram | Unread dialogs → open a thread → confirm a reply | [TDLib](https://core.telegram.org/tdlib) with a [registered application](https://core.telegram.org/api/obtaining_api_id) and separate sign-in. Do not reuse Telegram Desktop session data. |
| ChatGPT and Dots | Open [Dots](https://chatgpt.com/dots), paste a task and read its response in ChatGPT | [OpenAI documents Dots and connected apps](https://help.openai.com/en/articles/20001530-getting-started-with-your-dot). No public API to read a personal Dot's threads was identified. An API conversation created by OMS would be independent. |

### Manual Dots exchange · 0.6.10 Experimental

Launcher → Ctrl+B → ChatGPT Dots prepares a task with a reference. The browser opens the fixed Dots URL without your message in the URL. Review and paste the task in ChatGPT. Copy the response with its original reference and import it from the same OMS command. The last reference persists per command. Check the text before creating a note. No connected service is polled for responses.

### An optional return path for Dots

A shared Notion page could act as an explicit exchange point if your Dot and OMS both have the necessary permissions. Give a task a unique reference, ask the Dot to save its result there and show a link to the updated page in OMS. Label the content as a Notion page, verify its source and show the edit time. No automatic execution of instructions from the page. This needs a real account test and does not expose private ChatGPT conversations.

## Verification

Run `flutter test test/connections_test.dart test/notebook_test.dart`. Tests use synthetic records and mocked browser and clipboard calls. Before enabling a real adapter, test revoked access, two accounts with matching object IDs, offline recovery, double submission, stale responses and a cancelled review.
