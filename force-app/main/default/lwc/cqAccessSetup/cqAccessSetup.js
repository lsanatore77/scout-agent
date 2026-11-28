import { LightningElement } from 'lwc';
import isAdmin from '@salesforce/userPermission/ModifyAllData';

const TABS = [
    { key: 'scope', label: 'Scope' },
    { key: 'objects', label: 'Objects' },
    { key: 'sites', label: 'Sites' },
    { key: 'people', label: 'People' },
    { key: 'records', label: 'New Records & CQ.AI' }
];
const SCOPES = ['None', 'Site', 'Department', 'Division', 'Business Unit', 'Region'];
const PILL = { pub: 'cq-pill soft warn', rw: 'cq-pill soft warn', parent: 'cq-pill soft neu', shared: 'cq-pill soft neu' };

/**
 * Access Setup (Lou, 28 Nov 2026; board "Access Setup admin screen (demo)", doc "CQ.AI Access Design: Permissions and
 * Site Scoping"): where an admin scopes CQ.AI by site, department, division, business unit or region.
 *
 * DEMO SCREEN, NOT WIRED (Lou: build the admin interface first, without the wiring, to demonstrate and discuss).
 * Everything on it can be clicked and changes on screen, but nothing is saved, no group, rule, queue or sharing
 * setting changes, and a banner says so. The data is a snapshot of the dev org on 28 Nov 2026 (sites, people,
 * Personnel sites, object sharing settings, NC counts); extra grants, the Dallas and Chicago queues and rule counts
 * are illustrative. Admins only (Modify All Data).
 */
export default class CqAccessSetup extends LightningElement {
    tab = 'scope';
    scope = 'Site';
    source = 'picklist';
    method = 'rules';
    siteFromReporter = true;
    routeBySite = true;
    mySite = true;
    crossSite = 'exists';
    askAsPerson = false;
    showHierarchy = false;
    lastSync = 'today 2:00 AM';
    note;
    changes = 0;

    objects = [
        { key: 'nc', name: 'Nonconformance', how: 'Its own Org. Site', sharing: 'Public Read Only', kind: 'pub' },
        { key: 'md', name: 'Defects, Impacted Parts / Lots, Root Causes', how: 'Follow the NC automatically (master-detail)', sharing: 'Controlled by parent', kind: 'parent', child: true },
        { key: 'cn', name: 'Containments', how: 'Copied from the NC into Access Scope', sharing: 'Public Read Only', kind: 'pub', child: true },
        { key: 'ac', name: 'Corrections (Actions)', how: 'Copied from the NC into Access Scope', sharing: 'Public Read Only', kind: 'pub', child: true },
        { key: 'di', name: 'Dispositions, Investigations', how: 'Copied from the NC into Access Scope', sharing: 'Public Read Only', kind: 'pub', child: true },
        { key: 'hy', name: 'Hypotheses, Evidence (CQ.AI)', how: "Copied from the investigation's NC", sharing: 'Public Read/Write', kind: 'rw', child: true },
        { key: 'co', name: 'Complaint', how: 'Its own Org. Site', sharing: 'Public Read Only', kind: 'pub' },
        { key: 'ca', name: 'CAPA', how: 'Its own Org. Site', sharing: 'Public Read Only', kind: 'pub' },
        { key: 'qe', name: 'Quality Events (CQ.AI)', how: 'The site of the person reporting', sharing: 'Public Read/Write', kind: 'rw' },
        { key: 'lp', name: 'Lots, Parts', how: 'Not scoped: shared reference data across sites', sharing: 'Public Read Only', kind: 'shared' }
    ];

    sites = [
        { key: 'Dallas', home: 2, read: 1, edit: 0, queue: 'Dallas NC Triage', ncs: 23, ready: true },
        { key: 'Chicago', home: 5, read: 1, edit: 1, queue: 'Chicago NC Triage', ncs: 9, ready: true },
        { key: 'Boston', home: 3, read: 0, edit: 0, queue: null, ncs: 0, ready: false }
    ];

    people = [
        { key: 'p1', name: 'Priya Shah', home: 'Chicago', dept: 'Quality', grants: [{ key: 'g1', text: 'Dallas · Edit', edit: true }] },
        { key: 'p2', name: 'Learner 05', home: 'Dallas', dept: 'Procurement', grants: [{ key: 'g2', text: 'Chicago · Read until 12/31/2026' }] },
        { key: 'p3', name: 'Learner 03', home: 'Boston', dept: 'Quality', grants: [] },
        { key: 'p4', name: 'Learner 06', home: 'Chicago', dept: 'Assembly', grants: [] },
        { key: 'p5', name: 'Lou Admin', home: null, dept: null, grants: [], allSites: true, note: '2 Personnel records' },
        { key: 'p6', name: 'Marcus Bell', home: null, dept: null, grants: [] }
    ];
    search = '';

    // grant pop-up
    granting = false;
    gPerson = 'p2';
    gSite = 'Boston';
    gAccess = 'Read';
    gUntil = '';
    gReason = '';

    get isAdmin() { return !!isAdmin; }

    // ------------------------------------------------------------ header and tabs
    get tabs() {
        return TABS.map((t) => ({ ...t, cls: 'tab' + (t.key === this.tab ? ' on' : ''), selected: String(t.key === this.tab) }));
    }
    handleTab(event) { this.tab = event.currentTarget.dataset.key; }
    get onScope() { return this.tab === 'scope'; }
    get onObjects() { return this.tab === 'objects'; }
    get onSites() { return this.tab === 'sites'; }
    get onPeople() { return this.tab === 'people'; }
    get onRecords() { return this.tab === 'records'; }

    get scopeLabel() { return this.scope === 'None' ? 'Off' : 'On, by ' + this.scope; }
    get siteCount() { return this.sites.length; }
    get peopleWithSite() { return 10; }
    get allSitesCount() { return 2; }
    handleSync() { this.lastSync = 'just now'; this.say('Demo: in the live version Sync Now brings every site group in step with Personnel and Site Access, and ends expired grants.'); }
    handleApply() {
        this.say(this.changes
            ? 'Demo: nothing was saved. Live, Apply Changes would save ' + this.changes + (this.changes === 1 ? ' change' : ' changes') + ' and update the groups and sharing rules.'
            : 'Demo: no changes to apply.');
    }
    say(text) { this.note = text; }
    handleNoteClose() { this.note = undefined; }
    touch() { this.changes++; }

    // ------------------------------------------------------------ scope
    get scopeOptions() {
        return SCOPES.map((s) => ({ key: s, cls: 'chip' + (s === this.scope ? ' on' : ''), pressed: String(s === this.scope) }));
    }
    handleScope(event) { this.scope = event.currentTarget.dataset.key; this.touch(); }
    get scopeOff() { return this.scope === 'None'; }
    get fieldName() { return this.scope === 'None' ? 'Site' : this.scope; }
    get sourcePicklistCls() { return 'opt' + (this.source === 'picklist' ? ' on' : ''); }
    get sourceLookupCls() { return 'opt' + (this.source === 'lookup' ? ' on' : ''); }
    get sourcePicklistOn() { return String(this.source === 'picklist'); }
    get sourceLookupOn() { return String(this.source === 'lookup'); }
    handleSource(event) { this.source = event.currentTarget.dataset.key; this.touch(); }
    get methodRulesCls() { return 'opt' + (this.method === 'rules' ? ' on' : ''); }
    get methodEngineCls() { return 'opt' + (this.method === 'engine' ? ' on' : ''); }
    get methodRulesOn() { return String(this.method === 'rules'); }
    get methodEngineOn() { return String(this.method === 'engine'); }
    handleMethod(event) { this.method = event.currentTarget.dataset.key; this.touch(); }
    get rulesUsed() { return this.sites.length * 2; }
    get meterStyle() { return 'width:' + Math.round(this.rulesUsed / 50 * 100) + '%'; }
    get notPrivate() { return this.objects.filter((o) => o.kind === 'pub' || o.kind === 'rw').length; }
    handleGoObjects() { this.tab = 'objects'; }

    // ------------------------------------------------------------ objects
    get objectRows() {
        return this.objects.map((o) => ({ ...o, nameCls: o.child ? 'oname child' : 'oname', pill: PILL[o.kind] }));
    }
    get hierarchyRows() {
        return this.objects.filter((o) => o.kind !== 'parent' && o.kind !== 'shared').map((o) => ({ key: o.key, name: o.name }));
    }
    handleHierarchy() { this.showHierarchy = !this.showHierarchy; }
    get hierarchyLabel() { return this.showHierarchy ? 'Hide per object' : 'Show per object'; }

    // ------------------------------------------------------------ sites
    get siteRows() {
        return this.sites.map((s) => ({
            ...s,
            extra: s.read + ' / ' + s.edit,
            queueText: s.queue || 'None: uses CQ Nonconformance Default Queue',
            queueCls: s.queue ? '' : 'warntext',
            statusText: s.ready ? '✓ Ready' : 'Create queue',
            statusCls: s.ready ? 'oktext' : 'warntext',
            needsQueue: !s.ready
        }));
    }
    handleCreateQueue(event) {
        const k = event.currentTarget.dataset.key;
        this.sites = this.sites.map((s) => (s.key === k ? { ...s, queue: k + ' NC Triage', ready: true } : s));
        this.touch();
        this.say('Demo: live, this creates the ' + k + ' NC Triage queue with the ' + k + ' quality team as members.');
    }
    handleAssignSites() { this.say('Demo: live, this lists the 66 NCs with no site and suggests each one from its owner\'s or reporter\'s home site.'); }

    // ------------------------------------------------------------ people
    get peopleRows() {
        const q = this.search.trim().toLowerCase();
        return this.people
            .filter((p) => !q || p.name.toLowerCase().includes(q) || String(p.home || '').toLowerCase().includes(q))
            .map((p) => ({
                ...p,
                homeText: p.home || 'No site',
                homeCls: p.home ? '' : 'warntext',
                hasGrants: p.grants.length > 0,
                grantPills: p.grants.map((g) => ({ ...g, cls: g.edit ? 'cq-pill soft info' : 'cq-pill soft neu' }))
            }));
    }
    get noPeople() { return this.peopleRows.length === 0; }
    handleSearch(event) { this.search = event.target.value; }
    handleGrantOpen(event) {
        const k = event.currentTarget.dataset.key;
        if (k) { this.gPerson = k; }
        const person = this.people.find((x) => x.key === this.gPerson);
        const other = this.sites.find((x) => !person || x.key !== person.home);   // a site other than their home site
        this.gSite = other ? other.key : this.sites[0].key;
        this.gAccess = 'Read'; this.gUntil = ''; this.gReason = '';
        this.granting = true;
    }
    handleGrantClose() { this.granting = false; }
    get personOptions() { return this.people.map((p) => ({ value: p.key, label: p.name, selected: p.key === this.gPerson })); }
    get siteOptions() { return this.sites.map((s) => ({ value: s.key, label: s.key, selected: s.key === this.gSite })); }
    get readCls() { return 'chip' + (this.gAccess === 'Read' ? ' on' : ''); }
    get editCls() { return 'chip' + (this.gAccess === 'Edit' ? ' on' : ''); }
    get readOn() { return String(this.gAccess === 'Read'); }
    get editOn() { return String(this.gAccess === 'Edit'); }
    get grantName() { const p = this.people.find((x) => x.key === this.gPerson); return p ? p.name : ''; }
    get grantTitle() { return 'Grant Site Access' + (this.grantName ? ' for ' + this.grantName : ''); }
    get accessHint() { return this.gAccess === 'Edit' ? 'Sees ' + this.gSite + ' records and can change them, within their job functions.' : 'Sees ' + this.gSite + ' records; cannot change them.'; }
    handleGField(event) {
        const f = event.target.dataset.f;
        this[f] = event.target.value;
    }
    handleGAccess(event) { this.gAccess = event.currentTarget.dataset.key; }
    handleGrantModalKey(event) { if (event.key === 'Escape') { this.granting = false; } }
    handleGrant() {
        const until = this.gUntil ? ' until ' + new Date(this.gUntil + 'T00:00:00').toLocaleDateString() : '';
        const text = this.gSite + ' · ' + this.gAccess + until;
        this.people = this.people.map((p) => (p.key === this.gPerson
            ? { ...p, grants: [...p.grants, { key: 'g' + Date.now(), text, edit: this.gAccess === 'Edit' }] } : p));
        this.granting = false;
        this.touch();
        this.say('Demo: ' + this.grantName + ' shown with ' + text + '. Live, they join the ' + this.gSite + ' ' + this.gAccess + ' group and the grant is recorded with who and when.');
    }

    // ------------------------------------------------------------ new records and CQ.AI
    toggleCls(on) { return 'tog' + (on ? '' : ' off'); }
    get fromReporterCls() { return this.toggleCls(this.siteFromReporter); }
    get routeCls() { return this.toggleCls(this.routeBySite); }
    get mySiteCls() { return this.toggleCls(this.mySite); }
    get askCls() { return this.toggleCls(this.askAsPerson); }
    get fromReporterOn() { return String(this.siteFromReporter); }
    get routeOn() { return String(this.routeBySite); }
    get mySiteOn() { return String(this.mySite); }
    get askOn() { return String(this.askAsPerson); }
    handleToggle(event) {
        const f = event.currentTarget.dataset.f;
        this[f] = !this[f];
        this.touch();
    }
    get crossOptions() {
        return [
            { key: 'none', title: 'Nothing', desc: 'Repeats, signals and suggestions use only records the person can see.' },
            { key: 'exists', title: 'That something exists, without details', desc: 'Counts only, never numbers, titles or people.' },
            { key: 'full', title: 'Full detail', desc: 'CQ.AI reads across sites. Choose only if every quality user may see every site.' }
        ].map((o) => ({ ...o, cls: 'opt' + (o.key === this.crossSite ? ' on' : ''), on: String(o.key === this.crossSite) }));
    }
    handleCross(event) { this.crossSite = event.currentTarget.dataset.key; this.touch(); }
    get crossExample() {
        if (this.crossSite === 'none') { return 'Triage shows only repeats the person can open; nothing about other sites.'; }
        if (this.crossSite === 'full') { return '✦ Repeat at Chicago 3 weeks ago: the same failure on another lot, with the NC number, owner and a link.'; }
        return '✦ 2 similar NCs at another site in the last 90 days. Ask a quality manager with access to see them.';
    }
}
