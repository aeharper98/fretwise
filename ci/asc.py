#!/usr/bin/env python3
"""App Store Connect API helper for the TestFlight workflow.

    asc.py icloud BUNDLE_ID          turn on iCloud (key-value storage) for the app's identifier
    asc.py macos BUNDLE_ID           say whether the app record has a macOS version yet
    asc.py register BUNDLE_ID NAME   register an iOS app identifier if it doesn't exist yet
    asc.py app BUNDLE_ID             exit 0 if App Store Connect has an app record for it, else 1

Reads ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (the .p8 file). Standard library plus the
openssl command line, so the runner needs no packages.
"""
import base64, json, os, subprocess, sys, time, urllib.error, urllib.parse, urllib.request

API = 'https://api.appstoreconnect.apple.com/v1'


def b64(raw):
    return base64.urlsafe_b64encode(raw).rstrip(b'=').decode()


def der_to_raw(der):
    """ECDSA signature from DER (SEQUENCE of two INTEGERs) to the 64-byte r||s form JWTs use."""
    if der[0] != 0x30:
        raise ValueError('not a DER signature')
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7f)
    out = b''
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError('bad DER integer')
        n = der[i + 1]
        out += der[i + 2:i + 2 + n].lstrip(b'\x00').rjust(32, b'\x00')
        i += 2 + n
    return out


def token():
    head = b64(json.dumps({'alg': 'ES256', 'kid': os.environ['ASC_KEY_ID'], 'typ': 'JWT'}).encode())
    now = int(time.time())
    body = b64(json.dumps({'iss': os.environ['ASC_ISSUER_ID'], 'iat': now, 'exp': now + 1100,
                           'aud': 'appstoreconnect-v1'}).encode())
    msg = f'{head}.{body}'.encode()
    der = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', os.environ['ASC_KEY_PATH']],
                         input=msg, capture_output=True, check=True).stdout
    return f'{head}.{body}.{b64(der_to_raw(der))}'


TOKEN = None
TOKEN_AT = 0.0


def call(method, path, body=None, api=None):
    """One API request. `path` may include a query string; `api` overrides the base (for /v2)."""
    global TOKEN, TOKEN_AT
    if not TOKEN or time.time() - TOKEN_AT > 900:   # tokens last 1100 s; renew well before
        TOKEN, TOKEN_AT = token(), time.time()
    req = urllib.request.Request((api or API) + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={'Authorization': 'Bearer ' + TOKEN, 'Content-Type': 'application/json'})
    for attempt in range(4):   # App Store Connect is sometimes slow to answer; try again rather than fail
        try:
            with urllib.request.urlopen(req, timeout=180) as r:
                raw = r.read()
                return r.status, json.loads(raw) if raw else {}
        except urllib.error.HTTPError as e:
            raw = e.read()
            if e.code in (500, 502, 503, 504) and attempt < 3:
                time.sleep(10 * (attempt + 1))
                continue
            try:
                return e.code, json.loads(raw)
            except ValueError:
                return e.code, {'raw': raw.decode(errors='replace')}
        except (TimeoutError, urllib.error.URLError) as e:
            if attempt == 3:
                return 599, {'errors': [{'title': 'No answer from App Store Connect', 'detail': str(e)}]}
            print(f'(App Store Connect is slow: {e}; trying again)', flush=True)
            time.sleep(10 * (attempt + 1))


def errors(r):
    """Apple's error list as one line. A 409 like "not in valid state" keeps the reasons in
    meta.associatedErrors ({resource path: [errors]}), so those are listed too."""
    out = []
    for e in r.get('errors', []):
        out.append(f"{e.get('title', '')}: {e.get('detail', '')}")
        assoc = (e.get('meta') or {}).get('associatedErrors') or {}
        for where, errs in (assoc.items() if isinstance(assoc, dict) else [('', assoc)]):
            for a in errs if isinstance(errs, list) else [errs]:
                if isinstance(a, dict):
                    code = f" ({a['code']})" if a.get('code') else ''
                    out.append(f"[{where}] {a.get('title', '')}: {a.get('detail', '')}{code}")
    return '; '.join(out) or json.dumps(r)[:400]


def bundle_id(identifier):
    q = urllib.parse.urlencode({'filter[identifier]': identifier, 'limit': 200})
    st, r = call('GET', f'/bundleIds?{q}')
    if st != 200:
        sys.exit(f'::error::Could not read app identifiers ({st}): {errors(r)}')
    for d in r.get('data', []):
        if d['attributes']['identifier'] == identifier:
            return d
    sys.exit(f'::error::No app identifier {identifier} in this team.')


def icloud(identifier):
    b = bundle_id(identifier)
    print(f"App ID {identifier}: platform {b['attributes'].get('platform')}")
    st, r = call('GET', f"/bundleIds/{b['id']}/bundleIdCapabilities")
    if st != 200:
        sys.exit(f'::error::Could not read capabilities ({st}): {errors(r)}')
    have = sorted(d['attributes']['capabilityType'] for d in r.get('data', []))
    print('Capabilities:', ', '.join(have) or 'none')
    if 'ICLOUD' in have:
        print('iCloud is already on.')
        return
    body = {'data': {'type': 'bundleIdCapabilities',
                     'attributes': {'capabilityType': 'ICLOUD',
                                    'settings': [{'key': 'ICLOUD_VERSION', 'options': [{'key': 'XCODE_6'}]}]},
                     'relationships': {'bundleId': {'data': {'type': 'bundleIds', 'id': b['id']}}}}}
    st, r = call('POST', '/bundleIdCapabilities', body)
    if st not in (200, 201):
        # the iPhone and Mac jobs run at once; the other one may have just turned it on
        st2, r2 = call('GET', f"/bundleIds/{b['id']}/bundleIdCapabilities")
        if st2 == 200 and any(d['attributes']['capabilityType'] == 'ICLOUD' for d in r2.get('data', [])):
            print('iCloud is on.')
            return
        sys.exit(f'::error::Could not turn on iCloud for {identifier} ({st}): {errors(r)}. '
                 'Turn it on by hand: developer.apple.com > Certificates, Identifiers & Profiles > Identifiers > '
                 f'{identifier} > iCloud.')
    print('Turned on iCloud (key-value storage) for', identifier)


def macos(identifier):
    q = urllib.parse.urlencode({'filter[bundleId]': identifier})
    st, r = call('GET', f'/apps?{q}')
    apps = [a for a in r.get('data', []) if a['attributes'].get('bundleId') == identifier] if st == 200 else []
    if not apps:
        print(f'::warning::Could not find the app record for {identifier} ({st}).')
        return
    app = apps[0]
    q = urllib.parse.urlencode({'filter[platform]': 'MAC_OS', 'limit': 5})
    st, r = call('GET', f"/apps/{app['id']}/appStoreVersions?{q}")
    if st == 200 and r.get('data'):
        print(f"{app['attributes'].get('name')} has a macOS version:", r['data'][0]['attributes'].get('versionString'))
    else:
        print(f"::warning::{app['attributes'].get('name')} has no macOS platform yet, so App Store Connect will refuse "
              'the upload. In App Store Connect open the app, choose Add Platform (the + next to iOS App) and pick macOS, '
              'then run this workflow again.')


def register(identifier, name):
    q = urllib.parse.urlencode({'filter[identifier]': identifier, 'limit': 200})
    st, r = call('GET', f'/bundleIds?{q}')
    if st == 200 and any(d['attributes']['identifier'] == identifier for d in r.get('data', [])):
        print(f'App ID {identifier} is registered.')
        return
    body = {'data': {'type': 'bundleIds', 'attributes': {'identifier': identifier, 'name': name, 'platform': 'IOS'}}}
    st, r = call('POST', '/bundleIds', body)
    if st not in (200, 201):
        sys.exit(f'::error::Could not register {identifier} ({st}): {errors(r)}')
    print(f'Registered app ID {identifier} ({name}).')


def app(identifier):
    q = urllib.parse.urlencode({'filter[bundleId]': identifier})
    st, r = call('GET', f'/apps?{q}')
    apps = [a for a in r.get('data', []) if a['attributes'].get('bundleId') == identifier] if st == 200 else []
    if apps:
        print(f"App Store Connect has {apps[0]['attributes'].get('name')} for {identifier}.")
        return
    print(f'::warning::No App Store Connect app for {identifier} yet, so this build is signed but not uploaded. '
          'In App Store Connect choose Apps > + > New App, pick iOS and this bundle ID, then run the workflow again.')
    sys.exit(1)


if __name__ == '__main__':
    cmds = {'icloud': (icloud, 1), 'macos': (macos, 1), 'register': (register, 2), 'app': (app, 1)}
    if len(sys.argv) < 3 or sys.argv[1] not in cmds or len(sys.argv) - 2 != cmds[sys.argv[1]][1]:
        sys.exit(__doc__)
    cmds[sys.argv[1]][0](*sys.argv[2:])
