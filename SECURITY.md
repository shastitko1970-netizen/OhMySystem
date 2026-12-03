# Security policy

## Reporting a concern

Open the [repository security page](https://github.com/shastitko1970-netizen/OhMySystem/security). If GitHub offers **Report a vulnerability**, use the private form. If it is unavailable, open a public issue asking the maintainer for a private contact channel. Leave the technical details out of that issue.

In private, include the OMS version, Windows build, affected module, expected behavior, observed impact and a minimal reproduction using fictional data. Specify whether the issue affects the installer, portable build or both.

Never attach a complete profile folder, clipboard vault, OAuth response, crash dump, microphone recording or agent transcript. If you accidentally shared a credential, revoke it at its provider before following up.

## Installing a preview

Use the [official releases](https://github.com/shastitko1970-netizen/OhMySystem/releases) and verify the matching SHA-256 file. Current preview installers are unsigned. A matching checksum confirms that your download agrees with the published file. It cannot verify the publisher’s identity.

## Data on your device

- The notebook, saved file copies and Launcher configuration are plain local files. Avoid private credentials in notes and quicklinks.
- Clipboard history and agent session persistence are optional. Saved histories use Windows protection for the signed-in account.
- Note and clipboard search in Launcher have separate switches. Review them before sharing your screen.
- Dictation runs locally. Copying the result to the Windows clipboard can expose it to clipboard managers and sync services.

Read the [storage guide](README.md#privacy-and-storage) and [update guide](docs/updates.md) before sharing diagnostics.
