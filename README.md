# Chrome Profile Router

A small macOS app that opens links from other apps in a configured Chrome profile and brings Chrome's window to the front. Link launches do not open the router's management or update windows. Open the app directly to manage settings and updates. URL launches exit after handing links to Chrome and finishing any automatic update check.

## Install

Requires **macOS 13 or later** and **Google Chrome**. The download supports both Apple Silicon and Intel Macs. Xcode and Swift are not required.

1. Download `Chrome-Profile-Router-<version>-universal.zip` from [Releases](https://github.com/kuma0128/chrome-profile-router/releases/latest).
2. Extract it and move **Chrome Profile Router.app** to **Applications**.
3. Open the app to create your settings and display the management window. Choose **Open Settings File…** (**設定ファイルを開く…**) to configure your profiles.

The app uses ad-hoc signing and is not notarized by Apple. If macOS blocks the first launch, open **System Settings → Privacy & Security → Open Anyway** after attempting to open it, only if you trust the download. See [Apple's instructions](https://support.apple.com/en-us/102445).

Starting with **1.0.10**, each release ZIP has a GitHub build provenance attestation, and release files cannot be changed after publication. Before opening a new download, you can confirm that this repository's release workflow built it:

```sh
gh attestation verify Chrome-Profile-Router-<version>-universal.zip --repo kuma0128/chrome-profile-router
```

Starting with **1.0.5**, the app checks for updates about once a day while in use. In **1.0.8 and later**, automatic checks run quietly: they do not open windows, show a Dock icon, or request attention. If the management window is already open, an available update is shown in its status text. Open the app and choose **Check for Updates…** (**更新を確認…**) to download and install an update. Sparkle's update window also offers postponing or skipping a version. Settings are preserved.

Open the app directly to check for updates at any time or turn automatic checks off. The app does not run an always-on background service, and installs only after you choose to update. Failed automatic checks do not block links. Updates and their feed are verified with an Ed25519 signature.

**1.0.4 and earlier:** replace the app manually once to enable in-app updates. You can also keep updating manually using the ZIP downloads.

## Language

Starting with **1.0.7**, the app supports English, Japanese, Chinese (Simplified and Traditional), Korean, Spanish, French, German, Italian, Portuguese (Brazil and Portugal), Russian, and Arabic. macOS selects the supported language that best matches your preferred languages, falling back to English if none match. Region and keyboard settings do not choose the interface language.

To change only this app's language, use **System Settings → General → Language & Region → Applications**, add **Chrome Profile Router**, and choose a supported language. Restart the app to apply the change. Management, update dialogs, errors, and command-line help follow this setting. Configuration keys, profile names, and JSON output stay unchanged.

Update dialogs use Sparkle's bundled translations. Some messages, particularly in Arabic, are not translated upstream and fall back to English.

## Configure

Edit `~/.config/chrome-profile-router/config.json`, created on first launch. For example:

```json
{
  "defaultProfile": "personal",
  "profiles": {
    "personal": "Default",
    "work": "Profile 1"
  },
  "rules": [
    {
      "host": "work.example.com",
      "profile": "work",
      "includeSubdomains": true
    }
  ]
}
```

- Find each profile's directory name in **chrome://version → Profile Path**. Use an existing directory; an unknown name may cause Chrome to create a new profile.
- The first matching host rule wins. Other URLs use `defaultProfile`.
- Host rules accept Unicode domains (such as `例え.テスト`) and their ASCII/Punycode form (`xn--r8jz45g.xn--zckzah`). Matching ignores case and a final dot, and treats percent-encoded Unicode in incoming URL hosts the same as Punycode. Enter only a domain name in a rule, without a scheme, path, port, or percent escapes.
- Set `includeSubdomains` to `true` to include subdomains, or `false` for an exact host match.
- Changes take effect on the next link. Keep personal rules in the user config; the repository's `config.json` is a sample.

## Use

Select **Chrome Profile Router** in **System Settings → Desktop & Dock → Default web browser**. Links opened from other apps will now use your rules. Links clicked inside Chrome are unaffected.

To try it without changing your default browser:

```sh
open -a 'Chrome Profile Router' 'https://example.com/'
```

To check settings or preview routing without opening Chrome:

```sh
router='/Applications/Chrome Profile Router.app/Contents/MacOS/ChromeProfileRouter'
"$router" --check-config
"$router" --resolve 'https://work.example.com/'
```

Use `--open URL [URL ...]` to open links, or `--config PATH` to use another config file. HTTP, HTTPS, and local HTML files (`file:///path/page.html`) are supported.

Local HTML URLs may also use `file://localhost/path/page.html`; `localhost` is case-insensitive. File URLs with other hosts are rejected.

Links are forwarded only to Google Chrome signed by Google. Web URLs whose host Chrome rejects, such as a host containing a percent-encoded `/` or `#`, are rejected instead of matched against rules.

## Security

Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).

## Build from source

Requires **Xcode Command Line Tools with Swift 6 or later** (`xcode-select --install`).

```sh
git clone https://github.com/kuma0128/chrome-profile-router.git
cd chrome-profile-router
./scripts/install.sh
```

This builds for your Mac and installs the app in `~/Applications`. Use that path instead of `/Applications` for the CLI commands above. Existing settings are preserved.

```sh
./scripts/build.sh    # Build dist/Chrome Profile Router.app for your Mac
./scripts/test.sh     # Run tests
./scripts/package.sh # Build a universal app and ZIP in dist/
```

To publish a release, update the version and build number in `Resources/Info.plist`, commit, and push a matching `v<version>` tag. GitHub Actions builds the ZIP and tests it on Apple Silicon and Intel. The `sign` job then waits for the maintainer's approval: open the workflow run, choose **Review deployments**, select `release`, and approve it. The job signs the update and `appcast.xml` on a fresh runner. Then the workflow attests the ZIP's build provenance and publishes all files to Releases. The app reads the feed from the latest release. Releases are immutable once published: their files and tag cannot be changed, so fix a bad release by publishing a new version. Dependabot proposes Sparkle and GitHub Actions updates.

Before tagging, download the ZIP from the successful main-branch workflow and test that exact build on a Mac. Open the management window, choose **設定ファイルを開く…**, and confirm both that TextEdit opens the settings and that the router stays running and responds to **更新を確認…** afterward. Also check a missing `--config` path: dismissing the error must leave the router usable. A local build alone is insufficient because the local and CI Swift toolchains can differ. After publishing, install through the updater and repeat the settings check on the released app.

Check both cold and repeated URL/HTML-file launches, including when an automatic check finds an update: only Chrome should come forward, with no router window or Dock icon. The router should exit after forwarding and completing the check. Directly opening or reopening the app must still show management. With management open but another app in front, an automatic update may change its status text but must not raise any window or request attention; **Check for Updates…** must still open the update dialog when chosen.

Localizations live in `Resources/<language>.lproj/Localizable.strings`. The existing build script copies them into the main app bundle; `String(localized:)` lets Foundation select the language. Keep keys and format placeholders in sync with `en.lproj`. The unpackaged Swift executable has English source fallbacks; use the built `.app` to test translations. Package checks exercise all 13 localizations, regional variants, language priority, and unsupported-language fallback. For UI checks, launch the app binary with `-AppleLanguages '(en)'` or `-AppleLanguages '(ja)'` (Apple's standard per-launch overrides), check the management window and Sparkle dialogs for clipping and mixed languages, include Arabic's right-to-left layout, and verify the macOS per-app language setting. These launch arguments do not change persistent language preferences.

Release signing requires the secret `SPARKLE_PRIVATE_KEY` in the `release` environment, matching `SUPublicEDKey` in `Resources/Info.plist`. Keep it out of repository-level secrets. The environment accepts only `v*` tags and requires the maintainer's approval, with no administrator bypass. A tag ruleset allows only administrators to create, move, or delete `v*` tags. The maintainer's key is stored in macOS Keychain under service `https://sparkle-project.org`, account `chrome-profile-router`. Keep this key: ad-hoc signed apps cannot rotate it using an Apple Developer ID fallback. Never commit or print the private key. For local packaging, `./scripts/appcast.sh` uses the Keychain after `./scripts/package.sh`.

Sparkle is pinned in `Package.swift` and `Package.resolved`; the build embeds its framework and helper tools. The update signature is separate from Apple Developer ID signing and notarization, which this app does not currently use.

For an end-to-end update test, copy a built app to a separate directory, lower its `CFBundleVersion` and display version, and re-sign that test copy with `codesign --force --sign -`. Point only the test copy's `SUFeedURL` at a local test feed, generated and signed with Sparkle's `generate_appcast`. Test detection, postponing/skipping, installation, relaunch, preserved settings, and links opened during a check. Also verify that a modified feed is rejected. Do not publish test bundles or disable signature verification.

An unchanged 1.0.4 download cannot be installed by a Sparkle-enabled test host: it lacks `SUPublicEDKey`, and Sparkle rejects removing an existing update key. To test against 1.0.4's routing code, add the public-key metadata to a separate 1.0.4 fixture and re-sign it; verify the actual release archive separately. The published 1.0.4 archive stays unchanged.
