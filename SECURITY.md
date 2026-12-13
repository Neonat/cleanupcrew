# Cleanup Crew security and releases

## Reporting a concern

Use [GitHub Security](https://github.com/Neonat/cleanupcrew/security) if private reporting is available. Otherwise, open an issue asking the maintainer for a private contact channel. Keep technical details, filenames, rule profiles, logs and credentials out of public issues. Share a version number, macOS version and a small example using invented data privately.

## What the app can access

Cleanup Crew is a native app for macOS 14 and later. It runs as the current user with Hardened Runtime and without App Sandbox. It has no privileged helper or background service. Only choose folders you control. Use a standard account and keep backups. Leave Gatekeeper enabled.

- The app uses local JSON rules and filesystem metadata. It has no SQL query interface, web service, network client or third-party Swift package dependencies. Source domains come from macOS download metadata. If database access is added later, use [parameterized queries](https://cheatsheetseries.owasp.org/cheatsheets/SQL_Injection_Prevention_Cheat_Sheet.html).
- Preview writes a guide and report. Moving files requires a separate action. Each move rechecks identity and uses a same-volume, exclusive rename with symbolic link traversal disabled. If a folder changes during a run, review the log and preview again. A batch can finish partially.
- App Leftovers checks installed app metadata and selected locations under the current user's Library. Only five cache, state and log locations qualify for automatic quarantine or restore. Other locations, including preferences and launch agents, require manual review. A missing app match is a heuristic. Inspect the list before moving anything.
- New reports and profiles request mode `0600`. New folders request `0700`. Existing permissions, inherited access rules, cloud sync and backups still apply. Reports can contain full paths, rule names and matched domains. Use a local, unshared folder. The app limits rule profiles to 4 MiB and in-app text previews to 2 MiB.
- Reports open as plain text in the app. CSV export quotes cells and protects formula-like prefixes. Import CSV as text in other tools. [Spreadsheet behavior varies](https://owasp.org/www-community/attacks/CSV_Injection), especially after saving or exporting a second time.

These safeguards do not isolate the app from other processes running as the same user. Avoid concurrent edits, shared writable directories and locations controlled by someone else. No release check is a substitute for testing the final download on a clean Mac or an independent security review.

## Installing from Homebrew

The [Homebrew formula](https://github.com/Neonat/homebrew-tap/blob/main/Formula/cleanupcrew.rb) pins the app source and the portable package by SHA-256. The package contains source code, scripts and Homebrew metadata. Homebrew runs the build in its post-install sandbox and signs the resulting app locally. The nested SwiftPM sandbox is disabled for this step because Homebrew already runs it in a sandbox. The app itself runs with your account's permissions.

Run `cleanupcrew --verify` to check the local signature, bundle contents, runtime flags and linked libraries. This check cannot certify the publisher or detect every unsafe behaviour. Compare the formula's pinned commit to the [app source](https://github.com/Neonat/cleanupcrew) before installing if you need to audit the code.

## Release checklist

Use this checklist to distribute a prebuilt Mac app. A Homebrew source package contains no prebuilt app.

1. Review and commit the intended changes. From a clean checkout, run `Scripts/package-release.sh --check`. It tests the committed Swift sources, builds a local app, extracts a test ZIP and confirms the release verifier refuses ad hoc signing. Build files and synthetic fixtures remain in the printed working directory. This rehearsal requires no Apple credentials.
2. Use a trusted Mac with a current Xcode installation. Configure the signing key and its **Developer ID Application** certificate in Keychain. The script expects one valid identity for the chosen team. Use `xcrun notarytool store-credentials CleanupCrew` interactively to create a Keychain profile. Keep secrets out of Git, shell history, build logs and chat.
3. For an actual submission to Apple, replace `TEAM_ID` below with the ten-character Apple team ID. The final argument is the Keychain profile name.

   ```sh
   Scripts/package-release.sh --release TEAM_ID CleanupCrew
   ```

   The script checks the [Developer ID certificate chain and team](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/), secure timestamp, signature, runtime flags, dependencies, entitlements and bundle contents. It sends the signed application archive to Apple's notary service, requires an accepted result, staples the ticket to the app and creates a fresh ZIP. It verifies the extracted copy with `stapler`, `syspolicy_check` and `spctl` before creating a `dist/release.*/verified` folder. See [Apple's notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) and [custom workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).
4. Inspect Apple's notary log for warnings. Test the final downloaded ZIP with quarantine intact on a clean Mac for each advertised architecture and macOS version. Verify the SHA-256 checksum, first launch, permission prompts, preview, conflicting filenames, quarantine and restore using sample data. Confirm that declining access leaves files untouched. Record the tested commit and team ID.
5. Publish only the verified ZIP and its `.sha256` file. The archive targets the build Mac's architecture. Release notes should state the supported architecture, minimum macOS version, expected signing team and commit. The packaging script never publishes to GitHub. Keep staging folders, test ZIPs, submission archives and private logs local.

To verify an extracted release, use the expected team ID from the maintainer.

```sh
Scripts/verify-app.sh --release /path/to/cleanupcrew.app TEAM_ID
```

Stop if any check fails. Keep the files for inspection and resolve the failure before publishing.
