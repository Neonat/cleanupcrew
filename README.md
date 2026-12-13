# cleanupcrew

A native macOS app for reviewing and organising a Downloads folder. It builds a sort plan, moves files into named folders, identifies deletion candidates, and quarantines selected app leftovers with a restore path.

Cleanup Crew starts with general file categories. Add your own projects, subjects and folders in **Rules**. Every macOS user has a separate local profile.

[Install with Homebrew](#install-with-homebrew) · [Video](#video) · [Privacy and network](#privacy-and-network) · [Workflow](#workflow) · [Personal rules](#personal-rules) · [Build and run](#build-and-run) · [Stack and architecture](#stack-and-architecture) · [Protection rules](#protection-rules) · [Security and releases](SECURITY.md)

## Video

**[Click the cover to watch the 24-second demo](https://neonat.github.io/cleanupcrew/?autoplay=1#demo)** · [Watch the 12-second reel](https://neonat.github.io/cleanupcrew/#reel)

[![Watch the 24-second Cleanup Crew demo showing how one rule groups Lantern Festival files](docs/media/lantern-festival-poster-play.jpg)](https://neonat.github.io/cleanupcrew/?autoplay=1#demo "Watch the Cleanup Crew demo")

**You know they belong together. Now Cleanup Crew does too.** The video follows an example rule that groups `LanternMix.wav`, `LanternPoster.jpg`, `LanternStage.png`, and `灯り_ライブ.jpg` under **Projects → Lantern Festival**. It shows how someone can teach Cleanup Crew which files belong together. This rule and its sample files are only in the video; they are not shipped with the app.

Cleanup Crew is a personal, not-for-profit project. The demo uses original illustrations and synthetic files. Its soundtrack uses ["Happy Dance" by HoliznaCC0](https://freemusicarchive.org/music/holiznacc0/power-pop/happy-dance-2/), published under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/), mixed with original interface sounds. See the [media notes](docs/media/README.md) for provenance.

The MIT license covers the software; the cover and videos are separate demo media. The music retains its own CC0 dedication.

## Install with Homebrew

You’ll need macOS 14 or later, [Homebrew](https://brew.sh/) 7 or later and Swift 6 from Xcode or its Command Line Tools. If Swift is missing, run `xcode-select --install` first.

In Terminal, install Cleanup Crew and open it.

```sh
brew install Neonat/tap/cleanupcrew
cleanupcrew
```

Homebrew calls a repository of installation recipes a *tap*. `Neonat/tap` is shorthand for [Neonat/homebrew-tap](https://github.com/Neonat/homebrew-tap), where the [Cleanup Crew formula](https://github.com/Neonat/homebrew-tap/blob/main/Formula/cleanupcrew.rb) lives. Homebrew adds it automatically.

Homebrew checks the source package against the formula’s SHA-256 checksum. Your Mac then compiles and signs the app locally. No paid Apple Developer account is needed. Leave Gatekeeper enabled.

Running `cleanupcrew` opens the app and leaves your files in place. Choose a folder and select **Preview Sort** to review each file’s destination before moving anything.

| To | Run in Terminal |
| --- | --- |
| Open Cleanup Crew | `cleanupcrew` |
| Show the app in Finder | `cleanupcrew --reveal` |
| Check the installed version | `cleanupcrew --version` |
| Verify the local signature and app files | `cleanupcrew --verify` |
| Update after quitting the app | `brew update && brew upgrade Neonat/tap/cleanupcrew` |

A successful `cleanupcrew --verify` ends with `Local signature and bundle checked. Public distribution is blocked.` This copy has an ad hoc signature and no Apple notarisation ticket. Share the install command so others can build their own copy.

If compilation was interrupted, check that `swift --version` reports Swift 6 or later, then run `brew postinstall Neonat/tap/cleanupcrew`. Your [personal rules](#personal-rules) live outside the Homebrew installation.

## Privacy and network

Cleanup Crew runs its sorting and cleanup checks locally. Opening the app, previewing a sort, moving files, and reviewing leftovers do not call ChatGPT or another online model. The app has no API key, account, telemetry, or network client. It reads download-origin metadata already stored by macOS; it does not visit the source websites. The demo's soundtrack is embedded in the video; playing it does not call a music service.

Rules stay in a per-user file under `~/Library/Application Support/CleanupCrew/Profiles`. Reports remain under `Codex Sort/_CleanupCrew Logs` in the folder you select and contain full file paths and match reasons. If that folder is cloud-synced or shared, your own sync or sharing settings may expose those reports. New reports use owner-only file permissions where the filesystem supports them. Cleanup Crew runs with your macOS user permissions. Packaged builds use Hardened Runtime. App Sandbox is off. See [Security and releases](SECURITY.md) for the limits of these protections.

### Share a report safely

Choose **Export Redacted** in the app header, select a report, then review the counts before choosing a folder. Each export creates a new CSV. Only standard labels and totals across all pages are included. Filenames, project names, rule details, full paths, emails, IP addresses and free-text errors are omitted. Counts can still reveal something about your work. The export stays on your Mac until you share or sync it.

Keep detailed reports private. They can include addresses or personal information in filenames or match reasons. Older files may have broader permissions. Exporting a summary leaves those files alone.

### Third-party services

- **Demo** — [GitHub Pages logs visitor IP addresses for security](https://docs.github.com/en/pages/getting-started-with-github-pages/what-is-github-pages#data-collection). The player uses local assets, has no analytics scripts and collects no emails. It sends no referrer when you follow a link.
- **Installation** — GitHub and Homebrew receive network requests when you download, install or update. GitHub handles account information under its [privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement). [Homebrew analytics](https://docs.brew.sh/Analytics) can include package names, options and system details. Check your setting with `brew analytics`. To opt out for one command, prefix it with `HOMEBREW_NO_ANALYTICS=1`.
- **Support** — GitHub issues are public. Keep your rules and detailed logs private. Share a redacted summary or invented examples when asking for help.

## Workflow

1. Choose a Downloads-like folder and select **Preview Sort**. Use the category filter to see its definition and select a file to see its full source, destination, and reason.
2. **Move All** applies every proposed move, including items hidden by the category filter. **Open Category Guide** explains current and older folders. **Reports** displays the preview and move log as plain text in Cleanup Crew. Use **Show in Finder** for larger reports.
3. Scan `Codex Sort` for deletion candidates. Move selected `Very Likely Safe` and `Probably Safe` tiers into `_Delete Review`.
4. In **App Leftovers**, scan common user Library locations for data whose app does not appear installed.
5. Review the results and move eligible tiers into `~/Library/Application Support/CleanupCrew/Quarantine`.
6. Refresh the quarantine list and restore app leftovers if needed. A conflicting destination receives a suffix instead of being overwritten.

The Sort, Delete Review, App Leftovers and Quarantine tables show up to 100 rows per page. Filtering resets the page. Actions such as Move All apply to the full set of eligible items, including other pages and filtered rows. Markdown review summaries show the first 250 entries per tier and flag omitted rows. The matching detailed CSV contains the complete list.

File moves and quarantine preserve the files for your review. You decide what to delete in Finder. A risk tier is a heuristic classification and still requires review. Downloads candidates and Library leftovers use different quarantine locations.

## Personal rules

Choose **Rules** in the sidebar, then **Add Rule**. Choose Projects, School or My Folders and give the destination a single folder name. You can match a filename phrase, a file extension, a source website, a time window or a combination.

**Choose Example** shows the details macOS recorded for a file. In **Use Details**, pick the fields you want to keep. For a series of downloads, set **From** using the first file and **Through** using the last. Add a website or file type to narrow the match. The example stays in place. The profile saves the chosen conditions without the example path or full web address.

For example, a workshop organiser could create a project called Annual Workshop. Enter `example.org` under Source websites, `pdf, pptx` under File extensions and the event dates under Download time. This groups PDFs and slide decks from that site during the event even when their names differ.

- A file must meet every filled condition. Commas give alternatives within a condition.
- Filename phrases use whole words and ignore case, accents, spaces between words and punctuation. Website filters include subdomains and use the origin or referring site saved by macOS.
- Time windows include both boundary minutes. The matcher uses the most recent recorded download date, falling back to the time the item entered the folder. A required field with missing metadata cannot match.
- A personal rule takes precedence over general file types. Conflicting destinations or a personal rule that overlaps an admin document go to **Needs Review**. Installers, packages, hidden items, incomplete downloads, links and folders keep their built-in handling.
- Editing a rule clears the current preview. Run **Preview Sort** again. Existing sorted items stay in place.

The local profile lives at `~/Library/Application Support/CleanupCrew/Profiles/Sorting Rules.json`. It is separate from the app and source tree. Reports contain file paths and match reasons. They stay in the selected folder under `Codex Sort/_CleanupCrew Logs`.

## Build and run

Use macOS 14 or later and a Swift 6 toolchain from Xcode or its command-line tools. The Swift package has no external dependencies.

```sh
git clone https://github.com/Neonat/cleanupcrew.git
cd cleanupcrew
Scripts/build-app.sh
```

The script produces an ad hoc signed app at `dist/cleanupcrew.app` for this Mac. It keeps the previous bundle in a build subfolder under `dist`. Open the new bundle in Finder.

**Keep this local build on your Mac.** The Homebrew tap distributes source code. Any prebuilt app we publish must pass Developer ID signing, Apple notarisation, ticket stapling and macOS distribution checks. [Read the release checklist](SECURITY.md#release-checklist) before sharing a binary.

Run a debug build from the repository root.

```sh
env CLANG_MODULE_CACHE_PATH=.build/module-cache SWIFTPM_CACHE_PATH=.build/cache \
	swift run --cache-path .build/cache cleanupcrew
```

No account, API key, or server configuration is required. macOS file permissions still control which folders the app can access.

## Stack and architecture

| Choice | Role in cleanupcrew |
| --- | --- |
| SwiftUI and AppKit | Provide the native folder picker, report tables, tabs, and file-location controls. |
| Swift actor, Foundation and Darwin file APIs | Keep planning and file operations in the cleanup engine, separate from interface state. |
| CryptoKit SHA-256 | Identify exact duplicate file contents during deletion-candidate scans. |
| Plain-text, Markdown, and CSV reports | Record plans, moves, and restore outcomes under `Codex Sort/_CleanupCrew Logs`. |
| Swift Package Manager and shell scripts | Build the app and check the extracted bundle before distribution. |

The engine classifies files using names, paths, extensions, content hashes, and installed-app information. Each preview explains why the engine chose a destination.

| Source | Responsibility |
| --- | --- |
| [RulesView.swift](Sources/CleanupCrew/RulesView.swift) | Local rule list and editor |
| [SortRule.swift](Sources/CleanupCrew/SortRule.swift) | Rule validation, metadata matching and conflicts |
| [RuleStore.swift](Sources/CleanupCrew/RuleStore.swift) | Versioned, per-user JSON profile |
| [ContentView.swift](Sources/CleanupCrew/ContentView.swift) | Folder selection, reports, quarantine, and restore controls |
| [CleanupEngine.swift](Sources/CleanupCrew/CleanupEngine.swift) | Plans, classifications, duplicate checks, file moves, and logs |
| [Models.swift](Sources/CleanupCrew/Models.swift) | Categories, risk tiers, candidates, and summaries |
| [SafeFiles.swift](Sources/CleanupCrew/SafeFiles.swift) | Private file creation, bounded reads and exclusive moves |
| [ReportText.swift](Sources/CleanupCrew/ReportText.swift) | Filename display, CSV quoting and Markdown formatting |
| [build-app.sh](Scripts/build-app.sh) and [bundle-app.sh](Scripts/bundle-app.sh) | Local compilation and the shared app packaging and signing step |
| [package-release.sh](Scripts/package-release.sh) and [verify-app.sh](Scripts/verify-app.sh) | Public signing, notarization and checks on the extracted app |

## Protection rules

Top-level sorting preserves files that are already inside `Codex Sort` and leaves named archive folders in place. Ordinary folders, unmatched types, and items with competing rules appear under **Needs Review** and stay in the selected folder. Hidden items, incomplete downloads, and links stay in place. If a source changes or a destination becomes occupied after preview, run a new preview for that item. Moves require same-volume exclusive renames. Linked paths and unsupported moves fail without a copy-and-delete fallback.

Candidate scans protect `Projects`, `My Folders`, `Personal and Admin`, its legacy folder `Personal_Admin_Sensitive`, `School`, the guide and logs, and `_Delete Review`. They skip app-bundle interiors, project folders, and unsorted folder-review areas. A folder name alone cannot establish that an archive was extracted. Before staging a duplicate, the engine checks both copies again.

Library scans protect Apple and system data, browsers, password managers, chat apps, cloud, photo and mail data, Microsoft and OpenAI state, and matches to installed apps. App containers, preferences, Application Support, group containers and launch agents require manual review. Automatic quarantine and restore are limited to eligible items under Caches, Logs, Saved Application State, HTTPStorages and WebKit. Inspect other items directly in Finder.

## Development and use

Run `swift test` from the repository root. The suite uses synthetic files and isolated profiles to check matching, saved rules, protected folders, and changes between preview and apply.

After quarantining Downloads candidates, inspect `_Delete Review` before any manual deletion. For app leftovers, remove the app first, review the scan, then keep the quarantine while checking your usual apps. **Restore All** restores the listed Library leftovers. Permanent deletion remains a separate manual decision.

## License

[MIT](LICENSE), copyright 2026 Nat.
