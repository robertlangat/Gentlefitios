#!/usr/bin/env python3
"""
Invite someone to test GentleFit Jigsaw through TestFlight (internal testing,
no Apple beta review). Safe to run repeatedly:
  run 1 -> sends an App Store Connect team invitation (Marketing role, this app only)
  run 2 (after they accept) -> adds them to the "Testers" internal TestFlight group
Env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8 or ASC_KEY_P8_BASE64, TESTER_EMAIL
"""
import base64, os, sys, time
import jwt, requests

BUNDLE_ID = "com.gentlefit.jigsaw"
API = "https://api.appstoreconnect.apple.com/v1"
GROUP_NAME = "Testers"


def key_text():
    raw = os.environ.get("ASC_KEY_P8", "").strip()
    if raw:
        return raw
    return base64.b64decode(os.environ["ASC_KEY_P8_BASE64"]).decode()


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ASC_ISSUER_ID"], "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"},
                      key_text(), algorithm="ES256", headers={"kid": os.environ["ASC_KEY_ID"], "typ": "JWT"})


S = requests.Session()
S.headers.update({"Authorization": f"Bearer {token()}", "Content-Type": "application/json"})


def call(method, path, **kw):
    r = S.request(method, API + path, timeout=60, **kw)
    if r.status_code >= 400:
        print(f"{method} {path} -> {r.status_code}")
        for e in r.json().get("errors", []):
            print("  ", e.get("title"), "|", e.get("detail"))
        r.raise_for_status()
    return r.json() if r.content else {}


email = os.environ["TESTER_EMAIL"].strip().lower()
print(f"::add-mask::{email}")

apps = call("GET", "/apps", params={"filter[bundleId]": BUNDLE_ID})["data"]
if not apps:
    sys.exit("App not found in App Store Connect")
app = apps[0]["id"]
print("App:", apps[0]["attributes"]["name"], app)

# Internal TestFlight group with access to every build.
groups = call("GET", f"/apps/{app}/betaGroups", params={"limit": 50})["data"]
group = next((g for g in groups if g["attributes"]["name"] == GROUP_NAME), None)
if not group:
    group = call("POST", "/betaGroups", json={"data": {"type": "betaGroups",
        "attributes": {"name": GROUP_NAME, "isInternalGroup": True, "hasAccessToAllBuilds": True},
        "relationships": {"app": {"data": {"type": "apps", "id": app}}}}})["data"]
    print("Created internal TestFlight group:", GROUP_NAME)
gid = group["id"]
if not group["attributes"].get("hasAccessToAllBuilds"):
    builds = call("GET", "/builds", params={"filter[app]": app, "sort": "-uploadedDate", "limit": 1})["data"]
    if builds:
        call("POST", f"/betaGroups/{gid}/relationships/builds", json={"data": [{"type": "builds", "id": builds[0]["id"]}]})

# Is the person already a member of the App Store Connect team?
users = call("GET", "/users", params={"filter[username]": email, "limit": 5})["data"]
if not users:
    pending = call("GET", "/userInvitations", params={"filter[email]": email, "limit": 5})["data"]
    if pending:
        print("STATUS: invitation already sent and not yet accepted. Ask your friend to open the email "
              "'You've been invited to App Store Connect', accept it, then run this workflow again.")
    else:
        call("POST", "/userInvitations", json={"data": {"type": "userInvitations",
            "attributes": {"email": email, "firstName": "GentleFit", "lastName": "Tester",
                           "roles": ["MARKETING"], "allAppsVisible": False, "provisioningAllowed": False},
            "relationships": {"visibleApps": {"data": [{"type": "apps", "id": app}]}}}})
        print("STATUS: invitation sent. Your friend should accept the App Store Connect email, then run this workflow again.")
    sys.exit(0)

# Team member: add to the internal TestFlight group (sends the TestFlight email).
testers = call("GET", "/betaTesters", params={"filter[email]": email, "filter[apps]": app, "limit": 5})["data"]
if testers:
    call("POST", f"/betaGroups/{gid}/relationships/betaTesters", json={"data": [{"type": "betaTesters", "id": testers[0]["id"]}]})
else:
    call("POST", "/betaTesters", json={"data": {"type": "betaTesters",
        "attributes": {"email": email, "firstName": "GentleFit", "lastName": "Tester"},
        "relationships": {"betaGroups": {"data": [{"type": "betaGroups", "id": gid}]}}}})
print("STATUS: added to TestFlight. Your friend will get an email 'GentleFit Jigsaw is ready to test' — "
      "install the TestFlight app on the iPhone and tap 'View in TestFlight' in that email.")
