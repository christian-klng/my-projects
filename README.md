# My Projects

A quiet macOS app for keeping all your projects in view: to-do lists, GitHub status and a small
plant that grows when you get things done.

## Install

Requires macOS 26 and Xcode 27. There are no downloads, you build the app on your Mac:

```bash
scripts/package.sh
```

Open the DMG in `build/` and drag **My Projects** into **Applications**. For an update, pull the
latest version, quit the app and do the same again.

The app is not notarized. If you copy the DMG to another Mac, macOS may block the first launch. Allow
it in **System Settings → Privacy & Security → Open Anyway**.

## Sync

The app works without a server and keeps everything on your Mac. To sync several Macs, connect a
PostgreSQL database in the settings (`⌘,`). Paste a URL such as
`postgres://user:password@host:5432/database` into the first field to fill in all of them.

- The app creates its tables itself, in a schema named `my_projects`. The user needs the right to
  create a schema in that database.
- The connection is encrypted unless you turn that off. If the server uses its own certificate
  authority, as databases in Coolify do, choose its CA certificate (PEM) in the settings.
- Prefer a VPN over a publicly reachable database port.
- The password is stored in your keychain.

## GitHub

Click the logo of a project and enter a repository as `owner/name` or paste its address. The project
then shows the latest release and the days since the last commit. An opened project also shows open
issues, open pull requests and whether the checks passed.

Public repositories work right away. For private ones, create a
[fine-grained token](https://github.com/settings/personal-access-tokens/new) with read access to
Contents, Issues, Pull requests and Actions, and enter it in the settings. It is stored in your
keychain.

## Develop

Requires Xcode 27. Open `MyProjects.xcodeproj` and run, or use the command line:

```bash
swift test --package-path Packages/Core
```

The sync tests need a PostgreSQL server and are skipped without one:

```bash
docker compose up -d
```

```bash
TEST_DATABASE_URL="postgres://postgres:development@127.0.0.1:54340/postgres?sslmode=disable" swift test --package-path Packages/Core
```

- `App/` holds the user interface and the icon.
- `Packages/Core/` holds the logic and its tests.

To sign and notarize the DMG, set `SIGNING_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID` and
`APPLE_APP_PASSWORD` for `scripts/package.sh`.
