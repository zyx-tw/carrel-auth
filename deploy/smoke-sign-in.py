"""Signs in the way a browser does and checks the realm's rule end to end.

deploy/smoke.sh runs it after deploy/smoke-standin.sh: BASE is the stack's
address, PASSWORD the one the rig gave its accounts. With CLAIMS set it only
signs ada in through CLIENT (back to REDIRECT, when set) and compares the
access token's Carrel claims with CLAIMS, a JSON object.
"""

import base64
import hashlib
import html
import http.cookiejar
import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request

BASE = os.environ["BASE"]
PASSWORD = os.environ["PASSWORD"]
CLIENT = os.environ.get("CLIENT", "account-console")
# Where the code goes back: the account console, or a site's callback that
# is never fetched (the code is read off the redirect).
ACCOUNT = os.environ.get("REDIRECT") or BASE + "/realms/carrel/account/"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def browser():
    jar = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar), NoRedirect())
    opener.jar = jar
    return opener


def fetch(opener, url, form=None):
    data = urllib.parse.urlencode(form).encode() if form is not None else None
    try:
        response = opener.open(urllib.request.Request(url, data=data))
    except urllib.error.HTTPError as error:
        response = error
    # Keycloak marks its cookies Secure, and the stack is on plain HTTP here.
    for cookie in opener.jar:
        cookie.secure = False
    return response.status, response.headers, response.read().decode("utf-8", "replace")


def follow(opener, url, form=None):
    """Follows redirects and stops at a page, or at the code sent back to the client."""
    status, headers, body = fetch(opener, url, form)
    while status in (301, 302, 303, 307):
        url = urllib.parse.urljoin(url, headers["Location"])
        if url.startswith(ACCOUNT):
            return status, url, body
        status, headers, body = fetch(opener, url)
    return status, url, body


def auth_url(extra=""):
    verifier = base64.urlsafe_b64encode(os.urandom(32)).rstrip(b"=").decode()
    challenge = base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).rstrip(b"=").decode()
    query = urllib.parse.urlencode({
        "client_id": CLIENT, "response_type": "code", "scope": "openid",
        "redirect_uri": ACCOUNT, "code_challenge": challenge, "code_challenge_method": "S256",
    })
    return f"{BASE}/realms/carrel/protocol/openid-connect/auth?{query}{extra}", verifier


def page_of(body):
    found = re.search(r'pageId = "([^"]+)"', body)
    return found.group(1) if found else None


def unescape(text):
    return html.unescape(text.replace("\\/", "/").replace("\\u0026", "&"))


def through_provider(opener, body, person):
    """From the sign-in page to the end, through the stand-in provider."""
    link = re.search(r'(/realms/carrel/broker/standin/login\?[^"]+)', body).group(1)
    status, url, body = follow(opener, BASE + unescape(link))
    if not url.startswith(ACCOUNT):
        # The provider asks who this is. With a session there it answers at once.
        action = unescape(re.search(r'action="([^"]+)"', body).group(1))
        status, url, body = follow(opener, action, {"username": person, "password": PASSWORD})
    return url, body


def sign_in(person):
    """Returns the browser, the PKCE verifier and where it ended."""
    opener = browser()
    url, verifier = auth_url()
    status, url, body = follow(opener, url)
    assert page_of(body) == "login.ftl", (status, url)
    url, body = through_provider(opener, body, person)
    return opener, verifier, url, body


def claims(opener, verifier, url):
    code = urllib.parse.parse_qs(urllib.parse.urlparse(url).query)["code"][0]
    status, _, body = fetch(opener, BASE + "/realms/carrel/protocol/openid-connect/token", {
        "grant_type": "authorization_code", "client_id": CLIENT, "code": code,
        "redirect_uri": ACCOUNT, "code_verifier": verifier,
    })
    assert status == 200, body
    return decode(json.loads(body)["id_token"])


def decode(jwt):
    payload = jwt.split(".")[1]
    return json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))


def tokens(opener, verifier, url):
    """The access token, which is what a Carrel site verifies, and the ID token."""
    code = urllib.parse.parse_qs(urllib.parse.urlparse(url).query)["code"][0]
    status, _, body = fetch(opener, BASE + "/realms/carrel/protocol/openid-connect/token", {
        "grant_type": "authorization_code", "client_id": CLIENT, "code": code,
        "redirect_uri": ACCOUNT, "code_verifier": verifier,
    })
    assert status == 200, body
    body = json.loads(body)
    return decode(body["access_token"]), decode(body["id_token"])


def has_code(url):
    return url.startswith(ACCOUNT) and "code=" in url


if os.environ.get("CLAIMS"):
    # What a Carrel site reads: the groups and the name an admin gave, and
    # nothing for a person nobody approved.
    opener, verifier, url, body = sign_in("ada")
    assert has_code(url), (url, page_of(body))
    token, id_token = tokens(opener, verifier, url)
    # The ID token is for the client alone: a client that checks its own id
    # as the audience refuses one that names another.
    assert id_token.get("aud") in (CLIENT, [CLIENT]), id_token.get("aud")
    aud = token.get("aud")
    aud = aud if isinstance(aud, list) else [aud]
    groups = token.get("groups")
    got = {"groups": sorted(groups) if groups else groups, "carrel_username": token.get("carrel_username"), "audience": sorted(a for a in aud if a)}
    assert got == json.loads(os.environ["CLAIMS"]), got
    print("carrel claims:", json.dumps(got))
    raise SystemExit(0)

# A first sign-in through a provider makes the account with the provider's
# name and email, and asks for nothing.
opener, verifier, url, body = sign_in("ada")
assert has_code(url), (url, page_of(body))
token = claims(opener, verifier, url)
assert token["preferred_username"] == "ada" and token["email"] == "ada@example.test", token
print("provider sign-in: account ada made, nothing typed")

# Signed in, the person asks for each action that would add a way to sign in
# or change who they are. None draws its page.
for action in ("UPDATE_PASSWORD", "CONFIGURE_TOTP", "webauthn-register", "webauthn-register-passwordless",
               "CONFIGURE_RECOVERY_AUTHN_CODES", "UPDATE_PROFILE", "UPDATE_EMAIL", "VERIFY_EMAIL",
               "delete_account", "idp_link:standin"):
    url, _ = auth_url("&kc_action=" + urllib.parse.quote(action))
    status, url, body = follow(opener, url)
    if page_of(body) == "login.ftl":
        # Keycloak wants a fresh sign-in before some actions, delete_account
        # after one second. The person signs in again, and still gets no page.
        url, body = through_provider(opener, body, "ada")
    assert page_of(body) is None and url.startswith(ACCOUNT), (action, status, url, page_of(body))
print("required actions: none draws a page")

# The same person comes back and is the same account.
opener, verifier, url, body = sign_in("ada")
assert has_code(url) and claims(opener, verifier, url)["sub"] == token["sub"]

# Another person at the provider with the same email is stopped, and the page
# does not say which email or name is taken.
opener, verifier, url, body = sign_in("eve")
assert not has_code(url) and page_of(body) == "error.ftl", (url, page_of(body))
assert "ada@example.test" not in body, "the stop page names the email"
print("same email from another person: stopped")

# No client trades a name and a password for a token.
for client in ("admin-cli", "account-console"):
    status, _, body = fetch(browser(), BASE + "/realms/carrel/protocol/openid-connect/token", {
        "grant_type": "password", "client_id": client, "username": "typed", "password": PASSWORD,
    })
    assert status == 400 and json.loads(body)["error"] == "unauthorized_client", (client, status, body)
print("password grant: refused")


def post_password(person, password):
    """Posts to the password form the theme does not draw."""
    opener = browser()
    url, _ = auth_url()
    status, url, body = follow(opener, url)
    action = unescape(re.search(r'"loginAction": *"([^"]+)"', body).group(1))
    status, url, body = follow(opener, action, {"username": person, "password": password})
    assert not has_code(url), (person, url)
    return page_of(body)


# The form still answers a POST. The right password is refused, and a wrong
# one gets the sign-in page again.
assert post_password("typed", PASSWORD) == "error.ftl"
assert post_password("typed", "wrong-" + PASSWORD) == "login.ftl"
print("typed password: refused")

# Wrong passwords posted for someone else's name do not lock that person out
# of their provider sign-in.
for guess in ("guess-0", "guess-1", "guess-2"):
    assert post_password("ada", guess) == "login.ftl"
opener, verifier, url, body = sign_in("ada")
assert has_code(url), (url, page_of(body))
print("wrong passwords for ada: ada still signs in")
