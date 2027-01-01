#!/usr/bin/env python3
"""Add label_h {en,tr} (readable text) to every catalog value using macos/docs/okunabilir-deger-sozlugu.json. Raw 'label' is untouched."""
import json, re, shutil
R = 'macos/'
D = json.load(open(R + 'docs/okunabilir-deger-sozlugu.json'))
EX, LAMPS, SIDES, TOK = D['exact'], D['lamps'], D['sides'], D['tokens']
PAT = [(re.compile(p['regex'], re.I), p) for p in D['patterns']]
CHASSIS, UNIT = re.compile(D['chassis_regex'], re.I), re.compile(D['unit_token_regex'], re.I)

def cap(x):
    if not x: return x
    return ('İ' if x[0] == 'i' else x[0].upper()) + x[1:]

def cleancap(g):
    g = g.replace('_', '/')
    if g.isdigit() and g.startswith('0') and len(g) > 1: g = g.lstrip('0') or '0'
    return g.upper() if CHASSIS.match(g) else g

def human(raw):
    raw = raw.strip(); low = raw.lower()
    if low in EX: return dict(en=EX[low]['en'], tr=EX[low]['tr'])
    for rx, p in PAT:
        m = rx.fullmatch(raw)
        if m:
            out = {}
            for lg in ('en', 'tr'):
                t = p[lg]
                for i, g in enumerate(m.groups(), 1): t = t.replace('{%d}' % i, cleancap(g or ''))
                t = re.sub(r'\{\d+\}', '', t).strip()
                if lg == 'tr': t = re.sub(r'(\d)\.(\d)', r'\1,\2', t)
                out[lg] = t
            return out
    toks = [t for t in re.split(r'[_\s/]+', low) if t]
    en, tr, i = [], [], 0
    if not toks: return None
    while i < len(toks):
        t = toks[i]
        if i + 1 < len(toks) and t + '_' + toks[i + 1] in LAMPS: e = LAMPS[t + '_' + toks[i + 1]]; i += 1
        elif t in LAMPS: e = LAMPS[t]
        elif t in ('l', 'r') and i > 0: e = {k: '(' + SIDES[t][k] + ')' for k in ('en', 'tr')}
        elif t in TOK: e = TOK[t]
        elif UNIT.match(t) or CHASSIS.match(t):
            u = t.upper() if CHASSIS.match(t) else t
            e = dict(en=u, tr=u)
        else: return None
        en.append(e['en']); tr.append(e['tr']); i += 1
    return dict(en=cap(' '.join(en)), tr=cap(' '.join(tr)))

def run():
    p = R + 'docs/gizli-ozellikler-katalog.json'
    d = json.load(open(p)); seen, ok = set(), set()
    for cat in d['categories'].values():
        for f in cat['features']:
            for v in f.get('possible_values') or []:
                raw = v['label']['en']; seen.add(raw); h = human(raw)
                v.pop('label_h', None)
                if h:
                    ok.add(raw); items = list(v.items()); v.clear()
                    for k, x in items:
                        v[k] = x
                        if k == 'label': v['label_h'] = h
            cl = f.get('current_value_label')
            f.pop('current_value_label_h', None)
            if cl and cl.get('en') and (h := human(cl['en'])): f['current_value_label_h'] = h
    # popular section references catalog fields too: apply same
    for pop in d.get('popular', []):
        for f in pop['fields']:
            for v in f.get('possible_values') or []:
                h = human(v['label']['en']); v.pop('label_h', None)
                if h:
                    items = list(v.items()); v.clear()
                    for k, x in items:
                        v[k] = x
                        if k == 'label': v['label_h'] = h
            cl = f.get('current_value_label'); f.pop('current_value_label_h', None)
            if cl and cl.get('en') and (h := human(cl['en'])): f['current_value_label_h'] = h
    open(p, 'w').write(json.dumps(d, ensure_ascii=False, indent=1))
    shutil.copyfile(p, R + 'BMWWorkshop/Resources/gizli-ozellikler-katalog.json')
    shutil.copyfile(R + 'docs/f30-ozellik-paketleri.json', R + 'BMWWorkshop/Resources/f30-ozellik-paketleri.json')
    print('label_h distinct %d/%d' % (len(ok), len(seen)))

run()
