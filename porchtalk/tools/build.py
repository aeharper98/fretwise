#!/usr/bin/env python3
"""Builds Porch Talk's data from porchtalk/data and checks it.

    python3 porchtalk/tools/build.py             write Shared/sayings.json and Widget/PlaceChoice.swift
    python3 porchtalk/tools/build.py --check     fail if the data has problems or the outputs are stale
    python3 porchtalk/tools/build.py --validate  only check the data; write nothing

data/regions/*.json: one file per region: id, name, country (ISO code), lang (voice), blurb, its
sayings and its words. Sayings have id, text, means; words have id (starting "w-"), word, means.
Both can have where, origin, example, say, literal, and "also": [other region ids].
data/places.json: ordered rules that map a country, state, town or coordinates to regions; the
first rule that matches wins. Words go into sayings.json beside the sayings, with "kind": "word".
"""
import glob, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SAYING_KEYS = {'id', 'text', 'means', 'where', 'origin', 'example', 'say', 'literal', 'also'}
WORD_KEYS = {'id', 'word', 'means', 'where', 'origin', 'example', 'say', 'literal', 'also'}
REGION_KEYS = {'id', 'name', 'country', 'lang', 'blurb', 'sayings', 'words'}
RULE_KEYS = {'country', 'state', 'cities', 'minLat', 'maxLat', 'minLon', 'maxLon', 'regions', 'note'}
COUNTRY_ORDER = ['US', 'GB', 'IE', 'CA', 'AU', 'NZ']


def load():
    problems, regions, sayings = [], [], []
    for path in sorted(glob.glob(os.path.join(ROOT, 'data', 'regions', '*.json'))):
        name = os.path.basename(path)
        try:
            r = json.load(open(path, encoding='utf-8'))
        except ValueError as e:
            problems.append(f'{name}: not valid JSON ({e})')
            continue
        extra = set(r) - REGION_KEYS
        if extra: problems.append(f'{name}: unknown keys {sorted(extra)}')
        for k in ('id', 'name', 'country', 'blurb', 'sayings'):
            if k not in r: problems.append(f'{name}: missing {k}')
        if not re.fullmatch(r'[a-z][a-z0-9]*', r.get('id', '')): problems.append(f'{name}: id must be lowercase letters and digits')
        regions.append({k: r[k] for k in ('id', 'name', 'country', 'blurb', 'lang') if k in r})
        for s in r.get('sayings', []):
            extra = set(s) - SAYING_KEYS
            if extra: problems.append(f"{name} {s.get('id')}: unknown keys {sorted(extra)}")
            for k in ('id', 'text', 'means'):
                if not s.get(k): problems.append(f"{name} {s.get('id')}: missing {k}")
            out = {k: s[k] for k in ('id', 'text', 'means', 'where', 'origin', 'example', 'say', 'literal') if s.get(k)}
            out['regions'] = [r['id']] + [x for x in s.get('also', []) if x != r['id']]
            sayings.append(out)
        for w in r.get('words', []):
            extra = set(w) - WORD_KEYS
            if extra: problems.append(f"{name} {w.get('id')}: unknown keys {sorted(extra)}")
            for k in ('id', 'word', 'means'):
                if not w.get(k): problems.append(f"{name} {w.get('id')}: missing {k}")
            if not str(w.get('id', '')).startswith('w-'): problems.append(f"{name} {w.get('id')}: word ids start with w-")
            out = {'id': w.get('id', ''), 'text': w.get('word', ''), 'kind': 'word'}
            out.update({k: w[k] for k in ('means', 'where', 'origin', 'example', 'say', 'literal') if w.get(k)})
            out['regions'] = [r['id']] + [x for x in w.get('also', []) if x != r['id']]
            sayings.append(out)
    places = json.load(open(os.path.join(ROOT, 'data', 'places.json'), encoding='utf-8'))
    ids = [r['id'] for r in regions]
    for dup in {i for i in ids if ids.count(i) > 1}: problems.append(f'region id {dup} used twice')
    sids = [s['id'] for s in sayings]
    for dup in {i for i in sids if sids.count(i) > 1}: problems.append(f'saying id {dup} used twice')
    known = set(ids)
    for s in sayings:
        for x in s['regions']:
            if x not in known: problems.append(f"{s['id']}: unknown region {x}")
        if len(s['text']) > 90: problems.append(f"{s['id']}: text is {len(s['text'])} characters; keep it under 90 for the lock screen")
        if not re.fullmatch(r'[a-z0-9-]+', s['id']): problems.append(f"{s['id']}: ids are lowercase words joined by hyphens")
    for i, rule in enumerate(places):
        extra = set(rule) - RULE_KEYS
        if extra: problems.append(f'places rule {i}: unknown keys {sorted(extra)}')
        for x in rule.get('regions', []):
            if x not in known: problems.append(f'places rule {i}: unknown region {x}')
    for r in regions:
        n = sum(1 for s in sayings if r['id'] in s['regions'] and s.get('kind') != 'word')
        if n < 5: problems.append(f"{r['id']}: only {n} sayings; a widget needs at least 5 to rotate")
    order = lambda r: (COUNTRY_ORDER.index(r['country']) if r['country'] in COUNTRY_ORDER else len(COUNTRY_ORDER), r['country'], ids.index(r['id']))
    regions.sort(key=order)
    rules = [{k: v for k, v in rule.items() if k != 'note'} for rule in places]
    return problems, {'regions': regions, 'places': rules, 'sayings': sayings}


def swift_enum(library):
    lines = ['// Generated by tools/build.py from data/regions. Edit the data, then run the script.',
             'import AppIntents', '',
             '/// The places a widget can be set to, in its Edit Widget settings.',
             'enum PlaceChoice: String, AppEnum {', '    case here']
    lines += [f"    case {r['id']}" for r in library['regions']]
    lines += ['', '    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Place" }', '',
              '    static var caseDisplayRepresentations: [PlaceChoice: DisplayRepresentation] {', '        [',
              '            .here: "Same as the app",']
    lines += [f"            .{r['id']}: {json.dumps(r['name'], ensure_ascii=False)}," for r in library['regions']]
    lines += ['        ]', '    }', '}', '']
    return '\n'.join(lines)


def main():
    problems, library = load()
    outputs = {
        os.path.join(ROOT, 'Shared', 'sayings.json'): json.dumps(library, ensure_ascii=False, indent=1) + '\n',
        os.path.join(ROOT, 'Widget', 'PlaceChoice.swift'): swift_enum(library),
    }
    if '--validate' in sys.argv:
        for p in problems: print('problem:', p)
        if problems: sys.exit(1)
        n_words = sum(1 for s in library['sayings'] if s.get('kind') == 'word')
        print(f"data is fine: {len(library['sayings']) - n_words} sayings and {n_words} words")
        return
    check = '--check' in sys.argv
    if check:
        for path, text in outputs.items():
            if not os.path.exists(path) or open(path, encoding='utf-8').read() != text:
                problems.append(f'{os.path.relpath(path, ROOT)} is out of date: run python3 porchtalk/tools/build.py')
    for p in problems: print('problem:', p)
    if problems: sys.exit(1)
    if not check:
        for path, text in outputs.items(): open(path, 'w', encoding='utf-8').write(text)
    words = [s for s in library['sayings'] if s.get('kind') == 'word']
    per = {r['id']: (sum(1 for s in library['sayings'] if r['id'] in s['regions'] and s.get('kind') != 'word'),
                     sum(1 for s in words if r['id'] in s['regions'])) for r in library['regions']}
    print(f"{len(library['sayings']) - len(words)} sayings and {len(words)} words in {len(library['regions'])} regions, {len(library['places'])} place rules")
    print(', '.join(f'{k} {a}+{b}w' for k, (a, b) in per.items()))


if __name__ == '__main__':
    main()
