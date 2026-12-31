import { LightningElement, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import getScorecardArea from '@salesforce/apex/CqSiteScorecard.getScorecardArea';
import recalculate from '@salesforce/apex/CqSiteScorecard.recalculate';
import setupMeasures from '@salesforce/apex/CqSiteScorecard.setupMeasures';
import setManualTarget from '@salesforce/apex/CqSiteScorecard.setManualTarget';
import setTargetMethod from '@salesforce/apex/CqSiteScorecard.setTargetMethod';
import setDropBestWorst from '@salesforce/apex/CqSiteScorecard.setDropBestWorst';
import setNightly from '@salesforce/apex/CqSiteScorecard.setNightly';
import getMonthPattern from '@salesforce/apex/CqSiteScorecard.getMonthPattern';
import saveMonthPattern from '@salesforce/apex/CqSiteScorecard.saveMonthPattern';
import { MONTHS, average, balance, isBalanced, isValid } from './monthPattern';

/**
 * Site Scorecard (Lou, 21 Dec 2026): one row per manufacturing site, its score for the year, and per measure the latest
 * month's value in its colour with the target under it. Open a site for its monthly trend and how each target was set;
 * a manager can type a target for a site that has no history yet.
 */
const PILL = { Green: 'cq-pill soft pos', Yellow: 'cq-pill soft warn', Red: 'cq-pill soft crit' };
const COURSE = { 'On track': 'cq-pill soft pos', 'At risk': 'cq-pill soft warn', 'Off track': 'cq-pill soft crit' };
const STATUS_NOTE = { Baseline: 'Baseline', Collecting: 'Collecting' };

export default class CqSiteScorecard extends LightningElement {
    card;
    error;
    notice;
    busy = false;
    fromYear = new Date().getFullYear();
    toYear = new Date().getFullYear();
    openSite;
    openMonth;   // the month whose breakdown is open: site key + year + month (Lou, 27 Dec 2026)
    drafts = {};
    area = 'Complaint Management';   // Complaint Management or Nonconformance (Lou, 26 Dec 2026)

    /**
     * Opened from the Quality Home with a site chosen (Lou, 27 Dec 2026): tab state c__site opens that site, and c__area
     * (the area its warning is about, e.g. Nonconformance) shows that area first.
     */
    pendingSite;
    pendingArea;
    @wire(CurrentPageReference)
    pageRef(ref) {
        const st = (ref && ref.state) || {};
        const site = st.c__site, area = st.c__area;
        if (site && (site !== this.openSite || (area && area !== this.area))) {
            this.pendingSite = site;
            this.pendingArea = area;
            if (this.card) { this.openPending(); }
        }
    }

    connectedCallback() { this.load(); }

    /** Opens the chosen site: in the area asked for, else the first area that has it. */
    async openPending() {
        const site = this.pendingSite;
        if (!site || !this.card) { return; }
        const area = this.pendingArea;
        this.pendingSite = undefined;
        this.pendingArea = undefined;
        const has = () => (this.card.sites || []).some((s) => s.key === site);
        if (area && area !== this.area && (this.card.areas || []).includes(area)) {
            this.area = area;
            this.notice = undefined;
            await this.load();
        }
        if (!has()) {
            for (const a of this.card.areas || []) {
                if (a === this.area) { continue; }
                this.area = a;
                // eslint-disable-next-line no-await-in-loop
                await this.load();
                if (has()) { break; }
            }
        }
        if (has()) { this.openSite = site; }
    }

    async load() {
        this.busy = true;
        try {
            let card = await getScorecardArea({ fromYear: this.fromYear, toYear: this.toYear, area: this.area });
            if (card.areas && card.areas.length && !card.areas.includes(this.area)) {   // that area has no measures here: show the first one
                this.area = card.areas[0];
                card = await getScorecardArea({ fromYear: this.fromYear, toYear: this.toYear, area: this.area });
            }
            this.card = card;
            this.error = undefined;
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
        if (this.pendingSite) { this.openPending(); }
    }
    msg(e) { return (e && e.body && e.body.message) || 'Something went wrong.'; }

    /** The To year: targets, manual targets and course correction are for it. */
    get year() { return this.toYear; }
    get isRange() { return this.fromYear !== this.toYear; }
    yearOptions(selected) {
        const y = new Date().getFullYear();
        const out = [];
        for (let v = y; v >= y - 5; v--) { out.push({ value: v, label: String(v), selected: v === selected }); }
        return out;
    }
    get fromYears() { return this.yearOptions(this.fromYear); }
    get toYears() { return this.yearOptions(this.toYear); }
    pickFrom(event) {
        this.fromYear = Number(event.target.value);
        if (this.fromYear > this.toYear) { this.toYear = this.fromYear; }
        this.openSite = undefined; this.notice = undefined; this.load();
    }
    pickTo(event) {
        this.toYear = Number(event.target.value);
        if (this.toYear < this.fromYear) { this.fromYear = this.toYear; }
        this.openSite = undefined; this.notice = undefined; this.load();
    }
    get areaOptions() { return ((this.card && this.card.areas) || []).map((a) => ({ value: a, label: a, selected: a === this.area })); }
    get hasAreas() { return this.areaOptions.length > 1; }
    get areaLabel() { return this.area || 'Every area'; }
    pickArea(event) { this.area = event.target.value; this.openSite = undefined; this.notice = undefined; this.load(); }
    get missingDefaults() { return (this.card && this.card.canManage && this.card.hasMeasures && this.card.missingDefaults) || 0; }
    get hasMissingDefaults() { return this.missingDefaults > 0; }
    get addDefaultsLabel() { return 'Add ' + this.missingDefaults + ' new default measure' + (this.missingDefaults === 1 ? '' : 's'); }
    get rangeLabel() { return this.isRange ? this.fromYear + ' to ' + this.toYear : String(this.toYear); }
    get targetsCaption() { return this.isRange ? 'Targets and course correction for ' + this.toYear : ''; }
    /** After a change: load the card again for the area and range shown (the server's card has every area). */
    // eslint-disable-next-line no-unused-vars
    async show(card) { await this.load(); this.busy = true; }

    get ready() { return !!this.card; }
    get noMeasures() { return this.card && !this.card.hasMeasures; }
    get hasSites() { return this.card && this.card.sites.length > 0; }
    get emptyYear() { return this.card && this.card.hasMeasures && this.card.sites.length === 0; }
    get canManage() { return this.card && this.card.canManage; }
    get measures() { return this.card ? this.card.measures : []; }
    get measureCount() { return this.measures.length || 1; }
    get lastRun() { return this.card && this.card.lastRun; }
    /** Best and worst month left out of the year score (Lou, 27 Dec 2026): a manager's option, for every site. */
    get dropBestWorst() { return !!(this.card && this.card.dropBestWorst); }
    get dropMin() { return 6; }
    get dropChange() { return this.card && this.card.dropChange; }
    async toggleDrop(event) {
        const value = event.target.checked;
        this.busy = true; this.notice = undefined; this.error = undefined;
        try {
            this.card = await setDropBestWorst({ value, fromYear: this.fromYear, toYear: this.toYear, area: this.area });
            this.notice = value ? 'Year scores now leave out each measure\'s best and worst month.' : 'Year scores count every month again.';
        } catch (e) { this.error = this.msg(e); event.target.checked = !value; }
        this.busy = false;
    }

    /** The nightly scoring (Lou, 30 Dec 2026): on or off for the whole org, by a manager. */
    get nightlyOn() { return !!(this.card && this.card.nextNightly); }
    get nightlyTitle() {
        const when = (d) => new Date(d).toLocaleString([], { weekday: 'long', hour: 'numeric', minute: '2-digit' });
        return this.nightlyOn ? 'Scores this year again every night. Next: ' + when(this.card.nextNightly) + '.'
            : 'Scores this year again every night at 1:05 AM your time, as you.';
    }
    async toggleNightly(event) {
        const value = event.target.checked;
        this.busy = true; this.notice = undefined; this.error = undefined;
        try {
            this.card = { ...this.card, nextNightly: await setNightly({ value }) };
            this.notice = value ? 'The scorecard now scores itself every night.' : 'Nightly scoring is off. Use Recalculate to update the scores.';
        } catch (e) { this.error = this.msg(e); event.target.checked = !value; }
        this.busy = false;
    }

    get rows() {
        if (!this.card) { return []; }
        const ms = this.card.measures;
        return this.card.sites.map((s) => {
            const open = this.openSite === s.key;
            return {
                key: s.key,
                siteKey: s.key,
                detailKey: 'detail-' + s.key,
                name: s.name,
                open,
                toggleLabel: (open ? 'Hide ' : 'Show ') + s.name,
                score: s.score === undefined || s.score === null ? '—' : s.score,
                scoreCls: s.color ? PILL[s.color] : 'cq-pill soft neu',
                band: s.band || 'Not scored yet',
                plainLine: s.plainScore !== undefined && s.plainScore !== null && s.plainScore !== s.score ? s.plainScore + ' with every month' : '',
                yearScores: this.isRange ? (s.yearScores || []).map((ys) => ({
                    key: s.key + ys.year,
                    label: ys.year + ':',
                    score: ys.score === undefined || ys.score === null ? '—' : ys.score,
                    cls: ys.color ? PILL[ys.color] : 'cq-pill soft neu'
                })) : [],
                hasYearScores: this.isRange,
                cells: s.cells.map((c, i) => ({
                    ...this.verdictOf(c),
                    key: s.key + c.key,
                    // the latest month's value, named, so "0 NCs" in December is not read as the year (Lou, 27 Dec 2026)
                    latest: c.latest ? (c.latestMonth ? c.latestMonth.split(' ')[0] + ': ' : '') + c.latest : '—',
                    yearTotal: c.yearTotalText || '',
                    cls: c.color ? PILL[c.color] : 'cq-pill soft neu',
                    title: (ms[i] ? ms[i].name : '') + (c.latestMonth ? ', ' + c.latestMonth : '') + (c.band ? ': ' + c.band : ''),
                    target: 'Target ' + c.target,
                    status: STATUS_NOTE[c.status],
                    hasStatus: !!STATUS_NOTE[c.status],
                    isManual: c.method === 'Manual',
                    ready: c.ready,
                    hasCourse: !!c.courseStatus,
                    course: c.courseStatus,
                    courseLabel: 'Year: ' + c.courseStatus,   // the year, beside the month's pill (Lou, 27 Dec 2026)
                    courseCls: COURSE[c.courseStatus] || 'cq-pill soft neu',
                    courseTitle: c.courseNeeded || ''
                })),
                calendar: (s.calendar || []).slice().reverse().map((cy) => ({
                    key: s.key + 'cal' + cy.year,
                    year: cy.year,
                    months: cy.months.map((p) => this.monthCell(s.key + cy.year, p, cy.year))
                })),
                monthDetail: this.monthDetail(s),
                trend: (s.trend || []).map((p) => ({
                    key: s.key + p.label,
                    label: p.label,
                    score: p.score === undefined || p.score === null ? '—' : p.score,
                    cls: (p.color ? PILL[p.color] : 'cq-pill soft neu') + (p.state === 'Future' ? ' future' : ''),
                    monthCls: 'month' + (p.state === 'Future' ? ' future' : ''),
                    title: p.label + ': ' + (p.state === 'Scored' ? 'score ' + p.score
                        : p.state === 'In progress' ? 'score so far ' + p.score + ' (month in progress)'
                        : p.state === 'Future' ? 'not here yet' : 'not scored'),
                    note: p.state === 'In progress' ? 'so far' : ''
                })),
                hasTrend: (s.calendar || []).some((cy) => cy.months.some((p) => p.score !== undefined && p.score !== null)),
                details: s.cells.map((c, i) => ({
                    key: 'd' + s.key + c.key,
                    measureKey: c.key,
                    draftKey: s.key + '|' + c.key,
                    isManual: c.method === 'Manual',
                    autoCls: 'seg' + (c.method !== 'Manual' ? ' on' : ''),
                    manualCls: 'seg' + (c.method === 'Manual' ? ' on' : ''),
                    autoPressed: c.method !== 'Manual' ? 'true' : 'false',
                    manualPressed: c.method === 'Manual' ? 'true' : 'false',
                    manualValue: this.drafts[s.key + '|' + c.key] !== undefined ? this.drafts[s.key + '|' + c.key]
                        : (c.manualValue === undefined || c.manualValue === null ? '' : c.manualValue),
                    unsaved: this.drafts[s.key + '|' + c.key] !== undefined,
                    per: ms[i] && ms[i].isCount ? 'per year' : (ms[i] && ms[i].unit === '%' ? '%' : 'per month'),
                    ready: c.ready,
                    readyText: 'Enough history for an automatic target (' + (c.dataMonths || 0) + ' months).',
                    name: ms[i] ? ms[i].name : c.key,
                    unit: ms[i] && ms[i].unit ? ms[i].unit : '',
                    target: c.target,
                    status: c.status || 'Not set',
                    source: c.source || '—',
                    notes: c.notes || '',
                    score: c.score === undefined || c.score === null ? '—' : c.score + ' / ' + c.weight,
                    hasCourse: !!(c.courseNeeded || c.courseYtd),
                    hasCourseStatus: !!c.courseStatus,
                    course: c.courseStatus,
                    courseCls: COURSE[c.courseStatus] || 'cq-pill soft neu',
                    courseNeeded: c.courseNeeded,
                    courseYtd: c.courseYtd,
                    courseForecast: c.courseForecast,
                    inputLabel: 'Manual target for ' + (ms[i] ? ms[i].name : c.key) + ' at ' + s.name
                }))
            };
        });
    }

    /**
     * One clear verdict per measure (Lou, 27 Dec 2026). The year's course correction when there is one; else this month's
     * result (the month in progress, or the latest), said so; else not judged yet, with the reason. The rest is plain text.
     */
    verdictOf(c) {
        const month = c.latestMonth ? c.latestMonth.split(' ')[0] : '';
        const fromColor = { Green: 'On track', Yellow: 'At risk', Red: 'Off track' };
        let verdict = c.courseStatus;
        let basis = verdict ? 'Year to date' : '';
        // the year's allowance is gone: no month can bring it back (Lou, 27 Dec 2026)
        const missed = c.courseStatus === 'Off track' && c.courseReachable === false;
        if (missed) { verdict = 'Target missed for the year'; basis = 'Year to date'; }
        if (!verdict && c.color && fromColor[c.color]) { verdict = fromColor[c.color]; basis = (month || 'Latest month') + ' only'; }
        let kind = verdict === 'On track' ? 'pos' : verdict === 'At risk' ? 'warn' : (verdict === 'Off track' || missed) ? 'crit' : 'neu';
        if (!verdict) {
            verdict = 'Not judged yet';
            basis = c.status === 'Collecting' ? 'Collecting history' : !c.latest ? 'No data this year' : 'No target yet';
        }
        const icon = { pos: '\u2713 ', warn: '! ', crit: '\u2715 ', neu: '' }[kind];
        const parts = [];
        if (c.latest) { parts.push((month ? month + ': ' : '') + c.latest); }
        if (c.yearTotalText) { parts.push(c.yearTotalText); }
        const note = c.courseStatus ? c.courseNote : '';   // "22 of 5 NCs allowed this year" or "1 NC left this year"
        // over pace but recoverable: what the rest of the year needs
        const need = c.courseStatus === 'Off track' && !missed && c.courseNeeded ? c.courseNeeded : '';
        return {
            verdict, basis, verdictIcon: icon,
            verdictCls: 'verdict ' + (kind === 'neu' ? 'cq-pill soft neu' : 'cq-pill ' + kind),
            facts: parts.join(' \u00b7 '),   // nothing to add when there is no data: the basis line already says so
            hasFacts: parts.length > 0,
            note: note || need, hasNote: !!(note || need)
        };
    }

    /** One month's breakdown: each measure's result and the points it earned (Lou, 27 Dec 2026). */
    partRows(p, prefix) {
        return (p.parts || []).map((t, i) => ({
            key: prefix + 'part' + i,
            name: t.name,
            value: t.value || '—',
            target: t.target || '—',
            // a value but no target yet: not scored; nothing that month: a dash
            points: t.points !== undefined && t.points !== null ? this.num(t.points) + ' / ' + this.num(t.weight)
                : t.value === 'No data' ? '—' : 'not scored (no target yet)',
            cls: t.color ? PILL[t.color] : 'cq-pill soft neu',
            dropped: t.dropped ? t.dropped + ', not in the year score' : ''
        }));
    }
    num(n) { return n === undefined || n === null ? '0' : String(Number(n) % 1 === 0 ? Number(n) : Number(n).toFixed(1)); }

    monthDetail(s) {
        if (!this.openMonth || !this.openMonth.startsWith(s.key)) { return undefined; }
        for (const cy of s.calendar || []) {
            for (const p of cy.months) {
                const key = s.key + cy.year + p.label;
                if (key !== this.openMonth) { continue; }
                const rows = this.partRows(p, key);
                return {
                    title: p.label + ' ' + cy.year + (p.score === undefined || p.score === null ? ': not scored' : ': score ' + p.score + (p.state === 'In progress' ? ' so far' : '')),
                    rows,
                    hasRows: rows.length > 0
                };
            }
        }
        return undefined;
    }

    pickMonth(event) {
        const key = event.currentTarget.dataset.key;
        this.openMonth = this.openMonth === key ? undefined : key;
    }

    monthCell(prefix, p, year) {
        const parts = this.partRows(p, prefix + p.label);
        const lines = parts.map((t) => t.name + ': ' + t.value + ' (' + t.points + (t.dropped ? ', ' + t.dropped : '') + ')');
        return {
            key: prefix + p.label,
            open: this.openMonth === prefix + p.label,
            canOpen: parts.length > 0,
            btnCls: 'mbtn' + (this.openMonth === prefix + p.label ? ' on' : ''),
            moreLabel: this.openMonth === prefix + p.label ? 'Hide' : 'Details',   // Lou, 27 Dec 2026: a visible More Details on each month
            ariaLabel: p.label + ' ' + year + ': show what made the score',
            label: p.label,
            score: p.score === undefined || p.score === null ? '—' : p.score,
            cls: (p.color ? PILL[p.color] : 'cq-pill soft neu') + (p.state === 'Future' ? ' future' : ''),
            monthCls: 'month' + (p.state === 'Future' ? ' future' : ''),
            title: p.label + ': ' + (p.state === 'Scored' ? 'score ' + p.score
                : p.state === 'In progress' ? 'score so far ' + p.score + ' (month in progress)'
                : p.state === 'Future' ? 'not here yet' : 'not scored')
                + (lines.length ? '\n' + lines.join('\n') + '\nClick for the breakdown.' : ''),
            note: p.state === 'In progress' ? 'so far' : ''
        };
    }

    toggle(event) {
        const site = event.currentTarget.dataset.site;
        this.openSite = this.openSite === site ? undefined : site;
    }

    get thisYear() { return new Date().getFullYear(); }
    /** Past years in the From–To range, oldest first. */
    get previousYears() {
        const out = [];
        for (let y = this.fromYear; y <= this.toYear; y++) { if (y < this.thisYear) { out.push(y); } }
        return out;
    }
    get noPreviousYears() { return this.busy || this.previousYears.length === 0; }
    get currentLabel() { return 'Recalculate current year (' + this.thisYear + ')'; }
    get previousWarning() {
        const ys = this.previousYears;
        const list = ys.length === 1 ? String(ys[0]) : ys.slice(0, -1).join(', ') + ' and ' + ys[ys.length - 1];
        return 'This will redo ' + list + ' from today\'s data, then ' + this.thisYear + ' so its automatic targets use the updated history. '
            + 'Scores and targets people have already used may change, and the old values are not kept. Manual targets and imported history are kept.';
    }
    confirmPrevious = false;

    /** Each year is its own server call, to stay inside Salesforce's limits; oldest first, so later automatic targets use it. */
    async recalcYears(years) {
        for (const y of years) {
            // eslint-disable-next-line no-await-in-loop
            await recalculate({ year: y });
        }
        await this.load();
    }

    /** The everyday button: this year only (Lou, 22 Dec 2026). */
    async doRecalcCurrent() {
        this.busy = true; this.notice = undefined; this.error = undefined; this.confirmPrevious = false;
        try {
            await this.recalcYears([this.thisYear]);
            this.notice = 'Targets and scores recalculated for ' + this.thisYear + '.';
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    /** Previous years change scores people may have used, so the page asks first. */
    askPrevious() { this.confirmPrevious = true; this.notice = undefined; }
    cancelPrevious() { this.confirmPrevious = false; }
    async doRecalcPrevious() {
        const ys = this.previousYears;
        this.busy = true; this.notice = undefined; this.error = undefined; this.confirmPrevious = false;
        try {
            await this.recalcYears([...ys, this.thisYear]);
            this.notice = 'Recalculated ' + ys.join(', ') + ' and ' + this.thisYear + '.';
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    /** Nothing calculated yet for the range: work out every year in it. */
    async doCalcRange() {
        const ys = [];
        for (let y = this.fromYear; y <= Math.min(this.toYear, this.thisYear); y++) { ys.push(y); }
        this.busy = true; this.notice = undefined; this.error = undefined;
        try {
            await this.recalcYears(ys);
            this.notice = 'Calculated ' + ys.join(', ') + '.';
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    async doSetup() {
        this.busy = true;
        try {
            const n = await setupMeasures();
            await this.show(await recalculate({ year: this.year }));
            this.notice = n + (n === 1 ? ' measure' : ' measures') + ' added and scored.';
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    // ------------------------------------------------ heavier and lighter months (Lou, 29 Dec 2026)
    pattern;   // the open pop-up: { measureKey, year, values (as typed), typed, setBy, fromYear, error, saving }

    get patternMeasures() { return this.measures.filter((m) => m.canPattern); }
    get showPatternButton() { return this.canManage && this.patternMeasures.length > 0; }
    async openPattern() {
        // next year unless it is still January: this year's scores are already in use
        const year = new Date().getMonth() === 0 ? this.thisYear : this.thisYear + 1;
        await this.loadPattern(this.patternMeasures[0].key, year);
    }
    async loadPattern(measureKey, year) {
        this.busy = true; this.notice = undefined;
        try {
            const v = await getMonthPattern({ measureKey, year });
            this.pattern = { measureKey, year, values: v.percents.map(String), typed: [], setBy: v.setBy, fromYear: v.fromYear, changed: false };
            this.error = undefined;
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    closePattern() { this.pattern = undefined; }
    patternKey(event) { if (event.key === 'Escape') { this.closePattern(); } }
    pickPatternMeasure(event) { this.loadPattern(event.target.value, this.pattern.year); }
    pickPatternYear(event) { this.loadPattern(this.pattern.measureKey, Number(event.target.value)); }
    typePercent(event) {
        const i = Number(event.target.dataset.i);
        const values = this.pattern.values.slice();
        values[i] = event.target.value;
        const typed = this.pattern.typed.includes(i) ? this.pattern.typed : [...this.pattern.typed, i];
        this.pattern = { ...this.pattern, values, typed, changed: true, error: undefined };
    }
    get patternNumbers() { return this.pattern.values.map((v) => (v === '' || v === null || v === undefined ? NaN : Number(v))); }
    balancePattern() {
        const values = balance(this.patternNumbers, new Set(this.pattern.typed)).map(String);
        this.pattern = { ...this.pattern, values, changed: true, error: undefined };
    }
    resetPattern() { this.pattern = { ...this.pattern, values: MONTHS.map(() => '100'), typed: [], changed: true, error: undefined }; }
    get patternView() {
        const p = this.pattern;
        if (!p) { return undefined; }
        const xs = this.patternNumbers;
        const valid = isValid(xs), even = valid && isBalanced(xs);
        const avg = valid ? Math.round(average(xs) * 10) / 10 : null;
        const m = this.patternMeasures.find((x) => x.key === p.measureKey) || {};
        return {
            measures: this.patternMeasures.map((x) => ({ key: x.key, name: x.name, selected: x.key === p.measureKey })),
            years: [this.thisYear, this.thisYear + 1].map((y) => ({ value: y, label: String(y), selected: y === p.year })),
            months: MONTHS.map((label, i) => ({
                key: label, i, label, value: p.values[i],
                cls: 'pmonth' + (xs[i] > 100 ? ' heavy' : xs[i] < 100 ? ' light' : ''),
                hint: xs[i] > 100 ? 'Heavier' : xs[i] < 100 ? 'Lighter' : 'Normal',
                aria: label + ', percent of a normal month'
            })),
            avgText: !valid ? 'Give every month a number from 0 to 500.' : even ? 'Average 100%. The year\'s target stays the same.'
                : 'Average ' + avg + '%. It needs to be 100%.',
            avgCls: 'cq-msg pavg ' + (even ? 'pos' : 'warn'),
            showBalance: valid && !even,
            cannotSave: this.busy || !even || !p.changed,
            thisYearNote: p.year === this.thisYear ? 'Saving scores ' + this.thisYear + ' again, so months already scored may change.' : '',
            setBy: p.setBy ? p.setBy + (p.fromYear !== p.year ? ' for ' + p.fromYear + ', and still used in ' + p.year : '') + '.' : 'Not set yet: every month is a normal month.',
            scope: (m.name || '') + ' at every site, from ' + p.year + ' until you change it.',
            error: p.error
        };
    }
    async savePattern() {
        const p = this.pattern;
        const name = (this.patternMeasures.find((x) => x.key === p.measureKey) || {}).name;
        this.busy = true;
        try {
            await saveMonthPattern({ measureKey: p.measureKey, year: p.year, percents: JSON.stringify(this.patternNumbers) });
            this.pattern = undefined;
            await this.load();
            this.notice = 'Heavier and lighter months saved for ' + name + ', from ' + p.year + '.';
        } catch (e) { this.pattern = { ...p, error: this.msg(e) }; }
        this.busy = false;
    }

    draft(event) { this.drafts = { ...this.drafts, [event.target.dataset.key]: event.target.value }; }
    saveOnEnter(event) { if (event.key === 'Enter') { event.preventDefault(); this.saveTarget(event); } }
    async chooseMethod(event) {
        const { site, measure, method } = event.currentTarget.dataset;
        this.busy = true; this.notice = undefined;
        try {
            await this.show(await setTargetMethod({ measureKey: measure, site, year: this.year, method }));
            this.notice = method === 'Manual' ? 'Manual target chosen. Type the target and save.' : 'Automatic target chosen and scored.';
            this.error = undefined;
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    async saveTarget(event) {
        const { site, measure } = event.currentTarget.dataset;
        let raw = this.drafts[site + '|' + measure];
        if (raw === undefined) {   // nothing typed: keep the target already there
            const sr = this.card.sites.find((x) => x.key === site);
            const cell = sr && sr.cells.find((x) => x.key === measure);
            raw = cell && cell.manualValue !== undefined && cell.manualValue !== null ? String(cell.manualValue) : '';
        }
        const value = raw === undefined || raw === '' ? null : Number(raw);
        if (value !== null && Number.isNaN(value)) { this.error = 'Type a number for the target.'; return; }
        this.busy = true; this.notice = undefined;
        try {
            await this.show(await setManualTarget({ measureKey: measure, site, year: this.year, value }));
            const rest = { ...this.drafts };
            delete rest[site + '|' + measure];
            this.drafts = rest;
            this.notice = value === null ? 'Manual target cleared.' : 'Manual target saved and scored.';
            this.error = undefined;
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
}
