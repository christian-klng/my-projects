# My Projects

A quiet macOS app for keeping all your projects in view: to-do lists, GitHub status and a small
plant that grows when you get things done.

> Early development. The app currently shows only an empty window. See [PLAN.md](PLAN.md) (German)
> for what is coming.

## Install

Requires macOS 26 or later. There is no release yet. Once there is one:

1. Download the DMG from [Releases](https://github.com/christian-klng/my-projects/releases).
2. Drag **My Projects** into **Applications** and open it.
3. The app is not notarized yet, so macOS blocks the first launch. Allow it in
   **System Settings → Privacy & Security → Open Anyway**.

## Develop

Requires Xcode 27. Open `MyProjects.xcodeproj` and run, or use the command line:

```bash
swift test --package-path Packages/Core
```

```bash
scripts/package.sh 0.1.0
```

- `App/` holds the user interface and the icon.
- `Packages/Core/` holds the logic and its tests.

## Release

Pushing a tag such as `v0.1.0` builds the DMG and publishes it as a GitHub release.

To sign and notarize releases, add these repository secrets: `CERTIFICATE_P12` (base64),
`CERTIFICATE_PASSWORD`, `SIGNING_IDENTITY`, `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD`.
