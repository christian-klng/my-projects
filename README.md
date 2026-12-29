# My Projects

A quiet macOS app for keeping all your projects in view: to-do lists, GitHub status and a small
plant that grows when you get things done.

> Early development. GitHub status is not built yet. See [PLAN.md](PLAN.md) (German) for what is coming.

## Install

Requires macOS 26 or later. There is no release yet. Once there is one:

1. Download the DMG from [Releases](https://github.com/christian-klng/my-projects/releases).
2. Drag **My Projects** into **Applications** and open it.
3. The app is not notarized yet, so macOS blocks the first launch. Allow it in
   **System Settings → Privacy & Security → Open Anyway**.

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

Build the DMG:

```bash
scripts/package.sh 0.1.0
```

- `App/` holds the user interface and the icon.
- `Packages/Core/` holds the logic and its tests.

## Release

Pushing a tag such as `v0.1.0` builds the DMG and publishes it as a GitHub release.

To sign and notarize releases, add these repository secrets: `CERTIFICATE_P12` (base64),
`CERTIFICATE_PASSWORD`, `SIGNING_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`.
