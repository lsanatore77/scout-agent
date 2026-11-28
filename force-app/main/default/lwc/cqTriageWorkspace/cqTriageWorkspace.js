import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import canTriagePerm from '@salesforce/customPermission/CQAI_NC_Triage';
import isAdmin from '@salesforce/userPermission/ModifyAllData';
import getGlance from '@salesforce/apex/CqTriageController.getGlance';
import getAccess from '@salesforce/apex/CqTriageController.getAccess';
import getPhotoVersionId from '@salesforce/apex/CqTriagePhoto.getPhotoVersionId';
import takeOwnership from '@salesforce/apex/CqTriageInbox.takeOwnership';

const F = {
    name: 'compliancequest__SQX_Nonconformance__c.Name',
    title: 'compliancequest__SQX_Nonconformance__c.compliancequest__NC_Title__c',
    part: 'compliancequest__SQX_Nonconformance__c.compliancequest__SQX_Part__r.compliancequest__Part_Number__c',
    lot: 'compliancequest__SQX_Nonconformance__c.compliancequest__Lot_Number__c',
    status: 'compliancequest__SQX_Nonconformance__c.compliancequest__Status__c',
    owner: 'compliancequest__SQX_Nonconformance__c.Owner.Name'
};

/**
 * CQ.AI Triage workspace: reads the nonconformance, then the Triage Assistant draws the page in the shared frame
 * (c-cq-ws-shell): the record header, Triage at a Glance as step 1 and the triage steps.
 *
 * Who gets it (Lou, 28 Nov): administrators always; someone with the CQ.AI NC Triage set when they can edit the NC (they
 * own it, or CQ shared it with them). Everyone else sees the NC's details only (More Details, open). Someone with the
 * set whose NC waits in one of their triage queues gets a line with Take Ownership, which opens the workspace; with the
 * set but someone else's NC, a line saying who triages it. Without the set, no line: triage is not their job.
 */
export default class CqTriageWorkspace extends LightningElement {
    @api recordId;
    mode;                  // 'work' or 'view'
    access;                // CqTriageController.Access, for someone with the set who cannot triage it now
    g;
    hasPhoto = false;
    error;
    taking = false;
    takeError;

    @wire(getRecord, { recordId: '$recordId', optionalFields: Object.values(F) })
    rec;

    connectedCallback() { this.decide(); }

    async decide() {
        if (isAdmin) { this.work(); return; }
        if (!canTriagePerm) { this.mode = 'view'; return; }
        try {
            this.access = await getAccess({ recordId: this.recordId });
            if (this.access.canWork) { this.work(); } else { this.mode = 'view'; }
        } catch (e) {
            this.mode = 'view';
        }
    }
    work() { this.mode = 'work'; this.load(); }

    async load() {
        try { this.g = await getGlance({ recordId: this.recordId }); this.error = undefined; }
        catch (e) { this.error = (e && e.body && e.body.message) || 'Could not read this nonconformance.'; }
        try { this.hasPhoto = !!(await getPhotoVersionId({ recordId: this.recordId })); }
        catch (e) { this.hasPhoto = false; }
    }

    get isWork() { return this.mode === 'work'; }
    get isView() { return this.mode === 'view'; }
    get ready() { return this.isWork && !!this.g; }
    get workError() { return this.isWork ? this.error : undefined; }
    handleChanged() { this.load(); }

    // ---- the details-only view
    val(f) { return this.rec && this.rec.data ? getFieldValue(this.rec.data, f) : null; }
    get viewName() { return this.val(F.name) || (this.access && this.access.name) || 'Nonconformance'; }
    get viewFields() {
        const d = (v) => v || '—';
        return [
            { key: 'title', label: 'Title', value: d(this.val(F.title)) },
            { key: 'part', label: 'Part', value: d(this.val(F.part)) },
            { key: 'lot', label: 'Lot', value: d(this.val(F.lot)) },
            { key: 'status', label: 'Status', value: d(this.val(F.status)) },
            { key: 'owner', label: 'Owner', value: d(this.val(F.owner) || (this.access && this.access.owner)) }
        ];
    }
    get note() {
        const a = this.access;
        if (!a) { return null; }
        if (a.canTake) { return a.name + ' is waiting in ' + a.owner + ' for triage. Take ownership to triage it.'; }
        if (a.inQueue) { return a.name + ' is waiting in ' + a.owner + ' for triage. Only that queue\'s members can take it: ask your administrator to add you.'; }
        return a.name + ' is owned by ' + a.owner + ', so they triage it.';
    }
    get canTake() { return !!(this.access && this.access.canTake); }
    get takeLabel() { return this.taking ? 'Taking…' : 'Take Ownership'; }

    async handleTake() {
        this.taking = true;
        this.takeError = undefined;
        try {
            const t = await takeOwnership({ ncId: this.recordId });
            if (t.ok) { this.access = undefined; this.work(); return; }
            this.takeError = t.message;
            this.access = await getAccess({ recordId: this.recordId });
        } catch (e) {
            this.takeError = (e && e.body && e.body.message) || 'It was not taken.';
        } finally {
            this.taking = false;
        }
    }
}
