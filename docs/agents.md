# AI agents on Windows

![OMS agent settings with sample data](agents.png)

Choose **Settings → AI agent**. The name on the pill, activity card and widget follows the selected source. Click **Sessions** to search retained tasks by agent name, project, step, reply or number. The counts for today only cover tasks and steps still in this journal. The primary source drives the island. Additional sources are opt-in and require their respective adapters. Background sources update Sessions and Projects without taking over the island. When switching the primary source, old sessions remain in the journal. Projects groups the most recent session per agent by project name and avoids linking ambiguous folder names. Only a validated Codex thread ID opens a native chat. Other rows open the recorded OMS session.

In Launcher use **Ctrl+B** to build a reusable handoff. Select an agent or [ChatGPT Dots](https://chatgpt.com/dots), review the task and copy it with a reference. Paste and submit it yourself. Copy the response including its ID and import it from the same command. This exchange is manual. Dots availability depends on [ChatGPT workspace eligibility](https://help.openai.com/en/articles/20001530-getting-started-with-your-dot).

**Codex Desktop** is the default. See the [privacy and project settings](../README.md#codex-and-privacy) for the scope of local monitoring, optional hooks and chat links. Keep Codex selected to use file paste into the visible Codex draft.

## Experimental sources

These adapters have been exercised with synthetic events on Windows. Real client versions, hook policies and shells can differ. Select one adapter, configure it and start a new task. **Last signal** is the time OMS received an event during this monitoring period. A selected name alone does not confirm a working connection.

| Source and official documentation | Setup location | Observed signals |
| --- | --- | --- |
| [Claude Code](https://code.claude.com/docs/en/hooks) | `~/.claude/settings.json` | Prompt, tool name, permission request, completion or failure |
| [Cursor](https://cursor.com/docs/hooks) | `~/.cursor/hooks.json` | Prompt submission, tool and stop status |
| [Gemini CLI](https://geminicli.com/docs/hooks/reference/) | `~/.gemini/settings.json` | Before and after agent, before tool |
| [Antigravity](https://antigravity.google/docs/hooks) | `~/.gemini/config/hooks.json` | Model invocation, tool and stop |
| [OpenCode](https://opencode.ai/docs/plugins/) | `~/.config/opencode/plugins/islandbot.js` | Busy, idle, error and input requests |
| [Hermes Gateway](https://hermes-agent.nousresearch.com/docs/user-guide/features/hooks/) | `~/.hermes/hooks/islandbot/` | Agent start, step and end |

Here `~` means your Windows user profile. Use the client's configured profile if you changed its default. Run both apps under the same Windows account. The adapters do not connect remote sessions or WSL automatically.

1. In the AI agent tab click the source. For Claude Code, Cursor, Gemini CLI or Antigravity use **Copy JSON**. Review [the observer](../agents/island.ps1). Merge only the new entries into your settings. Keep other hooks and avoid duplicate keys. If you move the portable app or switch to the installer, update the absolute path by copying the new configuration.
2. For OpenCode use **Adapters folder**, then copy [islandbot.js](../agents/islandbot.js) to the indicated file location. For Hermes copy the contents of [hermes](../agents/hermes) into the indicated directory. Only install trusted plugins. The plugin runs inside the client.
3. Restart the client, enable approved hooks where required, then start a task. If no event arrives, check the selected source, absolute path, client hook diagnostics and Windows script policy. Keep system protections enabled.
4. Click a notification to see the task in OMS. A request for input moves to the top of Sessions and exposes the **Needs input** filter until the next step or completion. Respond inside the original client. Chat deep links, full replies and direct file paste currently require Codex.
5. To disconnect, remove only the entries or plugin files added above and restart the client. Selecting another source in OMS does not uninstall hooks.

### Local data

The experimental adapters reduce hook payloads to a hashed session identifier, phase, optional project folder name and optional tool name. The scripts omit prompts, answers, arguments and transcripts. No listener port or cloud relay is involved. Short-lived JSON files under `%LOCALAPPDATA%\IslandBot\signals\<agent>` are unencrypted until consumed. Writers check a local activity marker that expires after 35 seconds. If OMS exits unexpectedly, leftover event files can remain until that source is selected again. The optional session journal uses Windows DPAPI. A missing stop can leave a task active until the 30-minute timeout.

## Подключение на русском

В **Настройки → ИИ-агент** выберите источник. Одновременно отслеживается один агент, у него может быть несколько задач. Codex работает как прежде. Остальные подключения экспериментальные, проверены на тестовых событиях.

Для первых четырёх источников в таблице нажмите **Копировать JSON**. Проверьте путь к скрипту и добавьте обработчики в существующие настройки, сохранив остальные записи. Для OpenCode и Hermes откройте **Папка адаптеров** и скопируйте файл или содержимое папки в место из таблицы. Перезапустите клиент, начните задачу и проверьте время последнего сигнала.

Островок показывает этапы работы. Для Claude Code и OpenCode поддерживается состояние «Нужен ответ». Подтверждайте действия в исходном приложении. Щелчок по уведомлению экспериментального агента открывает карточку в «Сессиях». Прямой переход в чат и вставка файлов доступны для Codex.

Временные файлы событий содержат хеш идентификатора, тип события и иногда имена проекта и инструмента. Они не шифруются до обработки и могут остаться после аварийного выхода. Для полного отключения удалите добавленные обработчики или файлы плагина и перезапустите клиент.
