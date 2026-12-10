#!/usr/bin/env python3
"""
Builds the CQ.AI Workspaces managed package source from the main project, so every file has one copy (force-app).

    python3 scripts/build_workspaces_package.py          # rebuild packages/cq-ai-workspaces/force-app and post-install
    python3 scripts/build_workspaces_package.py --check  # fail if the package copy is out of date

Run it before every package version (Lou, 10 Dec 2026: one combined managed package, enablement namespace; it takes over
CQ Mobile Intake Managed, which stays an unpromoted beta).

What goes where:
  - everything in force-app/main/default goes in the package, except what a managed package cannot hold (POST_INSTALL);
  - POST_INSTALL goes to packages/cq-ai-workspaces/post-install, deployed unmanaged after the package is installed;
  - dev-only/ (the Controlled Document Agent add-on reader) is never copied: it is for dev, where the agent's classes are
    unmanaged.
"""
import os, shutil, sys, filecmp

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'force-app', 'main', 'default')
PKG = os.path.join(ROOT, 'packages', 'cq-ai-workspaces')
OUT = os.path.join(PKG, 'force-app', 'main', 'default')
POST = os.path.join(PKG, 'post-install', 'main', 'default')

# Paths (relative to force-app/main/default) a managed package cannot hold. They are deployed after install.
POST_INSTALL = [
    'standardValueSets',        # Case Origin "Mobile Intake": standard value sets are not packageable
]

NAMESPACE = 'enablement'
# Lightning pages name our components c:x in the main project. In the package build every page that did this failed with
# "We couldn't retrieve the design time component information for component c:x" (10 Dec 2026), so the package copy
# names them with the namespace instead.
def fix_page(text):
    return text.replace('<componentName>c:', '<componentName>' + NAMESPACE + ':')


def is_post(rel):
    return any(rel == p or rel.startswith(p + os.sep) for p in POST_INSTALL)


def build(out, post):
    for d in (out, post):
        if os.path.exists(d):
            shutil.rmtree(d)
    n_pkg = n_post = 0
    for dp, _, fs in os.walk(SRC):
        for f in fs:
            if f == '.DS_Store':
                continue
            rel = os.path.relpath(os.path.join(dp, f), SRC)
            dest = os.path.join(post if is_post(rel) else out, rel)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            if f.endswith('.flexipage-meta.xml') and not is_post(rel):
                with open(os.path.join(dp, f)) as fh:
                    text = fix_page(fh.read())
                with open(dest, 'w') as fh:
                    fh.write(text)
            else:
                shutil.copy2(os.path.join(dp, f), dest)
            if is_post(rel):
                n_post += 1
            else:
                n_pkg += 1
    return n_pkg, n_post


def same(a, b):
    if not os.path.exists(a) or not os.path.exists(b):
        return os.path.exists(a) == os.path.exists(b)
    c = filecmp.dircmp(a, b)
    if c.left_only or c.right_only or c.diff_files or c.funny_files:
        return False
    return all(same(os.path.join(a, s), os.path.join(b, s)) for s in c.common_dirs)


if __name__ == '__main__':
    if '--check' in sys.argv:
        tmp = os.path.join(PKG, '.check')
        build(os.path.join(tmp, 'pkg'), os.path.join(tmp, 'post'))
        ok = same(os.path.join(tmp, 'pkg'), OUT) and same(os.path.join(tmp, 'post'), POST)
        shutil.rmtree(tmp)
        print('up to date' if ok else 'OUT OF DATE: run python3 scripts/build_workspaces_package.py')
        sys.exit(0 if ok else 1)
    n_pkg, n_post = build(OUT, POST)
    print(f'built {os.path.relpath(OUT, ROOT)}: {n_pkg} files; post-install: {n_post} files')
