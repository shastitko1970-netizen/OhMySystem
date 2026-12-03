# Customize OMS Launcher

Press **Ctrl+Alt+L** and open **Customize launcher**. Choose the kind of shortcut you want.

| Option | Try it |
| --- | --- |
| Quicklink | Name a link `issues`, enter `https://github.com/shastitko1970-netizen/OhMySystem/issues` and save. Search for `issues` to open that page in your default browser. |
| Custom command | Name a command `deep work`, find **Start focus · 45 min**, select it and save. You can also select an installed app. |
| Extension | Paste a command pack, review the destinations, then add it. Search for the pack name to see all its actions. |

Select an existing shortcut to edit it. Use the switch beside an extension to disable or re-enable the entire pack. Choose the trash can and confirm with the checkmark to remove a shortcut or extension.

## Make a command pack

Select **Extension → Use example → Review** for a working preview. You can also paste this JSON and choose **Review**.

```json
{
  "version": 1,
  "name": "Writing desk",
  "commands": [
    {"title": "Draft an idea", "target": "notes"},
    {"title": "Writing sprint", "target": "timer25"},
    {"title": "Dictionary", "target": "https://www.wiktionary.org/"}
  ]
}
```

Check each destination, then choose **Add extension**. Installing a pack does not run its actions. To update a pack, remove the old one and add the edited JSON.

Version 1 packs are declarative. Commands can point to an HTTP or HTTPS address or an existing action ID. They cannot run scripts, access private search results, set permissions or install programs. A web link opens in your browser when you run it. Use **Custom command** to select a locally installed app. App IDs are specific to your machine and cannot be imported from packs.

| Category | Example targets |
| --- | --- |
| Workspace | `notes`, `clipboard`, `files`, `sessions`, `widgets` |
| Focus and music | `timer5`, `timer15`, `timer25`, `timer45`, `player`, `spotify` |
| Preferences | `preferences`, `appearance`, `shortcuts`, `voice`, `updates` |
| Windows | `sound`, `display`, `network`, `bluetooth`, `explorer`, `notepad` |
| Window placement | `windowLeft`, `windowRight`, `windowCenter`, `windowMaximize`, `windowRestore` |
| Virtual desktops | `desktopNew`, `desktopLeft`, `desktopRight`, `taskView` |

Each pack needs a unique name and 1–32 actions. Titles must be unique within the pack. Use up to 96 characters per name or title and up to 65,536 characters per manifest. OMS checks the whole pack before saving it.

## Private search

**Note contents** and **Clipboard history** are separate switches. Both start off. Enable only the sources you want to search. Clipboard results also require active clipboard history. Turning off a search permission leaves the original notes or clipboard items intact.

OMS stores command definitions, quicklinks and permissions in `%LOCALAPPDATA%\IslandBot\launcher.json` for your Windows account. This file is plain text. Do not put passwords or access tokens in URLs. OMS keeps the note and clipboard data in their existing stores.
