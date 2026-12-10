import { api, wire } from 'lwc';
import LightningModal from 'lightning/modal';
import { getRecord, getFieldValue } from 'lightning/uiRecordApi';
import ACCOUNT_NAME from '@salesforce/schema/Account.Name';
import loadOptions from '@salesforce/apex/CqComplaintReport.options';
import contacts from '@salesforce/apex/CqComplaintReport.contacts';
import duplicates from '@salesforce/apex/CqComplaintReport.duplicates';
import fillIn from '@salesforce/apex/CqComplaintReport.fillIn';
import create from '@salesforce/apex/CqComplaintReport.create';
import addToExisting from '@salesforce/apex/CqComplaintReport.addToExisting';
import suggestDescription from '@salesforce/apex/CqNcReport.suggestDescription';
import attachFile from '@salesforce/apex/CqNcReport.attachFile';
import mentions from '@salesforce/apex/CqNcReport.mentions';

const LOT_LIKE = /\b[A-Za-z0-9]{1,12}(?:-[A-Za-z0-9]{1,12}){1,4}\b/;
const MAX_FILE_BYTES = 3 * 1024 * 1024;
const MENTION = /(^|\s)@([^\s@]{1,40})$/;
const ANSWERS = ['Yes', 'No', 'Unknown'];

function iso(d) {
    if (!d) { return ''; }
    if (typeof d === 'string') { return d.slice(0, 10); }
    const p = (n) => String(n).padStart(2, '0');
    return d.getFullYear() + '-' + p(d.getMonth() + 1) + '-' + p(d.getDate());
}

/**
 * Report a Complaint: the two-step popup behind the + on the Complaints card on Quality Home (Lou, 7 Dec 2026; mockup
 * "Create a Complaint Mockup"), built like Report a Nonconformance (c-cq-nc-report-modal).
 * Step 1: what happened (@ for a lot or part, files, a possible duplicate with Merge or Create).
 * Step 2: the duplicate again, CQ.AI's suggested description (Use This / Keep Mine), the fields CQ.AI filled in (one list,
 * one Edit), and the up-front questions from the setup list Complaint Question. Nothing is saved before Create (or Merge).
 * It closes with { recordId } when the person asks to open a complaint, which the opener navigates to.
 */
export default class CqComplaintReportModal extends LightningModal {
    @api options;
    step = 1;
    text = '';
    files = [];
    fileNote;

    opts = { questions: [], actions: [], countries: [] };
    answers = {};          // question key → Yes, No or Unknown

    dups = [];
    dupFromStep2 = false;
    dupDismissed = false;
    dupTimer;
    lastDupText;

    reading = false;
    fill;
    wording;
    useWording = false;
    choseWording = false;
    editing = false;
    v = {};
    pickerStarted = false;

    mentionItems = [];
    mentionActive = 0;
    mentionStart = -1;
    mentionEnd = -1;
    mentionTimer;
    mentionSeq = 0;
    picks = {};
    caretAfter;
    mentionPos = { left: 0, top: 0 };

    accountContacts = [];
    pickedAccountName;

    focused = false;
    saving = false;
    error;
    result;
    get recUrl() { return this.result ? '/' + this.result.id : '#'; }

    connectedCallback() {
        loadOptions().then((o) => { this.opts = o || this.opts; }).catch(() => { /* the screen still works; Create checks again */ });
    }

    // the account's contacts for the Contact box, and the name of an account picked in Edit
    @wire(contacts, { accountId: '$accountIdForWire' })
    wiredContacts({ data }) { this.accountContacts = data || []; }
    @wire(getRecord, { recordId: '$pickedAccountId', fields: [ACCOUNT_NAME] })
    wiredAccount({ data }) { if (data) { this.pickedAccountName = getFieldValue(data, ACCOUNT_NAME); } }
    get accountIdForWire() { return this.v && this.v.accountId ? this.v.accountId : undefined; }
    get pickedAccountId() { return this.v && this.v.accountId && this.v.accountName == null ? this.v.accountId : undefined; }

    // ------------------------------------------------------------ open and close

    handleClose() {
        clearTimeout(this.dupTimer);
        this.close();
    }
    reset() {
        this.focused = false;
        this.step = 1; this.text = ''; this.files = []; this.fileNote = undefined;
        this.dups = []; this.dupFromStep2 = false; this.dupDismissed = false; this.lastDupText = undefined;
        this.reading = false; this.fill = undefined; this.wording = undefined; this.useWording = false; this.choseWording = false;
        this.editing = false; this.v = {}; this.pickerStarted = false; this.answers = {};
        this.closeMentions(); this.picks = {};
        this.saving = false; this.error = undefined; this.result = undefined;
    }

    renderedCallback() {
        if (this.caretAfter != null) {
            const box = this.template.querySelector('textarea[data-id="desc"]');
            if (box) { box.value = this.text; box.focus(); box.setSelectionRange(this.caretAfter, this.caretAfter); }
            this.caretAfter = undefined;
        }
        if (this.step === 1 && !this.focused) {
            const box = this.template.querySelector('textarea[data-id="desc"]');
            if (box) { box.focus(); this.focused = true; }
        }
        if (this.isStep2 && !this.reading && this.showPartPicker && !this.pickerStarted) {
            const picker = this.template.querySelector('c-cq-part-picker');
            if (picker) {
                this.pickerStarted = true;
                if (this.fill && this.fill.partTerm) { picker.startSearch(this.fill.partTerm); }
            }
        }
    }

    // ------------------------------------------------------------ step 1

    get isStep1() { return this.step === 1; }
    get isStep2() { return this.step === 2; }
    get isDone() { return this.step === 'done'; }
    get isMerged() { return this.step === 'merged'; }
    get stepText() { return this.isStep1 ? 'Step 1 of 2' : this.isStep2 ? 'Step 2 of 2' : ''; }
    get createLabel() { return this.saving ? 'Creating…' : 'Create Complaint'; }
    get cantNext() { return !this.text || !this.text.trim(); }

    handleText(event) {
        this.text = event.target.value;
        this.findMention(event.target);
        this.dupDismissed = false;
        clearTimeout(this.dupTimer);
        if (!LOT_LIKE.test(this.text)) { this.dups = []; return; }
        const t = this.text;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.dupTimer = setTimeout(() => { this.checkDups(t, null, false); }, 500);
    }
    handleCaret(event) { this.findMention(event.target); }

    findMention(box) {
        clearTimeout(this.mentionTimer);
        const caret = box.selectionStart == null ? this.text.length : box.selectionStart;
        const m = MENTION.exec(this.text.slice(0, caret));
        if (!m) { this.closeMentions(); return; }
        const term = m[2];
        this.mentionStart = caret - term.length - 1;
        this.mentionEnd = caret;
        this.placeMentions(box);
        const seq = ++this.mentionSeq;
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.mentionTimer = setTimeout(async () => {
            try {
                const r = await mentions({ term });
                if (seq !== this.mentionSeq) { return; }
                this.mentionItems = r || [];
                this.mentionActive = 0;
            } catch (e) {
                this.mentionItems = [];
            }
        }, 250);
    }
    placeMentions(box) {
        const mirror = this.template.querySelector('.mirror');
        if (!mirror || !box) { return; }
        try {
            const cs = window.getComputedStyle(box);
            ['fontFamily', 'fontSize', 'fontWeight', 'fontStyle', 'letterSpacing', 'lineHeight', 'textTransform', 'wordSpacing',
                'paddingTop', 'paddingRight', 'paddingBottom', 'paddingLeft', 'borderTopWidth', 'borderRightWidth',
                'borderBottomWidth', 'borderLeftWidth', 'boxSizing', 'tabSize'].forEach((p) => { mirror.style[p] = cs[p]; });
            mirror.style.width = box.offsetWidth + 'px';
            mirror.textContent = '';
            mirror.appendChild(document.createTextNode(this.text.slice(0, this.mentionStart)));
            const mark = document.createElement('span');
            mark.textContent = '@';
            mirror.appendChild(mark);
            const lineH = parseFloat(cs.lineHeight) || parseFloat(cs.fontSize) * 1.4;
            const listW = Math.min(17 * parseFloat(window.getComputedStyle(document.documentElement).fontSize || 16), box.offsetWidth);
            const left = Math.max(0, Math.min(box.offsetLeft + box.clientLeft + mark.offsetLeft, box.offsetLeft + box.offsetWidth - listW));
            const lineTop = Math.max(0, box.clientTop + mark.offsetTop - box.scrollTop);
            const body = this.template.querySelector('.body');
            const boxR = box.getBoundingClientRect();
            const bodyR = body ? body.getBoundingClientRect() : boxR;
            const below = bodyR.bottom - (boxR.top + lineTop + lineH + 2);
            const above = (boxR.top + lineTop - 2) - bodyR.top;
            const WANT = 200;
            if (below >= WANT || below >= above) {
                this.mentionPos = { left, top: box.offsetTop + lineTop + lineH + 2, maxH: Math.max(below, 72) };
            } else {
                this.mentionPos = { left, bottom: box.offsetHeight - lineTop + 2, maxH: Math.max(above, 72) };
            }
        } catch (e) {
            this.mentionPos = { left: 0, top: box.offsetTop + box.offsetHeight };
        }
    }
    get mentionStyle() {
        const p = this.mentionPos;
        return 'left: ' + p.left + 'px;' + (p.bottom != null ? ' bottom: ' + p.bottom + 'px;' : ' top: ' + p.top + 'px;')
            + (p.maxH ? ' max-height: ' + Math.round(p.maxH) + 'px;' : '');
    }
    closeMentions() {
        clearTimeout(this.mentionTimer);
        this.mentionSeq++;
        this.mentionItems = [];
        this.mentionActive = 0;
        this.mentionStart = -1;
    }
    get mentionOpen() { return this.isStep1 && this.mentionStart >= 0 && this.mentionItems.length > 0; }
    get mentionExpanded() { return String(this.mentionOpen); }
    get mentionActiveId() { return this.mentionOpen ? 'mention-' + this.mentionActive : ''; }
    get mentionGroups() {
        const items = this.mentionItems.map((m, i) => ({
            ...m, key: m.kind + '-' + m.label + '-' + i, index: i, optId: 'mention-' + i,
            cls: 'opt' + (i === this.mentionActive ? ' on' : ''), selected: String(i === this.mentionActive)
        }));
        return [
            { key: 'lot', label: 'Lots', items: items.filter((x) => x.kind === 'lot') },
            { key: 'part', label: 'Parts', items: items.filter((x) => x.kind === 'part') }
        ].filter((g) => g.items.length);
    }
    handleTextKey(event) {
        if (!this.mentionOpen) { return; }
        const n = this.mentionItems.length;
        if (event.key === 'ArrowDown') { event.preventDefault(); this.mentionActive = (this.mentionActive + 1) % n; }
        else if (event.key === 'ArrowUp') { event.preventDefault(); this.mentionActive = (this.mentionActive - 1 + n) % n; }
        else if (event.key === 'Enter' || event.key === 'Tab') { event.preventDefault(); this.pickMention(this.mentionActive); }
        else if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); this.closeMentions(); }
    }
    handleTextBlur() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        setTimeout(() => { this.closeMentions(); }, 150);
    }
    handleMentionDown(event) { event.preventDefault(); }
    handleMentionClick(event) { this.pickMention(parseInt(event.currentTarget.dataset.index, 10)); }
    pickMention(i) {
        const m = this.mentionItems[i];
        if (!m || this.mentionStart < 0) { return; }
        const words = m.kind === 'lot' ? 'lot ' + m.label : m.label;
        const before = this.text.slice(0, this.mentionStart);
        const after = this.text.slice(this.mentionEnd);
        const glue = after.startsWith(' ') ? '' : ' ';
        this.text = before + words + glue + after;
        this.caretAfter = before.length + words.length + glue.length;
        if (m.kind === 'lot') {
            this.picks = { ...this.picks, lot: { lot: m.label, partId: m.partId, partNumber: m.partNumber, partName: m.partName } };
        } else {
            this.picks = { ...this.picks, part: { partId: m.partId, partNumber: m.partNumber, partName: m.partName } };
        }
        this.closeMentions();
        if (m.kind === 'lot') { this.dupDismissed = false; this.checkDups(this.text, m.label, false); }
    }
    livePicks() {
        const t = (this.text || '').toUpperCase();
        const lot = this.picks.lot && t.includes(this.picks.lot.lot.toUpperCase()) ? this.picks.lot : null;
        const part = this.picks.part && this.picks.part.partNumber && t.includes(this.picks.part.partNumber.toUpperCase()) ? this.picks.part : null;
        return { lot, part };
    }

    async checkDups(t, lot, fromStep2) {
        if (!fromStep2 && t === this.lastDupText) { return; }
        this.lastDupText = t;
        try {
            const r = await duplicates({ text: t, lot });
            if (fromStep2) {
                if (!this.dups.length && r && r.length) { this.dups = r; this.dupFromStep2 = true; }
            } else if (t === this.text) {
                this.dups = r || [];
            }
        } catch (e) {
            // the check is a help, never a blocker
        }
    }

    get dup() { return !this.dupDismissed && this.dups.length ? this.dups[0] : null; }
    get dupLine() {
        const d = this.dup;
        if (!d) { return ''; }
        const bits = [];
        if (d.title) { bits.push(d.title); }
        if (d.account) { bits.push(d.account); }
        if (d.lot) { bits.push('Lot ' + d.lot); }
        return bits.length ? ' · ' + bits.join(' · ') : '';
    }
    get dupMore() { return this.dups.length > 1 ? 'and ' + (this.dups.length - 1) + ' more on this lot' : ''; }
    get showDupStep1() { return this.isStep1 && !!this.dup; }
    get showDupStep2() { return this.isStep2 && !this.reading && !!this.dup; }
    handleDupOpen(event) {
        event.preventDefault();
        const d = this.dup;
        if (d) { this.close({ recordId: d.id }); }
    }
    handleDupCreate() { this.dupDismissed = true; }

    handleAddFiles() { const i = this.template.querySelector('input[data-id="files"]'); if (i) { i.click(); } }
    handleFiles(event) {
        const picked = Array.from(event.target.files || []);
        event.target.value = '';
        picked.forEach((f) => {
            if (f.size > MAX_FILE_BYTES) { this.fileNote = f.name + ' is over 3 MB. Add it on the complaint after it is created.'; return; }
            const reader = new FileReader();
            reader.onload = () => {
                const s = String(reader.result || '');
                this.files = [...this.files, { key: f.name + '-' + Date.now() + '-' + Math.random(), name: f.name, size: f.size, base64: s.substring(s.indexOf(',') + 1) }];
            };
            reader.readAsDataURL(f);
        });
    }
    handleRemoveFile(event) {
        const k = event.currentTarget.dataset.key;
        this.files = this.files.filter((f) => f.key !== k);
    }
    get hasFiles() { return this.files.length > 0; }

    async handleNext() {
        if (this.cantNext) { return; }
        clearTimeout(this.dupTimer);
        this.step = 2;
        this.error = undefined;
        if (this.fill && this.fill.text === this.text) { return; }
        this.reading = true;
        this.editing = false; this.pickerStarted = false; this.choseWording = false; this.useWording = false;
        const t = this.text;
        const [f, w] = await Promise.all([
            fillIn({ text: t }).catch((e) => { this.error = this.msg(e); return null; }),
            suggestDescription({ text: t }).catch(() => null)
        ]);
        if (t !== this.text) { return; }
        const today = iso(new Date());
        this.fill = f ? { ...f, text: t } : { text: t };
        this.wording = w && w.trim() !== t.trim() ? w : undefined;
        const fl = this.fill;
        this.v = {
            title: fl.title || '',
            part: fl.partId ? { id: fl.partId, partNumber: fl.partNumber, name: fl.partName } : null,
            lot: fl.lot || '',
            quantity: fl.quantity == null ? '' : String(fl.quantity),
            accountId: fl.accountId || null, accountName: fl.accountName || null,
            contactId: fl.contactId || '', contactName: fl.contactName || null,
            occurrence: iso(fl.occurrence) || today, aware: iso(fl.aware) || today, reported: iso(fl.reported) || today,
            action: fl.action || '', country: fl.country || ''
        };
        const pk = this.livePicks();
        if (pk.lot) {
            this.v.lot = pk.lot.lot;
            if (pk.lot.partId) { this.v.part = { id: pk.lot.partId, partNumber: pk.lot.partNumber, name: pk.lot.partName }; }
        }
        if (pk.part) { this.v.part = { id: pk.part.partId, partNumber: pk.part.partNumber, name: pk.part.partName }; }
        this.v = { ...this.v };
        this.reading = false;
        if (!this.dups.length && this.fill.lot) { this.checkDups('', this.fill.lot, true); }
    }

    // ------------------------------------------------------------ step 2

    get showWording() { return !!this.wording; }
    get wordingState() { return this.choseWording ? (this.useWording ? 'Using CQ.AI\'s wording.' : 'Keeping your words.') : ''; }
    handleUseWording() { this.useWording = true; this.choseWording = true; }
    handleKeepMine() { this.useWording = false; this.choseWording = true; }
    get useCls() { return 'cq-btn-ai' + (this.choseWording && this.useWording ? ' on' : ''); }
    get keepCls() { return 'cq-btn-outline' + (this.choseWording && !this.useWording ? ' on' : ''); }
    get usePressed() { return String(this.choseWording && this.useWording); }
    get keepPressed() { return String(this.choseWording && !this.useWording); }

    get filledCount() {
        const f = this.fill || {};
        return [f.title, f.partId, f.lot, f.quantity, f.accountId, f.contactId, f.action, f.country]
            .filter((x) => x !== undefined && x !== null && x !== '').length;
    }
    get filledHead() {
        const n = this.filledCount;
        return n ? '✦ CQ.AI Filled In ' + n + (n === 1 ? ' Field' : ' Fields') : '✦ CQ.AI Could Not Fill In Any Fields';
    }
    get partLabel() { const p = this.v.part; return p ? (p.partNumber || p.name) : ''; }
    get showPartPicker() { return !this.v.part; }
    get partId() { return this.v.part ? this.v.part.id : null; }
    get lotText() { return this.v.lot || 'Not found'; }
    get lotNone() { return this.v.lot ? '' : 'none'; }
    get qtyText() { return this.v.quantity || 'Not found'; }
    get qtyNone() { return this.v.quantity ? '' : 'none'; }
    get titleText() { return this.v.title || 'Not found'; }
    get titleNone() { return this.v.title ? 'span' : 'span none'; }
    get accountLabel() { return this.v.accountName || this.pickedAccountName || ''; }
    get accountText() {
        if (this.v.accountId) { return this.accountLabel || 'Picked'; }
        return this.fill && this.fill.customerTerm ? 'Not found: ' + this.fill.customerTerm : 'Not found';
    }
    get accountNone() { return this.v.accountId ? 'span2' : 'span2 none'; }
    get contactText() {
        const c = this.accountContacts.find((x) => x.value === this.v.contactId);
        return c ? c.label : (this.v.contactId && this.v.contactName ? this.v.contactName : 'Not found');
    }
    get contactNone() { return this.v.contactId ? 'span2' : 'span2 none'; }
    get actionText() { const o = (this.opts.actions || []).find((x) => x.value === this.v.action); return o ? o.label : 'Not found'; }
    get actionNone() { return this.v.action ? 'span2' : 'span2 none'; }
    get countryText() { const o = (this.opts.countries || []).find((x) => x.value === this.v.country); return o ? o.label : 'Not found, pick one in Edit'; }
    get countryNone() { return this.v.country ? 'span2' : 'span2 none'; }
    get noAccount() { return !this.v.accountId; }
    get contactPrompt() { return this.v.accountId ? 'Choose…' : 'Pick the account first'; }
    get contactOptions() { return this.accountContacts.map((o) => ({ ...o, selected: o.value === this.v.contactId })); }
    get actionOptions() { return (this.opts.actions || []).map((o) => ({ ...o, selected: o.value === this.v.action })); }
    get countryOptions() { return (this.opts.countries || []).map((o) => ({ ...o, selected: o.value === this.v.country })); }
    get todayIso() { return iso(new Date()); }
    get editLabel() { return this.editing ? 'Done' : 'Edit'; }

    handleEdit() { this.editing = !this.editing; }
    handleField(event) {
        const k = event.target.dataset.field;
        this.v = { ...this.v, [k]: event.target.value };
    }
    handleAccount(event) {
        const id = event.detail ? event.detail.recordId : null;
        // a new account clears the contact (CQ needs the contact to belong to the account)
        this.pickedAccountName = undefined;
        this.v = { ...this.v, accountId: id || null, accountName: null, contactId: '', contactName: null };
    }
    handlePart(event) {
        const d = event.detail || {};
        this.v = { ...this.v, part: d.recordId ? { id: d.recordId, partNumber: d.partNumber, name: d.name } : null };
    }
    handleClearPart() { this.v = { ...this.v, part: null }; this.pickerStarted = true; }

    // the questions
    get hasQuestions() { return (this.opts.questions || []).length > 0; }
    get questionRows() {
        return (this.opts.questions || []).map((q, i) => ({
            ...q, n: i + 1,
            opts: ANSWERS.map((a) => ({ value: a, checked: String(this.answers[q.key] === a), cls: 'qbtn' + (this.answers[q.key] === a ? ' on' : '') }))
        }));
    }
    handleAnswer(event) {
        const { key, value } = event.currentTarget.dataset;
        this.answers = { ...this.answers, [key]: value };
    }
    get unanswered() { return (this.opts.questions || []).filter((q) => !this.answers[q.key]).length; }
    get answerHint() {
        const n = this.unanswered;
        return n ? 'Answer all ' + (this.opts.questions || []).length + ' to create (' + n + ' left). Saved on the complaint\'s Reportability Questions list.'
            : 'Saved on the complaint\'s Reportability Questions list.';
    }

    get cantCreate() { return this.reading || this.saving || this.unanswered > 0 || !this.v.country; }

    handleBack() { this.step = 1; this.error = undefined; }

    datesProblem() {
        const t = this.todayIso;
        const { occurrence: o, aware: a, reported: r } = this.v;
        if (!o || !a || !r) { return 'Fill in all three dates.'; }
        if (o > t || a > t || r > t) { return 'The dates cannot be in the future.'; }
        if (a < o) { return 'The Aware Date cannot be before the Occurrence Date.'; }
        if (r < a) { return 'The Report Date cannot be before the Aware Date.'; }
        return null;
    }

    async handleCreate() {
        if (this.saving) { return; }
        const bad = this.datesProblem();
        if (bad) { this.error = bad; this.editing = true; return; }
        this.saving = true; this.error = undefined;
        const q = parseInt(this.v.quantity, 10);
        const report = {
            description: this.useWording && this.wording ? this.wording : this.text,
            asReported: this.text,
            usedSuggestion: !!(this.useWording && this.wording),
            title: this.v.title, partId: this.v.part ? this.v.part.id : null, lot: this.v.lot,
            quantity: Number.isNaN(q) || q <= 0 ? null : q,
            accountId: this.v.accountId || null, contactId: this.v.contactId || null,
            occurrence: this.v.occurrence, aware: this.v.aware, reported: this.v.reported,
            action: this.v.action || null, country: this.v.country,
            answers: (this.opts.questions || []).map((x) => ({ key: x.key, text: x.text, order: x.order, answer: this.answers[x.key] }))
        };
        try {
            const r = await create({ reportJson: JSON.stringify(report) });
            const warnings = [...(r.warnings || []), ...(await this.uploadFiles(r.id))];
            this.result = { ...r, warnings };
            this.step = 'done';
        } catch (e) {
            this.error = this.msg(e);
        } finally {
            this.saving = false;
        }
    }

    async handleMerge() {
        const d = this.dup;
        if (!d || this.saving) { return; }
        this.saving = true; this.error = undefined;
        try {
            const r = await addToExisting({ complaintId: d.id, text: this.text });
            const warnings = [...(r.warnings || []), ...(await this.uploadFiles(r.id))];
            this.result = { ...r, warnings };
            this.step = 'merged';
        } catch (e) {
            this.error = this.msg(e);
        } finally {
            this.saving = false;
        }
    }

    async uploadFiles(recordId) {
        const notes = [];
        for (const f of this.files) {
            try { await attachFile({ recordId, fileName: f.name, base64: f.base64 }); } catch (e) { notes.push(this.msg(e)); }
        }
        return notes;
    }

    // ------------------------------------------------------------ done

    /** Where the new complaint went (Lou, 7 Dec 2026): Create sends it to Triage, where a complaint queue takes it from the Inbox. */
    get doneText() {
        const r = this.result;
        if (!r) { return ''; }
        const where = r.stage === 'Triage'
            ? 'It is in Triage: the complaint queue takes it from the Inbox, under Waiting for Triage.'
            : 'It is saved in ' + (r.stage || 'Draft') + '.';
        return (r.title ? r.title + '. ' : '') + where + ' Its answers are on the Reportability Questions list.';
    }
    get hasWarnings() { return this.result && this.result.warnings && this.result.warnings.length > 0; }
    get warningsText() { return this.hasWarnings ? this.result.warnings.join(' ') : ''; }
    handleAnother() { this.reset(); }
    handleOpenRec(event) {
        if (event) { event.preventDefault(); }
        if (this.result) { this.close({ recordId: this.result.id }); } else { this.handleClose(); }
    }

    msg(e) {
        return (e && e.body && e.body.message) || (e && e.message) || 'Something went wrong.';
    }
}
