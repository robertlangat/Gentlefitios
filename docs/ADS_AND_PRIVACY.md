# Ads, consent and App Store privacy

## Ad setup

| | Value |
|---|---|
| AdMob app ID | `ca-app-pub-8306955081407788~7847551378` (Info.plist `GADApplicationIdentifier`, set in `project.yml`) |
| Banner (live) | `ca-app-pub-8306955081407788/4163070199` |
| Interstitial (live) | `ca-app-pub-8306955081407788/9223825181` |
| Debug builds | Google's official test units (`AdUnits` in `GentleFit/Ads/AdsManager.swift`) |

**Release** builds, which are what TestFlight and the App Store get, use your live units. **Debug** builds, including the sideload IPA, always use test units, so you can't generate invalid clicks on your own ads.

## Where ads appear (designed for a calm, senior-friendly experience)

- **Banner:** at the bottom of Gallery, My Puzzles, Coins and Settings. It's **never shown on the puzzle board.**
- **Interstitial:** shown only when the player leaves a **finished** puzzle (Done or Play again). It appears after every second finished puzzle at most, never more than once every 4 minutes, and never during play. You can change the limits with `minimumInterval` and `completionsBetweenAds` in `AdsManager`.

## Consent flow at launch

1. Google UMP runs `requestConsentInfoUpdate`, then `loadAndPresentIfRequired`. This shows the GDPR/US-state message where the law requires it, using the messages you configure in AdMob → Privacy & messaging.
2. Then Apple's **App Tracking Transparency** prompt appears. The text comes from `NSUserTrackingUsageDescription` in `project.yml`.
3. The SDK starts and ads load only if `canRequestAds` is true.

When a region requires it, a **Privacy choices for ads** button appears under Settings so players can change their consent later.

**In AdMob:** go to Privacy & messaging and create a **European regulations** message for the GDPR consent form (and, optionally, an **IDFA explainer** message). Publish both for this app. Without a published GDPR message, users in the EEA and UK won't see ads.

## App Store Connect: App Privacy answers

Because of the Google Mobile Ads SDK, declare roughly the following, and check it against Google's current guidance at https://developers.google.com/admob/ios/privacy/data-disclosure:

| Data type | Used for | Linked to user | Tracking |
|---|---|---|---|
| Device ID (IDFA, only if the player allows tracking) | Third-party advertising | No | **Yes** |
| Product interaction (ad interactions) | Third-party advertising, analytics | No | Yes |
| Advertising data | Third-party advertising | No | Yes |
| Crash data / performance data (SDK diagnostics) | App functionality | No | No |
| Coarse location (derived from IP by Google) | Third-party advertising | No | Yes |

Also check the following:
- **Age rating:** answer the questionnaire honestly. Ads are fine at 4+ as long as you block sensitive categories in AdMob → Blocking controls. Blocking gambling and dating ads is recommended for this audience.
- **Privacy policy URL:** host `GentleFit/Resources/Legal/privacy.md`. It's the iOS version, which covers ads. See the Android repo's `tools/build_legal_site.py` for a quick way to turn the Markdown into a web page, and publish it at a separate path such as `/ios-privacy`.
- **`app-ads.txt`:** AdMob asks you to publish one at the root of the developer website listed on your App Store page.
