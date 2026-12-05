<p align="center">
  <img src="docs/assets/agentbar-icon.png" alt="AgentBar icon" width="96" height="96">
</p>

<h1 align="center">AgentBar</h1>

<p align="center">
  <a href="README.zh-CN.md">中文</a>
</p>

AgentBar is a local-first macOS menu bar app for tracking AI coding assistant usage. It scans usage records on your Mac, estimates token and cost totals, and shows local usage plus Codex, Claude, Antigravity, Grok, and DeepSeek quota in the menu bar.

<img src="docs/assets/agentbar-dashboard.png" alt="AgentBar dashboard" width="420">

## Why AgentBar

- See today's, 7-day, and all-time AI coding usage without opening a dashboard.
- Track Codex 5-hour and 7-day quota windows from the menu bar.
- Estimate costs from local token records and configurable budgets.
- Keep usage data local. AgentBar stores normalized records in a SQLite database on your Mac.
- Install with Homebrew, download a release build, or build from source.

## Install

### Homebrew

```bash
brew tap varenyzc1/agentbar
brew install --cask agentbar
```

To upgrade:

```bash
brew update && brew upgrade --cask agentbar
```

AgentBar can detect Homebrew installs and open a Terminal-based Homebrew update flow from the Settings window when a newer release is available.

### GitHub Release

1. Open the repository's **Releases** page.
2. Download `AgentBar-macos.zip` from the latest release.
3. Unzip it and move `AgentBar.app` to `/Applications`.
4. Launch AgentBar.

If macOS says the app is damaged or Settings does not open, remove the quarantine flag and launch it again:

```bash
xattr -cr /Applications/AgentBar.app
```

### Build from Source

Requirements:

- macOS 14 or later
- Xcode Command Line Tools
- Swift 5.9 or later

```bash
git clone https://github.com/varenyzc1/agentbar.git
cd agentbar
./build.sh
open .build/AgentBar.app
```

## Features

<img src="docs/assets/agentbar-menu-bar.png" alt="AgentBar menu bar" width="420">

- Reorder menu bar items in the preview, and place a provider logo before a quota.
- Codex, Claude, and Antigravity 5-hour and 7-day windows shown together.
- DeepSeek Harness balance in the panel, and in the menu bar when that row is enabled.
- Local usage as used tokens, used cost, or remaining budget.
- Local usage summaries for today, 7 days, and all time.
- Subtle sparkline backgrounds on summary cards to show usage trends over time.
- Source breakdowns for tools such as Codex and Claude Code.
- 365-day activity heatmap with a GitHub-style staggered opening animation.
- English and Simplified Chinese interface switching from Settings.
- Pricing-based cost estimates and budget settings.
- Manual scan, cost recalculation, pricing reset, and launch-at-login controls.
- Version display and update checks against GitHub Releases.

## Settings

The menu bar panel groups remaining quota by provider, with aligned 5h and 7d columns. Select a provider to see its detailed quota and reset times. DeepSeek uses that width for the remaining balance. AgentBar follows the system appearance and uses Liquid Glass on macOS 26.

Settings are organized into **Menu Bar**, **Panel modules**, **Refresh**, and **Data**. **Menu Bar** lists local usage first, then each provider. Drag the chips in the preview to change the menu bar order. A quota row can show the 5h and 7d labels, the provider logo, used or remaining percent, and a detailed or compact name.

<img src="docs/assets/agentbar-settings.png" alt="AgentBar settings" width="560">

## How It Works

AgentBar reads local usage files produced by supported coding assistants, parses provider, model, token, and timestamp information, and stores normalized records in a local SQLite database. The app aggregates those records into summary ranges and rolling windows, applies a pricing catalog for cost estimates, and renders the result in a lightweight SwiftUI menu bar interface.

Quota information is separate from local usage totals. When available, AgentBar refreshes quota state over the network and caches it locally so the menu bar remains useful between refreshes.

In **Settings → Menu Bar**, turn a row on to show it. Codex, Claude, and Antigravity keep **5h** and **7d** together as one item. **Detailed** includes the service name once, for example `Claude 5h 25% 7d 40%`. **Compact** omits the name, for example `5h 25% 7d 40%`. Used or remaining, and detailed or compact, apply to both windows. The **5h** and **7d** words can be hidden on their own, and a provider logo can sit in front of the item. Grok and DeepSeek have their own detailed or compact labels. Local usage can show used tokens, used cost, or remaining budget.

Items in the menu bar are separated by `·`.

### Antigravity

AgentBar reads token history from local Antigravity desktop and CLI conversation databases. In **Settings → Panel modules**, enable **Antigravity quota** to see remaining quota by model group and window. Refresh with the desktop app open, or sign in to Antigravity CLI (1.1.11 or later) for quota updates while the desktop app is closed. When neither source is available, AgentBar shows the last successful reading and its timestamp.

In **Settings → Menu Bar**, turn on **Antigravity** to show 5h and 7d together. Each window uses the lowest remaining quota across model groups. Used or remaining, and detailed or compact, apply to both windows.

### DeepSeek

AgentBar uses the DeepSeek API key already stored for DeepSeek Harness. It checks `DEEPSEEK_API_KEY` in the environment and `~/.dsh/.env`, then the `DEEPSEEK_API_KEY` reference in `~/.dsh/.credentials.yaml` or `~/Library/Application Support/dsh-desktop/harness/.credentials.yaml`. With **DeepSeek quota** enabled under **Panel modules**, it requests `https://api.deepseek.com/user/balance` and shows the remaining balance, granted credit, and top-up.

Turn on **DeepSeek** under **Settings → Menu Bar** to show the balance there. Detailed reads `DeepSeek CNY 12.34`; Compact shows the amount only. That menu bar row stays off until you enable it.

### Claude subscription quota

Claude quota uses Claude Code's documented `statusLine` data by default. In **Settings → Refresh → Claude quota**, click **Enable**, then use Claude Code normally; subscription quota fields usually appear after an API response. AgentBar wraps the existing status line command while preserving its input, output, and other settings. **Disable** restores the original configuration. The collector ships in the app bundle and can also be installed with `swift run AgentBarStatusline install`.

The collector saves only quota windows, reset times, observation times, and digests for session/account isolation under `agentbar-statusline/` in the Claude configuration directory. AgentBar checks this local data every 5 seconds without Claude quota requests or Keychain reads. Idle sessions show cached data; repainting an unchanged status line does not renew its age, and expired windows never imply a full quota reset.

Click **Query online** for an explicit fresh lookup or any returned Sonnet/Opus weekly limits. Only this action reads Claude Code's existing OAuth credentials and requests the usage endpoint; it may prompt for Keychain access and respects existing 429 cooldowns. AgentBar never rotates or overwrites credentials. Run `claude auth login` if the login expires. Ordinary scans, refreshes, and saving a proxy do not trigger online lookups.

Claude requests follow the macOS system proxy by default. In **Settings → Refresh → Claude proxy**, choose **Manual**, enter an HTTP, HTTPS, or SOCKS5 address including its port (for example `http://127.0.0.1:7890`), and click **Apply proxy**. This setting applies only to Claude quota requests and outbound IP checks. Proxy authentication in the address is not supported, and a failed manual proxy never falls back to a direct connection. Claude quota network queries run only when explicitly requested.

**Check outbound IP** tests the proxy currently selected in the form, even before applying it. It requests `https://api.anthropic.com/cdn-cgi/trace` using the same network configuration as quota requests and displays the IPv4 or IPv6 address observed by that host at the time of the check. It requires no login, sends no OAuth credentials, and does not save the IP. Changing the proxy clears the result. This diagnostic endpoint may change; a successful IP check does not verify quota access.

The OAuth usage endpoint is not a documented public API and may change. Cached quota is bound to the current credential; expired windows wait for a new measurement rather than assuming a full reset.

## Privacy

AgentBar is designed around local scanning and local storage. It does not need a server to calculate local usage summaries.

Network access is used for:

- Codex quota refreshes, when configured.
- DeepSeek balance refresh, when the panel module or menu bar row is enabled.
- Manual Claude quota lookups using the existing Claude Code login.
- Claude outbound IP checks, only when you click the check button.
- GitHub release checks for updates.
- Homebrew updates, when you choose to update a Homebrew-installed app.

Be careful when sharing screenshots because account names, usage totals, quota timing, and local paths may be visible.

## Development

Run tests:

```bash
swift test
```

Run a local debug build:

```bash
./debug.sh
```

Build the release app bundle:

```bash
./build.sh
```

Repository layout:

```text
.
├── Package.swift                  Swift package manifest
├── build.sh                       Local release app bundle shortcut
├── debug.sh                       Local debug launcher
├── release.sh                     Creates and pushes a version tag for CI
├── LICENSE
├── README.md
├── README.zh-CN.md
├── .github/
│   └── workflows/
│       └── release.yml            CI, release packaging, Homebrew cask update
├── Scripts/
│   └── build_app.sh               App bundle builder used locally and by CI
├── Sources/
│   ├── AgentBar/                  SwiftUI app, menu bar UI, settings, updates
│   └── AgentBarCore/              scanning, parsing, storage, pricing, aggregation
├── Tests/
│   └── AgentBarCoreTests/         core behavior tests
└── docs/
    └── assets/                    README screenshots
```

## Release Process

Releases are built by GitHub Actions when a `v*` tag is pushed. CI runs tests, builds the app bundle, uploads `AgentBar-macos.zip` and `AgentBar-macos.dmg` to GitHub Releases, and updates the Homebrew cask when `TAP_PAT` is configured.

### Daily Development

1. Make your changes and commit:

   ```bash
   git add .
   git commit -m "Your commit message"
   git push
   ```

   Or use the VSCode source control panel: stage changes (⊕), type a commit message, commit (✔), and sync (⇄).

2. Run tests before committing:

   ```bash
   swift test
   ```

3. Test locally with a debug build:

   ```bash
   ./debug.sh
   ```

### Publishing a New Release

Releases are automatic after app or package changes are merged to `main`.

1. Before merging, run tests:

   ```bash
   swift test
   ```

2. Merge the pull request to `main`.

   The `Auto Release` workflow checks whether the merge changed `Sources/` or `Package.swift`. If so, it creates the next `vX.Y.Z` tag and starts the release workflow. Version bumps are inferred from commit messages since the latest release tag:

   - `BREAKING CHANGE:` or a `!` marker, such as `feat!:`, bumps the major version.
   - `feat:` bumps the minor version.
   - Everything else bumps the patch version.

   Add `[skip release]` or `[no release]` to the merge commit message to skip automatic release creation.

3. CI automatically:

   - Runs the test suite
   - Builds the `.app` bundle
   - Packages `AgentBar-macos.zip` and `AgentBar-macos.dmg`
   - Publishes a GitHub Release with both files attached
   - Updates the Homebrew cask (if `TAP_PAT` secret is configured)

4. Monitor the build at **Actions** on the GitHub repository page. Once complete, the release with downloadable assets appears at **Releases**.

To publish manually, create and push a version tag:

```bash
./release.sh 0.2.0
```

This creates a `v0.2.0` tag and pushes it to GitHub, which starts the same release workflow.

## Contributing

Issues and pull requests are welcome. Before opening a PR, please run:

```bash
swift test
./build.sh
```

For UI changes, include a screenshot or short note describing what changed in the menu bar panel or Settings window.

## Credits

- [varenyzc](https://github.com/varenyzc1/agentbar)
- [ZengWenJian123](https://github.com/ZengWenJian123)

## License

Apache License 2.0. See [LICENSE](LICENSE).
