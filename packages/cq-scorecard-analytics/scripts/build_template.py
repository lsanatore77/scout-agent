#!/usr/bin/env python3
"""Builds the packaged dashboard template from the copy retrieved from dev.

  source/template/CQAI_Site_Scorecard   as Salesforce made it in dev (plain names, never edited by hand)
  force-app/.../waveTemplates/...       what the package ships (built here, never edited by hand)

Inside a package every custom object and field carries the package's prefix, so each one is written enablement__Name__c.
Run after every retrieve:  python3 scripts/build_template.py        (--check only compares)
"""
import json, pathlib, re, shutil, sys, tempfile, filecmp
ROOT = pathlib.Path(__file__).resolve().parent.parent
NAME, NS = 'CQAI_Site_Scorecard', 'enablement'
SRC = ROOT / 'source/template' / NAME
OUT = ROOT / 'force-app/main/default/waveTemplates' / NAME
CUSTOM = re.compile(r'(?<![A-Za-z0-9_])([A-Z][A-Za-z0-9_]*?__[cs])(?![a-z0-9])')
# per-org run details that Salesforce writes into the dataflow; a customer's org makes its own
DATAFLOW_DROP = ['nextRun', '_url', '_uid']

def build(out):
    if out.exists(): shutil.rmtree(out)
    names = set()
    def pre(m): names.add(m.group(1)); return f'{NS}__{m.group(1)}'
    for f in sorted(SRC.rglob('*')):
        if f.is_dir() or f.stat().st_size == 0: continue          # Salesforce sends one empty, unused file
        to = out / f.relative_to(SRC); to.parent.mkdir(parents=True, exist_ok=True)
        if f.suffix != '.json': shutil.copyfile(f, to); continue
        text = f.read_text(encoding='utf-8')
        if f.parent.name in ('dataflow', 'dashboards', 'dataset_files'): text = CUSTOM.sub(pre, text)
        data = json.loads(text)
        if f.parent.name == 'dataflow':
            for k in DATAFLOW_DROP: data.pop(k, None)
        to.write_text(json.dumps(data, indent=2, ensure_ascii=False) + '\n', encoding='utf-8')
    # every name must exist in the scorecard package
    objects = ROOT.parent / 'cq-site-scorecard/force-app/main/default/objects'
    known = {p.name for p in objects.iterdir()} | {p.name.split('.')[0] for p in objects.rglob('*.field-meta.xml')}
    missing = [n for n in names if n not in known and re.sub(r'__(Latitude|Longitude)__s$', '__c', n) not in known]
    if missing: sys.exit(f'Not in the scorecard package: {missing}')
    # nothing may point at a record in dev
    for f in out.rglob('*.json'):
        ids = re.findall(r'"(?:00l|0Fb|0Fc|0FK|069|005|02K)[A-Za-z0-9]{12,15}"', f.read_text(encoding='utf-8'))
        if ids: sys.exit(f'{f.name} points at dev records: {ids}')
    return names

if '--check' in sys.argv:
    tmp = pathlib.Path(tempfile.mkdtemp()) / NAME
    build(tmp)
    a = {p.relative_to(tmp): p for p in tmp.rglob('*') if p.is_file()}; b = {p.relative_to(OUT): p for p in OUT.rglob('*') if p.is_file()}
    same = a.keys() == b.keys() and all(filecmp.cmp(a[k], b[k], False) for k in a)
    print('Up to date' if same else 'Out of date: run python3 scripts/build_template.py'); sys.exit(0 if same else 1)
n = build(OUT)
print(f'Built {OUT.relative_to(ROOT)}: {len(n)} names prefixed'); print(', '.join(sorted(n)))
