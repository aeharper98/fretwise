#!/usr/bin/env python3
"""Fills in an app's App Store listing through the App Store Connect API and (optionally) submits it.

    asc_store.py BUNDLE_ID METADATA_JSON SCREENSHOT_DIR [--submit]

Sets the version's description, keywords, promotional text and URLs; the subtitle and privacy policy
URL; categories, age rating (every question answered "none"), content rights, a free price and
availability everywhere except the metadata's excludeTerritories; uploads the screenshots (PNG files,
in name order); attaches the newest processed build; and with --submit, sends the version to App
Review. Apple's API can't fill in the App Privacy answers, and App Review contact details are
personal, so those are done once on the website; when they're missing the submit step says so.

China mainland (CHN) is best left out: it blocks the submission until its App Compliance declarations
(a security assessment and one on AI-generated content) are answered, which only the website can do,
and it needs a government ICP filing.

Uses asc.py for the API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH).
"""
import base64, hashlib, json, os, re, sys, time, urllib.parse, urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc  # noqa: E402

EDITABLE = {'PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED', 'METADATA_REJECTED',
            'INVALID_BINARY', 'WAITING_FOR_REVIEW'}
BOOLEAN_RATINGS = {'gambling', 'unrestrictedWebAccess', 'lootBox', 'messagingAndChat', 'parentalControls',
                   'ageAssurance', 'userGeneratedContent', 'advertising', 'healthOrWellnessTopics', 'seventeenPlus',
                   'datingAndRelationships', 'sharedLocation', 'socialMedia', 'socialMediaAgeRestricted'}
SKIP_RATINGS = {'kidsAgeBand', 'developerAgeRatingInfoUrl', 'gracRatingClassificationNumber'}
problems = []


def q(path, **params):
    return path + ('?' + urllib.parse.urlencode(params) if params else '')


def get(path, **params):
    st, r = asc.call('GET', q(path, **params))
    if st != 200:
        raise SystemExit(f'::error::GET {path} failed ({st}): {asc.errors(r)}')
    return r


def send(method, path, body, what):
    st, r = asc.call(method, path, body)
    if st not in (200, 201, 204):
        problems.append(f'{what}: {asc.errors(r)}')
        print(f'::warning::{what} failed ({st}): {asc.errors(r)}')
        return None
    print(f'{what}: done')
    return r


def find_app(bundle):
    r = get('/apps', **{'filter[bundleId]': bundle})
    apps = [a for a in r['data'] if a['attributes'].get('bundleId') == bundle]
    if not apps:
        raise SystemExit(f'::error::No App Store Connect app for {bundle}.')
    print(f"App: {apps[0]['attributes'].get('name')} ({apps[0]['id']})")
    return apps[0]


def editable_version(app):
    r = get(f"/apps/{app['id']}/appStoreVersions", **{'filter[platform]': 'IOS', 'limit': 20})
    for v in r['data']:
        state = v['attributes'].get('appVersionState') or v['attributes'].get('appStoreState')
        if state in EDITABLE or v['attributes'].get('appStoreState') in EDITABLE:
            print(f"Version {v['attributes']['versionString']}: {state}")
            return v
    raise SystemExit('::error::No App Store version open for editing. Create one in App Store Connect.')


def editable_app_info(app):
    r = get(f"/apps/{app['id']}/appInfos")
    infos = r['data']
    for i in infos:
        state = i['attributes'].get('state') or i['attributes'].get('appStoreState')
        if state not in ('READY_FOR_DISTRIBUTION', 'READY_FOR_SALE', 'REPLACED_WITH_NEW_INFO'):
            return i
    return infos[0]


def text_fields(meta, version, info):
    loc = meta['locale']
    vlocs = get(f"/appStoreVersions/{version['id']}/appStoreVersionLocalizations")['data']
    vloc = next((x for x in vlocs if x['attributes']['locale'] == loc), None)
    attrs = {k: meta[k] for k in ('description', 'keywords', 'promotionalText', 'supportUrl', 'marketingUrl') if meta.get(k)}
    if vloc:
        send('PATCH', f"/appStoreVersionLocalizations/{vloc['id']}",
             {'data': {'type': 'appStoreVersionLocalizations', 'id': vloc['id'], 'attributes': attrs}}, 'Description and keywords')
    else:
        r = send('POST', '/appStoreVersionLocalizations',
                 {'data': {'type': 'appStoreVersionLocalizations', 'attributes': dict(attrs, locale=loc),
                           'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': version['id']}}}}},
                 'Description and keywords')
        vloc = r and r['data']
    send('PATCH', f"/appStoreVersions/{version['id']}",
         {'data': {'type': 'appStoreVersions', 'id': version['id'],
                   'attributes': {'copyright': meta['copyright'], 'releaseType': meta['releaseType']}}}, 'Copyright and release')
    ilocs = get(f"/appInfos/{info['id']}/appInfoLocalizations")['data']
    iloc = next((x for x in ilocs if x['attributes']['locale'] == loc), ilocs[0] if ilocs else None)
    if iloc:
        send('PATCH', f"/appInfoLocalizations/{iloc['id']}",
             {'data': {'type': 'appInfoLocalizations', 'id': iloc['id'],
                       'attributes': {'subtitle': meta['subtitle'], 'privacyPolicyUrl': meta['privacyPolicyUrl']}}},
             'Subtitle and privacy policy')
    rel = {'primaryCategory': {'data': {'type': 'appCategories', 'id': meta['primaryCategory']}}}
    if meta.get('secondaryCategory'):
        rel['secondaryCategory'] = {'data': {'type': 'appCategories', 'id': meta['secondaryCategory']}}
    send('PATCH', f"/appInfos/{info['id']}", {'data': {'type': 'appInfos', 'id': info['id'], 'relationships': rel}}, 'Categories')
    return vloc


def age_rating(info):
    st, r = asc.call('GET', f"/appInfos/{info['id']}/ageRatingDeclaration")
    if st != 200:
        problems.append(f'age rating: {asc.errors(r)}')
        return
    decl = r['data']
    attrs = {}
    for k, v in decl['attributes'].items():
        if k in SKIP_RATINGS:
            if v == 'NONE':   # an earlier version of this script filled these in; they should be empty
                attrs[k] = None
            continue
        if k in BOOLEAN_RATINGS or isinstance(v, bool):
            attrs[k] = False
        elif v is None or isinstance(v, str):
            attrs[k] = 'NONE'
    if 'ageRatingOverrideV2' in attrs:   # Apple refuses the old override field next to its replacement
        attrs.pop('ageRatingOverride', None)
    # Apple keeps adding questions. When it says one wants a yes/no instead of a frequency, answer
    # it "no" and try again, so a new question doesn't hold up the rest.
    for _ in range(3):
        st, r = asc.call('PATCH', f"/ageRatingDeclarations/{decl['id']}",
                         {'data': {'type': 'ageRatingDeclarations', 'id': decl['id'], 'attributes': attrs}})
        if st in (200, 201):
            print('Age rating: done (every question answered none or no)')
            return
        wrong = re.findall(r"attribute '(\w+)'\. Expected a BOOLEAN", asc.errors(r))
        if not wrong:
            break
        for k in wrong:
            attrs[k] = False
    problems.append(f'age rating: {asc.errors(r)}')
    print(f'::warning::Age rating failed ({st}): {asc.errors(r)}')


def content_rights(app):
    send('PATCH', f"/apps/{app['id']}", {'data': {'type': 'apps', 'id': app['id'],
         'attributes': {'contentRightsDeclaration': 'DOES_NOT_USE_THIRD_PARTY_CONTENT'}}}, 'Content rights')


def free_price(app):
    st, r = asc.call('GET', f"/apps/{app['id']}/appPriceSchedule")
    if st == 200 and r.get('data'):
        st2, r2 = asc.call('GET', f"/appPriceSchedules/{r['data']['id']}/manualPrices")
        if st2 == 200 and r2.get('data'):
            print('Price: already set')
            return
    points = get(f"/apps/{app['id']}/appPricePoints", **{'filter[territory]': 'USA', 'limit': 200})['data']
    free = next((p for p in points if float(p['attributes'].get('customerPrice') or 1) == 0), None)
    if not free:
        problems.append('price: no free price point found')
        return
    send('POST', '/appPriceSchedules', {
        'data': {'type': 'appPriceSchedules', 'relationships': {
            'app': {'data': {'type': 'apps', 'id': app['id']}},
            'baseTerritory': {'data': {'type': 'territories', 'id': 'USA'}},
            'manualPrices': {'data': [{'type': 'appPrices', 'id': '${free}'}]}}},
        'included': [{'type': 'appPrices', 'id': '${free}', 'attributes': {'startDate': None},
                      'relationships': {'appPricePoint': {'data': {'type': 'appPricePoints', 'id': free['id']}}}}]},
        'Price: free')


def territory_of(ta):
    """The territory code of a territoryAvailabilities resource: from its relationship, or else from its
    id, which is base64 JSON like {"s": app id, "t": "CHN"}."""
    t = (((ta.get('relationships') or {}).get('territory') or {}).get('data') or {}).get('id')
    if t:
        return t
    try:
        return json.loads(base64.urlsafe_b64decode(ta['id'] + '=' * (-len(ta['id']) % 4))).get('t')
    except (ValueError, KeyError):
        return None


def availability(app, leave_out=()):
    """On sale everywhere except the territories in `leave_out`. When availability is already set, any of
    those still on are turned off."""
    leave_out = set(leave_out)
    v2 = asc.API.replace('/v1', '/v2')
    st, r = asc.call('GET', f"/apps/{app['id']}/appAvailabilityV2")
    if st == 200 and r.get('data'):
        path, on, off = f"/appAvailabilities/{r['data']['id']}/territoryAvailabilities?include=territory&limit=200", 0, []
        while path:
            st, rr = asc.call('GET', path, api=v2)
            if st != 200:
                problems.append(f'availability: could not read the territories: {asc.errors(rr)}')
                print(f'::warning::Could not read the territories ({st}): {asc.errors(rr)}')
                return
            for ta in rr['data']:
                t = territory_of(ta)
                if ta['attributes'].get('available') and t in leave_out:
                    if send('PATCH', f"/territoryAvailabilities/{ta['id']}", {'data': {
                            'type': 'territoryAvailabilities', 'id': ta['id'], 'attributes': {'available': False}}},
                            f'Availability: take {t} off'):
                        off.append(t)
                        continue
                on += bool(ta['attributes'].get('available'))
            nxt = rr.get('links', {}).get('next')
            path = nxt.split('/v2', 1)[1] if nxt else None
        print(f'Availability: on sale in {on} countries and regions' + (f" (just took off {', '.join(off)})" if off else ''))
        return
    territories, path = [], '/territories?limit=200'
    while path:
        rr = get(path)
        territories += [t['id'] for t in rr['data']]
        nxt = rr.get('links', {}).get('next')
        path = nxt.split('/v1', 1)[1] if nxt else None
    data = [{'type': 'territoryAvailabilities', 'id': f'${{{t}}}'} for t in territories]
    included = [{'type': 'territoryAvailabilities', 'id': f'${{{t}}}', 'attributes': {'available': t not in leave_out},
                 'relationships': {'territory': {'data': {'type': 'territories', 'id': t}}}} for t in territories]
    body = {'data': {'type': 'appAvailabilities', 'attributes': {'availableInNewTerritories': True},
                     'relationships': {'app': {'data': {'type': 'apps', 'id': app['id']}},
                                       'territoryAvailabilities': {'data': data}}},
            'included': included}
    st, r = asc.call('POST', '/appAvailabilities', body, api=v2)
    if st in (200, 201):
        print(f'Availability: {len([t for t in territories if t not in leave_out])} countries and regions')
    else:
        problems.append(f'availability: {asc.errors(r)}')
        print(f'::warning::Availability failed ({st}): {asc.errors(r)}')


def screenshots(vloc, display_type, folder):
    files = sorted(f for f in os.listdir(folder) if f.lower().endswith('.png')) if folder and os.path.isdir(folder) else []
    if not files:
        print('Screenshots: none given, leaving them as they are')
        return
    sets = get(f"/appStoreVersionLocalizations/{vloc['id']}/appScreenshotSets")['data']
    sset = next((s for s in sets if s['attributes']['screenshotDisplayType'] == display_type), None)
    if not sset:
        r = send('POST', '/appScreenshotSets', {'data': {'type': 'appScreenshotSets',
                 'attributes': {'screenshotDisplayType': display_type},
                 'relationships': {'appStoreVersionLocalization': {'data': {'type': 'appStoreVersionLocalizations', 'id': vloc['id']}}}}},
                 'Screenshot set')
        if not r:
            return
        sset = r['data']
    for old in get(f"/appScreenshotSets/{sset['id']}/appScreenshots")['data']:
        asc.call('DELETE', f"/appScreenshots/{old['id']}")
    for name in files:
        path = os.path.join(folder, name)
        data = open(path, 'rb').read()
        r = send('POST', '/appScreenshots', {'data': {'type': 'appScreenshots',
                 'attributes': {'fileName': name, 'fileSize': len(data)},
                 'relationships': {'appScreenshotSet': {'data': {'type': 'appScreenshotSets', 'id': sset['id']}}}}},
                 f'Reserve {name}')
        if not r:
            continue
        shot = r['data']
        for op in shot['attributes']['uploadOperations']:
            chunk = data[op['offset']:op['offset'] + op['length']]
            headers = {h['name']: h['value'] for h in op.get('requestHeaders', [])}
            urllib.request.urlopen(urllib.request.Request(op['url'], data=chunk, method=op['method'], headers=headers), timeout=120)
        send('PATCH', f"/appScreenshots/{shot['id']}", {'data': {'type': 'appScreenshots', 'id': shot['id'],
             'attributes': {'uploaded': True, 'sourceFileChecksum': hashlib.md5(data).hexdigest()}}}, f'Upload {name}')


def attach_build(app, version, wait_minutes=40):
    vstr = version['attributes']['versionString']
    deadline = time.time() + wait_minutes * 60
    while True:
        r = get('/builds', **{'filter[app]': app['id'], 'filter[preReleaseVersion.version]': vstr,
                              'sort': '-uploadedDate', 'limit': 5})
        valid = [b for b in r['data'] if b['attributes'].get('processingState') == 'VALID' and not b['attributes'].get('expired')]
        newest = r['data'][0] if r['data'] else None
        if newest and newest['attributes'].get('processingState') == 'PROCESSING' and time.time() < deadline:
            print(f"Build {newest['attributes']['version']} is still processing; waiting...")
            time.sleep(60)
            continue
        if not valid:
            problems.append('build: no processed build for this version yet')
            return
        build = valid[0]
        send('PATCH', f"/appStoreVersions/{version['id']}/relationships/build",
             {'data': {'type': 'builds', 'id': build['id']}}, f"Build {build['attributes']['version']}")
        return


def review_notes(version, notes):
    st, r = asc.call('GET', f"/appStoreVersions/{version['id']}/appStoreReviewDetail")
    if st == 200 and r.get('data'):
        d = r['data']
        send('PATCH', f"/appStoreReviewDetails/{d['id']}", {'data': {'type': 'appStoreReviewDetails', 'id': d['id'],
             'attributes': {'notes': notes, 'demoAccountRequired': False}}}, 'Review notes')
        a = d['attributes']
        if not (a.get('contactEmail') and a.get('contactPhone') and a.get('contactFirstName')):
            problems.append('App Review contact (name, phone, email) is empty: fill it in on the version page in App Store Connect')
    else:
        send('POST', '/appStoreReviewDetails', {'data': {'type': 'appStoreReviewDetails',
             'attributes': {'notes': notes, 'demoAccountRequired': False},
             'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': version['id']}}}}}, 'Review notes')
        problems.append('App Review contact (name, phone, email) is empty: fill it in on the version page in App Store Connect')


def submit(app, version):
    st, r = asc.call('GET', q('/reviewSubmissions', **{'filter[app]': app['id'], 'filter[platform]': 'IOS',
                                                       'filter[state]': 'READY_FOR_REVIEW'}))
    existing = r.get('data') if st == 200 else []
    if existing:
        sub = existing[0]
        print('Using the open review submission', sub['id'])
    else:
        r = send('POST', '/reviewSubmissions', {'data': {'type': 'reviewSubmissions', 'attributes': {'platform': 'IOS'},
                 'relationships': {'app': {'data': {'type': 'apps', 'id': app['id']}}}}}, 'Review submission')
        if not r:
            return False
        sub = r['data']
    st, items = asc.call('GET', f"/reviewSubmissions/{sub['id']}/items")
    if not (st == 200 and items.get('data')):
        if not send('POST', '/reviewSubmissionItems', {'data': {'type': 'reviewSubmissionItems', 'relationships': {
                'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': sub['id']}},
                'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': version['id']}}}}}, 'Add version to submission'):
            return False
    return bool(send('PATCH', f"/reviewSubmissions/{sub['id']}", {'data': {'type': 'reviewSubmissions', 'id': sub['id'],
                     'attributes': {'submitted': True}}}, 'Submit for review'))


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    bundle, meta_path, shots = sys.argv[1:4]
    meta = json.load(open(meta_path, encoding='utf-8'))
    app = find_app(bundle)
    version = editable_version(app)
    info = editable_app_info(app)
    vloc = text_fields(meta, version, info)
    age_rating(info)
    content_rights(app)
    free_price(app)
    availability(app, meta.get('excludeTerritories', []))
    if vloc:
        screenshots(vloc, meta['screenshotDisplayType'], shots)
    attach_build(app, version)
    review_notes(version, meta['reviewNotes'])
    if '--submit' in sys.argv:
        if submit(app, version):
            print('::notice::Submitted for App Review.')
        else:
            print('::error::Not submitted. What App Store Connect still needs is listed above.')
            for p in problems:
                print('::warning::' + p)
            sys.exit(1)
    for p in problems:
        print('::warning::' + p)


if __name__ == '__main__':
    main()
