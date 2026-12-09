#!/usr/bin/env python3
"""Build manifest/package.xml from what is in force-app/main/default.

Run from the repo root:  python3 tools/build_manifest.py
The manifest lists every component in the source folder, so it never drifts.

Custom objects we own (name ends in __c, __mdt and has an object file) are
listed whole as CustomObject. Objects we only extend (standard objects such as
Case, and CQ's compliancequest__ objects) are listed field by field, so a
deploy never touches the object itself.
"""
import os
import sys
from collections import defaultdict
from xml.sax.saxutils import escape

API = "67.0"
ROOT = os.path.join("force-app", "main", "default")

# folder -> (metadata type, file suffix that marks one component)
SIMPLE = {
    "applications": ("CustomApplication", ".app-meta.xml"),
    "classes": ("ApexClass", ".cls"),
    "triggers": ("ApexTrigger", ".trigger"),
    "pages": ("ApexPage", ".page"),
    "customPermissions": ("CustomPermission", ".customPermission-meta.xml"),
    "externalCredentials": ("ExternalCredential", ".externalCredential-meta.xml"),
    "namedCredentials": ("NamedCredential", ".namedCredential-meta.xml"),
    "flexipages": ("FlexiPage", ".flexipage-meta.xml"),
    "layouts": ("Layout", ".layout-meta.xml"),
    "permissionsets": ("PermissionSet", ".permissionset-meta.xml"),
    "permissionsetgroups": ("PermissionSetGroup", ".permissionsetgroup-meta.xml"),
    "standardValueSets": ("StandardValueSet", ".standardValueSet-meta.xml"),
    "staticresources": ("StaticResource", ".resource-meta.xml"),
    "tabs": ("CustomTab", ".tab-meta.xml"),
    "customMetadata": ("CustomMetadata", ".md-meta.xml"),
}
BUNDLES = {"lwc": "LightningComponentBundle", "aura": "AuraDefinitionBundle",
           "lightningTypes": "LightningTypeBundle"}
CHILDREN = {"fields": ("CustomField", ".field-meta.xml"),
            "recordTypes": ("RecordType", ".recordType-meta.xml"),
            "listViews": ("ListView", ".listView-meta.xml"),
            "validationRules": ("ValidationRule", ".validationRule-meta.xml"),
            "webLinks": ("WebLink", ".webLink-meta.xml"),
            "compactLayouts": ("CompactLayout", ".compactLayout-meta.xml"),
            "fieldSets": ("FieldSet", ".fieldSet-meta.xml")}


def owned(obj, path):
    return obj.endswith(("__c", "__mdt")) and not obj.startswith("compliancequest__") \
        and os.path.exists(os.path.join(path, obj + ".object-meta.xml"))


def collect():
    out = defaultdict(set)
    for folder, (mtype, suffix) in SIMPLE.items():
        d = os.path.join(ROOT, folder)
        if os.path.isdir(d):
            for f in os.listdir(d):
                if f.endswith(suffix):
                    out[mtype].add(f[: -len(suffix)])
    for folder, mtype in BUNDLES.items():
        d = os.path.join(ROOT, folder)
        if os.path.isdir(d):
            out[mtype].update(n for n in os.listdir(d) if os.path.isdir(os.path.join(d, n)))
    d = os.path.join(ROOT, "objects")
    for obj in sorted(os.listdir(d)):
        p = os.path.join(d, obj)
        if owned(obj, p):
            out["CustomObject"].add(obj)
            continue  # the whole object, children included
        for sub, (mtype, suffix) in CHILDREN.items():
            sp = os.path.join(p, sub)
            if os.path.isdir(sp):
                out[mtype].update(obj + "." + f[: -len(suffix)] for f in os.listdir(sp) if f.endswith(suffix))
    d = os.path.join(ROOT, "reports")
    if os.path.isdir(d):
        for folder in os.listdir(d):
            fp = os.path.join(d, folder)
            if os.path.isdir(fp):
                out["Report"].add(folder)  # the folder itself
                out["Report"].update(folder + "/" + f[: -len(".report-meta.xml")]
                                     for f in os.listdir(fp) if f.endswith(".report-meta.xml"))
    return out


def write(out, path):
    lines = ['<?xml version="1.0" encoding="UTF-8"?>',
             '<Package xmlns="http://soap.sforce.com/2006/04/metadata">']
    for mtype in sorted(out):
        lines.append("    <types>")
        lines += ["        <members>%s</members>" % escape(m) for m in sorted(out[mtype])]
        lines.append("        <name>%s</name>" % mtype)
        lines.append("    </types>")
    lines.append("    <version>%s</version>" % API)
    lines.append("</Package>")
    with open(path, "w") as fh:
        fh.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    out = collect()
    write(out, sys.argv[1] if len(sys.argv) > 1 else os.path.join("manifest", "package.xml"))
    for mtype in sorted(out):
        print("%-28s %d" % (mtype, len(out[mtype])))
