import { LightningElement, api } from 'lwc';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import getView from '@salesforce/apex/CqImplementWorkspace.getView';
import completeAction from '@salesforce/apex/CqImplementWorkspace.complete';
import skipAction from '@salesforce/apex/CqImplementWorkspace.skip';
import verifyAction from '@salesforce/apex/CqImplementWorkspace.verify';
import reassignAction from '@salesforce/apex/CqImplementWorkspace.reassign';
import remindAction from '@salesforce/apex/CqImplementWorkspace.sendReminder';
import closeAsAction from '@salesforce/apex/CqImplementWorkspace.closeAs';
import getCloseState from '@salesforce/apex/CqCloseFlow.getState';
import sendCloser from '@salesforce/apex/CqCloseFlow.send';
import takeBackCloser from '@salesforce/apex/CqCloseFlow.takeBack';
import remindCloser from '@salesforce/apex/CqCloseFlow.remind';
import sendBackCloser from '@salesforce/apex/CqCloseFlow.sendBack';
import containAction from '@salesforce/apex/CqImplementWorkspace.completeContainment';

const OBJ = 'compliancequest__SQX_Action__c';
const CN_OBJ = 'compliancequest__SQX_Containment__c';
const REOPEN = 'compliancequest__SQX_Action__c.cqext__cqui_Reopen';   // CQ's own Reopen: Send Back
const NC_OBJ = 'compliancequest__SQX_Nonconformance__c';
const NC_REOPEN_IMPL = 'compliancequest__SQX_Nonconformance__c.cqext__cqui_Reopenimplementation';
const NC_REOPEN_INV = 'compliancequest__SQX_Nonconformance__c.cqext__cqui_Reopeninvestigation';
const NC_ESCALATE = 'compliancequest__SQX_Nonconformance__c.cqext__cqui_Escalatecapa';
const ASK = 'Which corrections are late?,What was done on each correction?,What happens when all corrections are done?';
const DAY = 86400000;
const SEAT_ACTIONS = {
    containment: { action: 'containment_complete', label: 'Complete Containment', doing: 'Completing', signing: 'completing the containment' },
    complete: { action: 'implementation_complete', label: 'Complete Correction', doing: 'Completing', signing: 'completing the correction' },
    skip: { action: 'implementation_skip', label: 'Skip Correction', doing: 'Skipping', signing: 'skipping the correction' },
    verify: { action: 'implementation_verify', label: 'Verify Correction', doing: 'Verifying', signing: 'verifying the correction' }
};

/**
 * CQ.AI Implement workspace, the NC owner's view of everything that must finish before the NC can close (Lou, 27 Nov):
 * its containments (added in Triage, finished here) and its corrections, in Implement and Verification. The owner chases
 * what is open (Send Reminder, Reassign) and verifies what is done when CQ asks for it. An assignee completes their own.
 * Every row action opens one pop-up holding its form and, when CQ's policy asks, the signature (c-cq-sign-seat popup), so
 * the only signature on the page itself is Close. Send Back opens CQ's own Reopen in a new tab.
 * When every correction is done (CQ completes the NC: Verification) the owner closes it under the tables: Effective or
 * Ineffective, the closing summary, and the signature. Anything still open (a containment) is listed there and holds the
 * signature until it is done. Ineffective offers Reopen Implementation or Escalate to a CAPA (CQ's own actions, new tab).
 */
export default class CqImplementWorkspace extends LightningElement {
    @api recordId;
    v;
    loadError;
    error;
    note;              // what the last action did
    modalId;           // the containment or correction the pop-up is for
    modalKind;         // containment, complete, skip, verify, reassign
    modalError;
    whatWasDone = '';
    completedOn;
    skipReason = '';
    howChecked = '';
    reassignTo;
    files = [];
    busy = false;
    _seatActions;
    resolution;        // Effective or Ineffective
    closeSummary = '';
    _closeActions = [{ action: 'close', label: 'Close the Nonconformance', doing: 'Closing', signing: 'closing the nonconformance' }];
    cs;                // who closes (CqCloseFlow.State)
    way;               // self, send or admin
    pickedCloser;
    closerNote = '';
    adminReason = '';
    backReason = '';
    showBack = false;

    connectedCallback() {
        this.completedOn = this.todayIso();
        this.load();
    }

    async load() {
        try {
            this.v = await getView({ recordId: this.recordId });
            this.loadError = undefined;
            this.cs = this.v.status === 'Complete' ? await getCloseState({ ncId: this.recordId }) : undefined;   // also names the closer in the header
            if (this.cs) {
                const c = this.cs;
                // opens on I'll Close It when the owner may close it; otherwise on Send to an Approver (Lou 29 Nov)
                if (!this.way || (this.way === 'self' && !c.canSign) || (this.way === 'send' && !c.canSend)) {
                    this.way = c.canSign ? 'self' : c.canSend ? 'send' : c.canAdminClose ? 'admin' : undefined;
                }
                if (this.pickedCloser && !(c.candidates || []).some((k) => k.id === this.pickedCloser)) { this.pickedCloser = undefined; }
            }
        } catch (e) {
            this.loadError = this.msg(e, 'Could not read the corrections on this NC.');
        }
    }

    get ready() { return !!this.v; }
    msg(e, fallback) { return (e && e.body && e.body.message) || (e && e.message) || fallback; }
    todayIso() { const d = new Date(); const p = (n) => String(n).padStart(2, '0'); return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate()); }
    dateText(iso) { return iso ? new Date(iso + 'T00:00:00').toLocaleDateString() : '—'; }
    daysTo(iso) { return Math.round((new Date(iso + 'T00:00:00').getTime() - new Date(this.todayIso() + 'T00:00:00').getTime()) / DAY); }
    isLate(r) { return r.status === 'Open' && r.due && this.daysTo(r.due) < 0; }
    isLateCn(k) { return k.open && k.due && this.daysTo(k.due) < 0; }
    num(n) { return n === null || n === undefined ? '' : String(Number(n)); }
    dueLine(due) {
        const n = this.daysTo(due);
        return n === 0 ? 'Due today' : n > 0 ? 'Due in ' + n + (n === 1 ? ' day' : ' days') : -n + (n === -1 ? ' day late' : ' days late');
    }

    // ---- header
    get headerFields() {
        const v = this.v;
        return [
            { key: 'part', label: 'Part · Lot', value: [v.partNumber, v.lot].filter((x) => x).join(' · ') || '—' },
            { key: 'stage', label: 'Stage', value: v.stage || '—' },
            { key: 'rc', label: 'Root Cause', value: v.rootCause || '—' },
            { key: 'owner', label: 'Owner', value: v.ownerIsMe && v.owner ? v.owner + ' (you)' : v.owner || '—' },
            ...(this.assigneeField ? [this.assigneeField] : [])
        ];
    }
    /** Who the current step is with (Lou 29 Nov): open correction and containment assignees, or the closer in Verification. */
    get assigneeField() {
        const v = this.v;
        if (v.closed) { return null; }
        if (v.status === 'Complete') { return { key: 'asg', label: 'Assignee', value: (this.cs && this.cs.closerName) || 'Not chosen yet' }; }
        const names = [...new Set([...(v.rows || []).filter((r) => r.status === 'Open').map((r) => r.assignee),
            ...(v.containments || []).filter((k) => k.open).map((k) => k.assignee)].filter((x) => x))];
        if (!names.length) { return null; }
        return { key: 'asg', label: names.length > 1 ? 'Assignees' : 'Assignee', value: names.join(', ') };
    }
    get askSuggestions() { return ASK; }

    // ---- the counts
    get counts() {
        const rows = this.v.rows || [];
        const cns = this.v.containments || [];
        const ds = this.v.dispositions || [];
        const done = rows.filter((r) => r.status !== 'Open').length;
        return { total: rows.length, done, late: rows.filter((r) => this.isLate(r)).length + cns.filter((k) => this.isLateCn(k)).length + ds.filter((d) => this.isLateCn(d)).length,
                 verify: rows.filter((r) => r.toVerify).length, mineVerify: rows.filter((r) => r.canVerify).length,
                 cnTotal: cns.length, cnDone: cns.filter((k) => !k.open).length,
                 dTotal: ds.length, dDone: ds.filter((d) => !d.open).length };
    }
    /** Board 17 (Lou, 29 Nov): no stat tiles; each section card shows Complete or Pending beside its title, with the count. */
    secStatus(done, total) {
        if (!total) { return { text: 'None', cls: 'cq-pill soft neu', count: '' }; }
        const ok = done === total;
        return { text: ok ? 'Complete' : 'Pending', cls: 'cq-pill soft ' + (ok ? 'pos' : 'warn'), count: done + ' of ' + total + ' done' };
    }
    get cnStatus() { const c = this.counts; return this.secStatus(c.cnDone, c.cnTotal); }
    get dStatus() { const c = this.counts; return this.secStatus(c.dDone, c.dTotal); }
    get corrStatus() { const c = this.counts; return this.secStatus(c.done, c.total); }
    /** What the Overdue and To Verify tiles said, as tags beside Corrections, only when above 0. */
    get corrTags() {
        const c = this.counts;
        const lateRows = (this.v.rows || []).filter((r) => this.isLate(r)).length;
        const tags = [];
        if (lateRows) { tags.push({ key: 'late', text: lateRows + ' overdue', cls: 'cq-pill soft crit' }); }
        if (c.verify) { tags.push({ key: 'ver', text: c.verify + ' to verify' + (c.mineVerify ? ' (' + (c.mineVerify === c.verify ? 'you' : c.mineVerify + ' yours') + ')' : ''), cls: 'cq-pill soft ready' }); }
        return tags;
    }
    get hasRows() { return (this.v.rows || []).length > 0; }
    get hasContainments() { return (this.v.containments || []).length > 0; }
    get hasDispositions() { return (this.v.dispositions || []).length > 0; }
    get corrCls() { return this.hasContainments || this.hasDispositions ? 'divided' : ''; }
    get dispCls() { return this.hasContainments ? 'divided' : ''; }

    // ---- the disposition table, read only: CQ completes a disposition only before Implement, so here they are normally all done
    get dRows() {
        const v = this.v;
        return (v.dispositions || []).map((d) => {
            const late = this.isLateCn(d);
            let statusText = d.status || 'Draft'; let statusCls = 'cq-pill soft warn';
            if (late) { statusText = 'Overdue'; statusCls = 'cq-pill soft crit'; }
            else if (!d.open) { statusCls = 'cq-pill soft pos'; }
            else if (d.status === 'In Approval') { statusCls = 'cq-pill soft neu'; }
            const dueSub = d.open ? (d.due ? this.dueLine(d.due) : '') : d.completedOn ? 'Done ' + this.dateText(d.completedOn) + (d.completedBy ? ' by ' + d.completedBy : '') : '';
            const qty = d.open ? (d.left !== null && d.left !== undefined ? d.left : d.qty) : (d.disposed || d.qty);
            return {
                ...d, key: d.id, href: '/lightning/r/' + d.id + '/view', dueText: this.dateText(d.due), dueSub, dueSubCls: late ? 'sub crit' : 'sub',
                statusText, statusCls, lotText: d.lot ? 'Lot ' + d.lot : d.name, qtyText: this.num(qty) || '—',
                decision: d.type || (d.open ? 'Not decided yet' : '—'), decisionCls: d.type ? '' : 'cq-muted',
                dispositioner: d.assignee || '—'
            };
        });
    }
    /** One still open (an NC from before the Conclusion check, or completed in CQ's own screens): only Reopen Investigation helps. */
    get dispOpen() { return (this.v.dispositions || []).some((d) => d.open) && !this.v.closed; }
    get canReopenInv() { return this.v.isOwner; }

    // ---- the containment table
    get cnRows() {
        const v = this.v;
        return (v.containments || []).map((k) => {
            const late = this.isLateCn(k);
            let statusText = k.status || 'Draft'; let statusCls = 'cq-pill soft neu';
            if (late) { statusText = 'Overdue'; statusCls = 'cq-pill soft crit'; }
            else if (!k.open) { statusCls = 'cq-pill soft pos'; }
            const dueSub = k.open ? (k.due ? this.dueLine(k.due) : '') : k.completedOn ? 'Done ' + this.dateText(k.completedOn) + (k.completedBy ? ' by ' + k.completedBy : '') : '';
            return {
                ...k, key: k.id, href: '/lightning/r/' + k.id + '/view', dueText: this.dateText(k.due), dueSub, dueSubCls: late ? 'sub crit' : 'sub',
                statusText, statusCls, titleText: k.title || k.name,
                assigneeText: k.mine ? (k.assignee || '—') + ' (you)' : k.assignee || '—',
                showComplete: k.open && k.mine && v.mayComplete,
                showRemind: k.open && !k.mine && v.isOwner && v.mayImplement && v.canNotify && !!k.assigneeId,
                showReassign: k.open && v.isOwner && v.mayImplement
            };
        });
    }

    // ---- the correction table
    get rows() {
        const v = this.v;
        return (v.rows || []).map((r) => {
            const late = this.isLate(r);
            let statusText = r.status; let statusCls = 'cq-pill soft neu';
            if (late) { statusText = 'Overdue'; statusCls = 'cq-pill soft crit'; }
            else if (r.status === 'Complete') { statusCls = 'cq-pill soft pos'; }
            let dueSub = '';
            if (r.status === 'Open' && r.due) { dueSub = this.dueLine(r.due); }
            else if (r.status === 'Complete' && r.completedOn) { dueSub = 'Done ' + this.dateText(r.completedOn) + (r.completedBy ? ' by ' + r.completedBy : ''); }
            let verText = 'Not required';
            if (r.verifiedOn) { verText = 'Verified ' + this.dateText(r.verifiedOn) + (r.verifiedBy ? ' by ' + r.verifiedBy : ''); }
            else if (r.toVerify) { verText = r.canVerify ? 'To Verify (You)' : 'To Verify: ' + (r.verifier || v.owner || 'the NC owner'); }
            else if (r.needsVerification) { verText = 'After it is done: ' + (r.verifier || 'the NC owner'); }
            const isOpen = r.status === 'Open';
            return {
                ...r, key: r.id,
                href: '/lightning/r/' + r.id + '/view', dueText: this.dateText(r.due), dueSub, dueSubCls: late ? 'sub crit' : 'sub',
                statusText, statusCls, verText, verCls: r.canVerify ? 'you' : '',
                assigneeText: r.mine ? (r.assignee || '—') + ' (you)' : r.assignee || '—',
                showComplete: isOpen && r.mine && v.mayComplete,
                showRemind: isOpen && !r.mine && v.isOwner && v.mayImplement && v.canNotify && !!r.assigneeId,
                showReassign: isOpen && v.isOwner && v.mayImplement,
                showVerify: r.canVerify
            };
        });
    }
    get nextLine() {
        const v = this.v; const c = this.counts;
        const open = c.total - c.done;
        const cnOpen = c.cnTotal - c.cnDone;
        const dOpen = c.dTotal - c.dDone;
        const waiting = c.verify;
        if (v.closed) { return v.ncName + ' is closed' + (v.resolution ? ', ' + v.resolution : '') + '.'; }
        const verifying = v.stageKey === 'verification' || v.stage === 'Verification';
        if (!c.total && !cnOpen && !dOpen) {
            if (verifying) { return v.canClose ? 'No corrections were needed. Close ' + v.ncName + ' below.' : 'No corrections were needed. ' + v.ncName + ' is in Verification, where the owner closes it.'; }
            return 'No corrections on ' + v.ncName + ' yet. They are added in the investigation.';
        }
        const parts = [];
        if (cnOpen) { parts.push(cnOpen + (cnOpen === 1 ? ' containment is' : ' containments are') + ' open'); }
        if (dOpen) { parts.push(dOpen + (dOpen === 1 ? ' disposition is' : ' dispositions are') + ' open'); }
        if (open) { parts.push(open + (open === 1 ? ' correction is' : ' corrections are') + ' open'); }
        if (waiting) { parts.push(waiting + ' to verify'); }
        if (parts.length) {
            return parts.join(' and ') + '. When everything is done' + (waiting ? ' and verified' : '') + ', ' + v.ncName + ' can be closed in Verification.';
        }
        if (v.canClose) { return 'Everything is done. Close ' + v.ncName + ' below.'; }
        return verifying
            ? 'Every correction is done. ' + v.ncName + ' is in Verification, where the owner closes it.'
            : 'Every correction is done.';
    }

    // ---- the pop-up: one for every row action
    openModal(id, kind) {
        this.modalId = id; this.modalKind = kind; this.modalError = undefined; this.error = undefined; this.note = undefined;
        this.whatWasDone = ''; this.skipReason = ''; this.howChecked = ''; this.reassignTo = undefined; this.files = [];
        this.completedOn = this.todayIso();
        this._seatActions = undefined;
    }
    closeModal() { this.modalId = undefined; this.modalKind = undefined; this.modalError = undefined; }
    handleOpenContain(event) { this.openModal(event.currentTarget.dataset.id, 'containment'); }
    handleOpenComplete(event) { this.openModal(event.currentTarget.dataset.id, 'complete'); }
    handleOpenVerify(event) { this.openModal(event.currentTarget.dataset.id, 'verify'); }
    handleOpenReassign(event) { this.openModal(event.currentTarget.dataset.id, 'reassign'); }
    handleCancel() { if (!this.busy) { this.closeModal(); } }
    handleModalKey(event) { if (event.key === 'Escape') { this.handleCancel(); } }
    get showModal() { return !!this.modalKind; }
    get modalRow() { return (this.v.rows || []).find((r) => r.id === this.modalId); }
    get modalCn() { return (this.v.containments || []).find((k) => k.id === this.modalId); }
    get modalItem() { return this.modalCn || this.modalRow || {}; }
    get modalTitle() {
        const it = this.modalItem;
        const k = this.modalKind;
        const verb = k === 'containment' ? 'Complete Containment' : k === 'complete' ? 'Complete Correction' : k === 'skip' ? 'Skip Correction'
            : k === 'verify' ? 'Verify Correction' : 'Reassign';
        return verb + ' ' + (it.name || '');
    }
    get modalSub() {
        const it = this.modalItem;
        return [it.title, this.v.ncName, it.due ? 'Due ' + this.dateText(it.due) : null].filter((x) => x).join(' · ');
    }
    get isContainModal() { return this.modalKind === 'containment'; }
    get isWorkModal() { return this.modalKind === 'complete' || this.modalKind === 'skip'; }
    get isVerifyModal() { return this.modalKind === 'verify'; }
    get isReassignModal() { return this.modalKind === 'reassign'; }
    /** Board 19 (Lou, 29 Nov): a pop-up that signs is wider, the form on the left and the signature on the right. */
    get modalCls() { return 'cq-modal wide' + (this.hasSeat ? ' split' : ''); }
    get hasSeat() { return !!SEAT_ACTIONS[this.modalKind]; }
    get seatPolicyKey() { return this.isContainModal ? CN_OBJ : OBJ; }
    get seatName() { return this.isVerifyModal ? 'Verified By' : 'Completed By'; }

    // ---- complete or skip (a correction), complete (a containment)
    get isSkip() { return this.modalKind === 'skip'; }
    get isComplete() { return this.modalKind === 'complete'; }
    handleSkipMode() { this.modalKind = 'skip'; this._seatActions = undefined; }
    handleCompleteMode() { this.modalKind = 'complete'; this._seatActions = undefined; }
    handleDone(event) { this.whatWasDone = event.target.value; }
    handleDate(event) { this.completedOn = event.target.value; }
    handleReason(event) { this.skipReason = event.target.value; }
    handleUploadFinished(event) { this.files = [...this.files, ...(event.detail.files || []).map((f) => ({ key: f.documentId, name: f.name }))]; }
    get hasNewFiles() { return this.files.length > 0; }
    get today() { return this.todayIso(); }
    get acceptTypes() { return ['.pdf', '.png', '.jpg', '.jpeg', '.xlsx', '.xls', '.csv', '.docx', '.doc', '.txt']; }
    get workBlocker() {
        if (this.isSkip) { return this.skipReason.trim() ? null : 'Say why it is no longer needed'; }
        if (!this.whatWasDone.trim()) { return this.isContainModal ? 'Say what was contained' : 'Say what was done'; }
        if (!this.completedOn) { return 'Enter the completion date'; }
        if (this.completedOn > this.todayIso()) { return 'The completion date cannot be in the future'; }
        return null;
    }

    // ---- verify
    handleChecked(event) { this.howChecked = event.target.value; }
    get verifyBlocker() { return this.howChecked.trim() ? null : 'Say how you checked it'; }
    handleReopenCorrection() {   // CQ's own Reopen on the correction (not the closer's Send Back, below)
        const id = this.modalId;
        const back = encodeURIComponent('/lightning/r/' + id + '/view');
        window.open('/lightning/action/quick/' + REOPEN + '?objectApiName=' + OBJ + '&context=RECORD_DETAIL&recordId=' + id + '&backgroundContext=' + back, '_blank');
    }
    get modalFilesText() { return (this.modalItem.files || []).join(', '); }
    get modalHasFiles() { return (this.modalItem.files || []).length > 0; }
    get modalDoneText() { const r = this.modalItem; return r.remark || (r.skipReason ? 'Skipped: ' + r.skipReason : '—'); }
    get modalDoneOn() { const r = this.modalItem; return r.completedOn ? this.dateText(r.completedOn) + (r.completedBy ? ' by ' + r.completedBy : '') : '—'; }

    // ---- the pop-up's signature (c-cq-sign-seat popup)
    get modalBlocker() { return this.isVerifyModal ? this.verifyBlocker : this.workBlocker; }
    get cantSign() { return this.busy || !!this.modalBlocker; }
    get seatActions() {
        const key = this.modalKind;
        if (!this._seatActions || this._seatActions.key !== key) {
            const list = SEAT_ACTIONS[key] ? [SEAT_ACTIONS[key]] : [];
            list.key = key;
            this._seatActions = list;
        }
        return this._seatActions;
    }
    get signFor() {
        const it = this.modalItem;
        return it.name ? 'Signs for: ' + it.name + ', ' + (it.title || '') : '';
    }
    get seatMeaning() {
        const k = this.modalKind;
        return k === 'containment' ? 'confirm the containment was done as described'
            : k === 'skip' ? 'confirm this correction is no longer needed, for the reason given'
            : k === 'verify' ? 'confirm the correction was done and works' : 'confirm the correction was done as described';
    }
    modalSubmit = async ({ comment, password }) => {
        const b = this.modalBlocker;
        if (b) { throw new Error(b + '.'); }
        const it = this.modalItem;
        const args = { comment: comment || null, password: password || null };
        const k = this.modalKind;
        await this.run(async () => {
            if (k === 'containment') {
                return (await containAction({ ...args, containmentId: it.id, whatWasContained: this.whatWasDone.trim(), completedOn: this.completedOn })).message;
            }
            if (k === 'verify') { return (await verifyAction({ ...args, actionId: it.id, verifiedComment: this.howChecked.trim() })).message; }
            if (k === 'skip') { await skipAction({ ...args, actionId: it.id, reason: this.skipReason.trim() }); return it.name + ' skipped.'; }
            await completeAction({ ...args, actionId: it.id, whatWasDone: this.whatWasDone.trim(), completedOn: this.completedOn });
            return it.name + ' completed.';
        }, 'That was not saved.', true);
    };

    // ---- reassign and remind
    get userFilter() { return { criteria: [{ fieldPath: 'IsActive', operator: 'eq', value: true }] }; }
    handlePick(event) { this.reassignTo = event.detail.recordId; }
    get cantReassign() { return this.busy || !this.reassignTo; }
    async handleReassign() {
        const it = this.modalItem;
        try { await this.run(async () => (await reassignAction({ actionId: it.id, userId: this.reassignTo })).message, 'It was not reassigned.', false); }
        catch (e) { this.modalError = e.message; }
    }
    async handleRemind(event) {
        const id = event.currentTarget.dataset.id;
        try { await this.run(async () => (await remindAction({ actionId: id })).message, 'The reminder was not sent.', false); }
        catch (e) { this.error = e.message; }
    }

    /** Does one thing, then closes the pop-up, says what happened and reads the NC again. A refusal is thrown back. */
    async run(fn, failed, refreshPage) {
        this.busy = true; this.error = undefined; this.note = undefined; this.modalError = undefined;
        try {
            this.note = await fn();
            this.closeModal();
            await this.load();
            if (refreshPage) {
                try { await notifyRecordUpdateAvailable([{ recordId: this.recordId }]); } catch (e) { /* the page refreshes on its own later */ }
            }
        } catch (e) {
            throw new Error(this.msg(e, failed));
        } finally {
            this.busy = false;
        }
    }
    handleDismiss() { this.note = undefined; }

    // ---- close the NC (Verification): who closes (CqCloseFlow)
    get showClose() { return this.v.canClose && !!this.cs; }
    get choosing() { return !this.cs.closerId; }                       // nobody asked yet: the owner (or an admin) decides
    get showWays() { return this.choosing && this.wayOpts.length > 1; }
    get wayOpts() {
        const c = this.cs; const list = [];
        if (c.canSign) { list.push({ key: 'self', title: 'I\'ll Close It', desc: c.ownerIsApprover ? 'You are the owner and on the approver list.' : 'You are the owner, and an administrator.' }); }
        if (c.canSend) { list.push({ key: 'send', title: 'Send to an Approver', desc: 'Someone who did not work on this NC reviews and signs.' }); }
        if (c.canAdminClose) { list.push({ key: 'admin', title: 'Close as Administrator', desc: 'When nobody else can. Asks for a reason.' }); }
        return list.map((o) => ({ ...o, cls: 'segbtn' + (this.way === o.key ? ' on' : ''), pressed: String(this.way === o.key) }));
    }
    /** Board 20 (Lou, 29 Nov): the chosen way's line, under the switch. */
    get wayDesc() { const o = this.wayOpts.find((x) => x.key === this.way); return o ? o.desc : null; }
    /** The close card's tag: Ready to Close, Waiting for the closer, or Sent Back. */
    get closeTag() {
        if (this.showWaiting) { return { text: 'Waiting for ' + this.cs.closerName, cls: 'cq-pill soft warn' }; }
        if (this.sentBackText) { return { text: 'Sent Back', cls: 'cq-pill soft warn' }; }
        return { text: 'Ready to Close', cls: 'cq-pill soft ready' };
    }
    handleWay(event) { this.way = event.currentTarget.dataset.key; }
    get isAdminWay() { return this.way === 'admin'; }
    get showWaiting() { return !!this.cs.closerId && !this.cs.iAmCloser && this.way !== 'admin'; }
    get showAdminTakeover() { return this.cs.canAdminClose; }
    handleAdminTakeover() { this.way = 'admin'; }
    get showAsk() { return this.cs.iAmCloser; }
    get showPicker() { return this.choosing && this.way === 'send'; }
    get showForm() {
        if (this.showBack) { return false; }
        if (this.way === 'admin') { return this.cs.canAdminClose; }
        if (this.cs.iAmCloser) { return this.cs.canSign; }
        return this.choosing && this.way === 'self' && this.cs.canSign;
    }
    get showSendBackBtn() { return this.cs.iAmCloser && !this.showBack; }
    get showSendBackOnly() { return this.cs.iAmCloser && !this.cs.canSign && !this.showBack; }
    get showBackForm() { return this.cs.iAmCloser && this.showBack; }
    get closeIntro() {
        if (this.cs.iAmCloser) { return 'You were asked to close this NC. Look at what was done above, then pick the resolution and sign.'; }
        if (this.showWaiting) { return 'Every correction is done, and the closer you chose is reviewing it.'; }
        return 'Did the corrections hold? Choose who closes. If it is you, pick the resolution and sign. If it is someone else, they review and sign.';
    }
    get sentBackText() { return this.choosing ? this.cs.sentBack : null; }
    fmtDay(dt) { return dt ? new Date(dt).toLocaleDateString(undefined, { month: 'short', day: 'numeric' }) : ''; }
    get askedLine() { const c = this.cs; return ['Sent ' + this.fmtDay(c.askedOn), c.note ? 'Note: ' + c.note : null].filter((x) => x).join(' · '); }
    get askedOnText() { return this.cs.askedOn ? ' on ' + this.fmtDay(this.cs.askedOn) + (this.cs.note ? ':' : '.') : (this.cs.note ? ':' : '.'); }
    get hasCandidates() { return (this.cs.candidates || []).length > 0; }
    get leftOutText() { const l = this.cs.leftOut || []; return l.length ? 'Not available: ' + l.join('; ') + '.' : ''; }
    get noCandidateTail() { return this.cs.canAdminClose ? 'As an administrator you can close it with a reason.' : 'Ask your administrator to close it, or to give the Approver role to someone else.'; }
    get closerRows() {
        return (this.cs.candidates || []).map((k) => {
            const on = k.id === this.pickedCloser;
            return { ...k, cls: on ? 'picked' : '', sel: String(on), btn: on ? 'Chosen' : 'Select', btnCls: on ? 'cq-btn-primary cq-btn-sm' : 'cq-btn-outline cq-btn-sm',
                     jobText: k.jobFunction || '—', siteText: k.site || '—', waitText: k.waiting ? k.waiting + (k.waiting === 1 ? ' NC' : ' NCs') : 'None' };
        });
    }
    handlePickCloser(event) { this.pickedCloser = event.currentTarget.dataset.id; }
    get pickedName() { const k = (this.cs.candidates || []).find((x) => x.id === this.pickedCloser); return k ? k.name : 'Select an approver'; }
    get sendLabel() { const k = (this.cs.candidates || []).find((x) => x.id === this.pickedCloser); return k ? 'Send to ' + k.name : 'Send'; }
    get cantSendCloser() { return this.busy || !this.pickedCloser; }
    handleCloserNote(event) { this.closerNote = event.target.value; }
    async closerStep(fn, failed) {
        try { await this.run(fn, failed, true); } catch (e) { this.error = e.message; }
    }
    handleSendCloser() {
        this.closerStep(async () => sendCloser({ ncId: this.recordId, closerId: this.pickedCloser, note: this.closerNote.trim() || null }), 'It was not sent.')
            .then(() => { if (!this.error) { this.closerNote = ''; this.pickedCloser = undefined; } });
    }
    handleRemindCloser() { this.closerStep(async () => remindCloser({ ncId: this.recordId }), 'The reminder was not sent.'); }
    handleChangeCloser() { this.way = 'send'; this.closerStep(async () => takeBackCloser({ ncId: this.recordId }), 'The closer was not changed.'); }
    handleTakeBack() { this.way = undefined; this.closerStep(async () => takeBackCloser({ ncId: this.recordId }), 'It was not taken back.'); }
    handleAdminReason(event) { this.adminReason = event.target.value; }
    handleShowBack() { this.showBack = true; }
    handleHideBack() { this.showBack = false; }
    handleBackReason(event) { this.backReason = event.target.value; }
    get cantSendBack() { return this.busy || !this.backReason.trim(); }
    handleSendBack() {
        this.closerStep(async () => sendBackCloser({ ncId: this.recordId, reason: this.backReason.trim() }), 'It was not sent back.')
            .then(() => { if (!this.error) { this.backReason = ''; this.showBack = false; } });
    }
    get showClosed() { return this.v.closed; }
    get blockers() {
        return (this.v.openBeforeClose || []).map((b) => {
            const cn = (this.v.containments || []).find((k) => k.id === b.id);
            return { ...b, key: b.id, href: '/lightning/r/' + b.id + '/view', canDo: !!(cn && cn.mine && this.v.mayComplete), statusText: b.status || 'Draft' };
        });
    }
    // CQ completes a disposition only before Implement: the way back is CQ's Reopen Investigation
    get hasDispBlocker() { return this.blockers.some((b) => b.kind === 'Disposition'); }
    get hasBlockers() { return this.blockers.length > 0; }
    get blockerHead() {
        const n = this.blockers.length;
        return n + (n === 1 ? ' record on ' : ' records on ') + this.v.ncName + (n === 1 ? ' is' : ' are') + ' still open. CQ closes the NC only when ' + (n === 1 ? 'it is' : 'they are') + ' done.';
    }
    get resolutionOpts() {
        return [
            { key: 'Effective', title: 'Effective', desc: 'The corrections held. No repeat since they were done.' },
            { key: 'Ineffective', title: 'Ineffective', desc: 'The problem came back, or the fix did not hold.' }
        ].map((o) => ({ ...o, cls: 'rrow' + (this.resolution === o.key ? ' on' : ''), pressed: String(this.resolution === o.key) }));
    }
    handleResolution(event) { this.resolution = event.currentTarget.dataset.key; }
    get isIneffective() { return this.resolution === 'Ineffective'; }
    handleSummary(event) { this.closeSummary = event.target.value; }
    get closeBlocker() {
        if (this.hasBlockers) { return 'Finish the open records first'; }
        if (!this.resolution) { return 'Pick the resolution'; }
        if (!this.closeSummary.trim()) { return 'Write the closing summary'; }
        if (this.isAdminWay && !this.adminReason.trim()) { return 'Say why you are closing it as administrator'; }
        return null;
    }
    get cantClose() { return this.busy || !!this.closeBlocker; }
    get closeActions() { return this._closeActions; }
    get closeFor() { return 'Signs for: ' + this.v.ncName + (this.resolution ? ', closing as ' + this.resolution : ''); }
    get closeLabelMeaning() { return 'confirm the corrections were reviewed and the nonconformance is resolved as stated'; }
    closeSubmit = async ({ comment, password }) => {
        const b = this.closeBlocker;
        if (b) { throw new Error(b + '.'); }
        await this.run(async () => (await closeAsAction({ recordId: this.recordId, resolution: this.resolution, summary: this.closeSummary.trim(),
            comment: comment || null, password: password || null, adminReason: this.isAdminWay ? this.adminReason.trim() : null })).message,
            'The nonconformance was not closed.', true);
    };
    quick(action) {
        const back = encodeURIComponent('/lightning/r/' + this.recordId + '/view');
        window.open('/lightning/action/quick/' + action + '?objectApiName=' + NC_OBJ + '&context=RECORD_DETAIL&recordId=' + this.recordId + '&backgroundContext=' + back, '_blank');
    }
    handleReopenImpl() { this.quick(NC_REOPEN_IMPL); }
    handleReopenInv() { this.quick(NC_REOPEN_INV); }
    handleEscalate() { this.quick(NC_ESCALATE); }
    get hasCapa() { return !!this.v.capaId; }
    get capaHref() { return '/lightning/r/' + this.v.capaId + '/view'; }
    get closedRows() {
        const v = this.v; const c = this.counts;
        const skipped = (v.rows || []).filter((r) => r.status === 'Skipped').length;
        const rows = [
            { key: 'res', k: 'Resolution', v: v.resolution || '—' },
            { key: 'sum', k: 'Closing Summary', v: v.closeComment || '—' },
            { key: 'on', k: 'Closed On', v: this.dateText(v.closedOn) },
            { key: 'cor', k: 'Corrections', v: (c.done - skipped) + ' complete' + (skipped ? ', ' + skipped + ' skipped' : '') }
        ];
        if (c.cnTotal) { rows.push({ key: 'cn', k: 'Containment', v: c.cnDone + ' of ' + c.cnTotal + ' done' }); }
        if (c.dTotal) { rows.push({ key: 'disp', k: 'Disposition', v: c.dDone + ' of ' + c.dTotal + ' done' }); }
        if (v.capaName) { rows.push({ key: 'capa', k: 'CAPA', v: v.capaName }); }
        return rows;
    }
}
