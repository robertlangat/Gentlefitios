# Publishing GentleFit Jigsaw on the App Store

You can do every step without a Mac. GitHub's Mac machines build, sign and upload the app.

## 1. Join the Apple Developer Program (once)
- Enrol at https://developer.apple.com/programs/enroll/ using the Apple Developer app or the website. It costs US$99 a year.
- **As an individual:** your own name is shown as the seller. You need an Apple ID with two-factor authentication and a government ID.
- **As a company:** the company name is shown. You also need a free **D-U-N-S number** for the company, which can take several days.
- Approval usually takes from 1 to 2 days.

## 2. Set up payments and tax (even for a free app with ads)
In App Store Connect, go to **Business** and accept the **Free Apps Agreement**. Ad revenue is paid by Google AdMob, not Apple, so you don't need Apple's Paid Apps agreement. AdMob payouts are configured separately in AdMob → Payments.

## 3. Create the app record
App Store Connect → **Apps** → **+** → **New App**:
- Platform: iOS
- Name: GentleFit Jigsaw
- Primary language: English
- Bundle ID: `com.gentlefit.jigsaw` (if it isn't listed, register it first at developer.apple.com → Certificates, IDs & Profiles → Identifiers → **+** → App IDs, Explicit)
- SKU: `gentlefit-jigsaw-ios`

## 4. Connect GitHub to your Apple account (once)
1. App Store Connect → **Users and Access** → **Integrations** → **App Store Connect API** → **+**. Name it "GitHub", choose the **Admin** role (needed so GitHub can create the signing certificate automatically), and download the `.p8` key. You can only download it once. Note the **Key ID** and **Issuer ID**.
2. Find your **Team ID** at developer.apple.com → Account → Membership details.
3. In GitHub, go to **Gentlefitios** → Settings → Secrets and variables → Actions, and add four secrets:
   - `APPLE_TEAM_ID`
   - `ASC_KEY_ID`
   - `ASC_ISSUER_ID`
   - `ASC_KEY_P8_BASE64`: the `.p8` file converted to base64. See `INSTALL_ON_IPHONE.md` for the command.

## 5. Upload a build
GitHub → **Actions** → **TestFlight** → **Run workflow**. It builds the Release version with your **live ad units**, signs it and uploads it. After 10–30 minutes the build appears in App Store Connect → TestFlight. Install it on your own iPhone through TestFlight and play a few puzzles before going further.

## 6. Prepare the store page
Use **docs/APP_STORE_LISTING.md** for all the text:
- Screenshots: run Actions → **App Store screenshots**.
- **App Privacy** section: answer using `docs/ADS_AND_PRIVACY.md`. The app uses AdMob, so you must declare data collected for third-party advertising and tracking.
- **Privacy Policy URL**: publish `GentleFit/Resources/Legal/privacy.md` (with your details filled in) on a public web page.
- **Age rating**: see the listing doc. Expect 4+.

## 7. AdMob before launch
- **Privacy & messaging:** create and publish a *European regulations* message for this app, and optionally an *IDFA explainer*.
- **app-ads.txt:** add the line AdMob gives you at `https://<your-developer-website>/app-ads.txt`. The website must match the one in your App Store listing.
- Once the app is live, link it in AdMob → Apps → App settings → **Link to app store**.

## 8. Submit for review
App Store Connect → your app → the **1.0 Prepare for Submission** page:
1. Under *Build*, pick the TestFlight build.
2. Fill in the review notes from the listing doc.
3. Choose *Manually release*.
4. Press **Add for Review**, then **Submit**.

Review usually takes 24–48 hours. If Apple asks questions, they appear in App Store Connect → **App Review**. When you're approved, press **Release**.

## For each update
Raise `MARKETING_VERSION` in `project.yml` (for example to 1.0.1), push, run **TestFlight**, then create a new version in App Store Connect and submit it. Build numbers increase automatically.

## Common reasons for rejection, and how this app handles them
| Guideline | Status |
|---|---|
| 5.1.1 privacy policy link in the app and the listing | In the app under Settings → Privacy Policy. You need to host it and add the URL. |
| 5.1.2 App Tracking Transparency before tracking | The ATT prompt runs before ads start. Its text is in `project.yml`. |
| 2.1 crashes or broken features | Tests run on every push. Test the TestFlight build on a device first. |
| 4.2 minimum functionality | Full game, offline content, iPad layout |
| 3.1.1 in-app purchase | No purchases; coins can't be bought. |
| Ads in a 4+ app | Block sensitive ad categories in AdMob. |
