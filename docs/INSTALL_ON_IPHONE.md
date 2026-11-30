# Getting GentleFit Jigsaw onto an iPhone

Apple only lets apps run on an iPhone once they're **signed** with an Apple account. GitHub builds the app on every push, but someone with an Apple account has to sign it. There are three ways to do that.

## A. TestFlight (recommended; no Mac needed)

You need a paid **Apple Developer Program** membership ($99/year, https://developer.apple.com/programs/).

1. **Create the app record.** In https://appstoreconnect.apple.com go to Apps → **+** → New App. Choose platform iOS, name *GentleFit Jigsaw*, and bundle ID `com.gentlefit.jigsaw`. If that bundle ID isn't listed, first register it under Certificates, IDs & Profiles → Identifiers.
2. **Create an API key.** Go to Users and Access → Integrations → App Store Connect API → **+**, choose the *Admin* role (needed so GitHub can create signing certificates for you), and download the `.p8` file. You can only download it once. Note its **Key ID** and the **Issuer ID** shown above the list.
3. **Find your Team ID.** It's at https://developer.apple.com/account under Membership details.
4. **Add four secrets** in GitHub: Gentlefitios → Settings → Secrets and variables → Actions → *New repository secret*.
   - `APPLE_TEAM_ID`: your Team ID
   - `ASC_KEY_ID`: the Key ID
   - `ASC_ISSUER_ID`: the Issuer ID
   - `ASC_KEY_P8_BASE64`: the `.p8` file, base64-encoded. On a Mac, run `base64 -i AuthKey_XXXX.p8 | pbcopy`. On Windows, use PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("AuthKey_XXXX.p8"))`.
5. **Run the upload.** Go to GitHub → Actions → **TestFlight** → *Run workflow*. It signs a Release build (with your live ad units) and uploads it.
6. **Install it.** After 10–30 minutes of Apple processing, the build appears in App Store Connect → TestFlight. Add yourself as an internal tester, install the **TestFlight** app on your iPhone, and install GentleFit from there.

## B. Sideload the test IPA (free Apple ID; needs a Windows PC or Mac)

Each push publishes an unsigned **debug** build. It uses Google's *test* adverts, so it's safe to tap them. Download it here:
`https://github.com/robertlangat/Gentlefitios/releases/download/ios-test-build/GentleFit-unsigned.ipa`

1. Install **Sideloadly** (https://sideloadly.io) on your computer.
2. Connect your iPhone with a cable, drag the IPA into Sideloadly, enter your Apple ID and press Start.
3. On the iPhone, go to Settings → General → VPN & Device Management and trust your Apple ID. On iOS 16 and later, also turn on Settings → Privacy & Security → **Developer Mode**.

With a free Apple ID, the app stops opening after **7 days**, and you'll need to repeat the steps.

## C. Xcode on a Mac

```bash
brew install xcodegen
xcodegen generate
open GentleFit.xcodeproj
```

Select your team under *Signing & Capabilities*, plug in your iPhone and press Run. Debug builds use test ads, and Release builds use your live ad units.
