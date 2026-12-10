import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import find from '@salesforce/apex/CqDemoGuide.find';

/**
 * CQ.AI Demo Guide (Lou, 8 Dec 2026): for people who demo CQ. The processes, and under each the use cases to show; Start Demo
 * opens the record (or page) at the right step. Records are named by number, so this works in any org once its numbers are
 * filled in; CqDemoGuide finds them here with their stage now, and the card warns when a record has moved past the stage the
 * demo expects (it needs resetting). Proof of concept: the list is kept here for now; per org it would move to a list an
 * admin keeps.
 */
const PROCESSES = [
    { key: 'complaint', label: 'Complaints', intro: 'From the customer\'s report to a closed complaint: triage, the owner\'s steps, reportability, the reply and verification.' },
    { key: 'nc', label: 'Nonconformance', intro: 'From a problem found on the floor to a verified fix: triage, disposition and investigation, implementation and verification.' },
    { key: 'home', label: 'Quality Home and Inbox', intro: 'Where every user starts: what is waiting, what is theirs, and one place to act on it.' }
];
const CASES = [
    { key: 'c-triage', process: 'complaint', title: 'Triage a New Complaint', record: 'COM-0000000011', stage: 'Triage', step: 'triage',
        story: 'Balloon slow to deflate after inflation. Decide it is a complaint, make the first reportability call, and give each step to someone.',
        points: ['CQ.AI reads the report and fills the gaps', 'Reportability call at triage, not weeks later', 'Finish Triage is one signed step'] },
    { key: 'c-overview', process: 'complaint', title: 'The Owner\'s Overview', record: 'COM-0000000002', stage: 'In Progress',
        story: 'Intermittent device shutdown traced to a circuit board. Every step in one table: who has it, its status, its due date.',
        points: ['Open any step, as its assignee would', 'Reassign a step without leaving the page', 'The FDA decision tree runs right here'] },
    { key: 'c-verify', process: 'complaint', title: 'Verify and Close', record: 'COM-0000000032', stage: 'Verification',
        story: 'Every step is complete. The owner verifies each one, or sends it back, then closes the complaint with a conclusion code.',
        points: ['The same table as the Overview, every row Complete', 'Verify is signed when CQ asks', 'Close waits for every step and the reply'] },
    { key: 'c-inbox', process: 'complaint', title: 'Complaints Waiting for Triage', page: 'Triage_Inbox', state: { c__view: 'waiting', c__process: 'complaint' },
        story: 'The Inbox, filtered to complaints nobody has taken yet. Take several at once, then open one.',
        points: ['Take Ownership stays on the list', 'Open goes straight to the triage screen'] },
    { key: 'n-report', process: 'nc', title: 'Report a Nonconformance', page: 'Report_a_Nonconformance',
        story: 'Anyone on the floor reports a problem in a few fields; CQ.AI fills in the rest from what they wrote.',
        points: ['Plain-language report', 'Part and lot found for you'] },
    { key: 'n-triage', process: 'nc', title: 'Triage a Nonconformance', record: 'NC-000174', stage: 'Triage',
        story: 'Hub bond leak at pressure test. Decide what it is and who disposes of it and investigates.',
        points: ['Similar NCs surfaced by CQ.AI', 'Disposition and investigation assigned in one step'] },
    { key: 'n-investigate', process: 'nc', title: 'Disposition and Investigate', record: 'NC-000162', stage: 'Disposition_Investigate', part: 'investigation',
        story: 'Balloon slow to deflate at final functional test. Decide what to do with the units, and find the cause.',
        points: ['Disposition and investigation side by side', 'Escalate to CAPA only when the cause needs it'] },
    { key: 'n-implement', process: 'nc', title: 'Implement the Corrections', record: 'NC-000170', stage: 'Implement',
        story: 'Bracket hole offset. Complete the corrections the investigation called for.',
        points: ['Each correction with its owner and due date'] },
    { key: 'n-verify', process: 'nc', title: 'Verify the Fix', record: 'NC-000197', stage: 'Verification',
        story: 'Bond offset on 4 units at final inspection. Check the corrections worked, then close.',
        points: ['Signed verification', 'Close from the same page'] },
    { key: 'h-home', process: 'home', title: 'Quality Home', page: 'Quality_Home',
        story: 'The first page every user sees: approvals and triage sign-offs, what is waiting, and the binders.',
        points: ['Approvals and Triage Sign-off in one tabbed card', 'Everything drives to the Inbox, not to Salesforce pages'] },
    { key: 'h-inbox', process: 'home', title: 'My Records', page: 'Triage_Inbox', state: { c__view: 'mine', c__process: 'all' },
        story: 'Everything that is mine, across processes, grouped by what to do next.',
        points: ['One list for NCs and complaints', 'Pin the view you start on'] }
];

export default class CqDemoGuide extends NavigationMixin(LightningElement) {
    found = {};
    loaded = false;
    error;
    process = 'all';

    connectedCallback() { this.load(); }
    async load() {
        try {
            const names = CASES.filter((c) => c.record).map((c) => c.record);
            const rows = await find({ names });
            const f = {};
            (rows || []).forEach((r) => { f[r.name] = r; });
            this.found = f;
        } catch (e) { this.error = (e && e.body && e.body.message) || 'Could not look up the demo records.'; }
        this.loaded = true;
    }
    handleRefresh() { this.loaded = false; this.load(); }

    get tabs() {
        return [{ key: 'all', label: 'All' }, ...PROCESSES].map((p) => ({ ...p, cls: 'chip' + (p.key === this.process ? ' on' : ''), pressed: String(p.key === this.process) }));
    }
    handleTab(event) { this.process = event.currentTarget.dataset.key; }
    stageText(s) { return s === 'Disposition_Investigate' ? 'Disposition and Investigate' : s; }
    get sections() {
        return PROCESSES.filter((p) => this.process === 'all' || p.key === this.process).map((p) => ({
            ...p,
            cases: CASES.filter((c) => c.process === p.key).map((c) => {
                const r = c.record ? this.found[c.record] : null;
                let status; let statusCls = 'st'; let ready = true;
                if (!c.record) { status = 'Opens the page'; }
                else if (!this.loaded) { status = 'Looking for ' + c.record + '…'; ready = false; }
                else if (!r) { status = c.record + ' is not in this org. Set its number for this org.'; statusCls = 'st bad'; ready = false; }
                else if (c.stage && r.stage !== c.stage) { status = c.record + ' is now in ' + this.stageText(r.stage) + '; this demo expects ' + this.stageText(c.stage) + '. Reset it before the demo.'; statusCls = 'st warn'; }
                else { status = c.record + ' · ' + this.stageText(r.stage) + ' · ready'; statusCls = 'st ok'; }
                return { ...c, status, statusCls, cantStart: !ready, pointRows: (c.points || []).map((x, i) => ({ k: i, x })) };
            })
        }));
    }

    handleStart(event) {
        const c = CASES.find((x) => x.key === event.currentTarget.dataset.key);
        if (!c) { return; }
        if (c.page) {
            this[NavigationMixin.Navigate]({ type: 'standard__navItemPage', attributes: { apiName: c.page }, state: c.state || {} });
            return;
        }
        const r = this.found[c.record];
        if (!r) { return; }
        const state = {};
        if (c.step) { state.c__step = c.step; }
        if (c.part) { state.c__part = c.part; }
        this[NavigationMixin.Navigate]({ type: 'standard__recordPage', attributes: { recordId: r.id, actionName: 'view' }, state });
    }
}
