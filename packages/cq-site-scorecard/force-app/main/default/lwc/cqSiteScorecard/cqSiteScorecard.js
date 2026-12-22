import { LightningElement } from 'lwc';
import getScorecard from '@salesforce/apex/CqSiteScorecard.getScorecard';
import recalculate from '@salesforce/apex/CqSiteScorecard.recalculate';
import setupMeasures from '@salesforce/apex/CqSiteScorecard.setupMeasures';
import setManualTarget from '@salesforce/apex/CqSiteScorecard.setManualTarget';
import setTargetMethod from '@salesforce/apex/CqSiteScorecard.setTargetMethod';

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
    year = new Date().getFullYear();
    openSite;
    drafts = {};

    connectedCallback() { this.load(); }

    async load() {
        this.busy = true;
        try {
            this.card = await getScorecard({ year: this.year });
            this.error = undefined;
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    msg(e) { return (e && e.body && e.body.message) || 'Something went wrong.'; }

    get years() {
        const y = new Date().getFullYear();
        return [y, y - 1, y - 2].map((v) => ({ value: v, label: String(v), selected: v === this.year }));
    }
    pickYear(event) { this.year = Number(event.target.value); this.openSite = undefined; this.load(); }

    get ready() { return !!this.card; }
    get noMeasures() { return this.card && !this.card.hasMeasures; }
    get hasSites() { return this.card && this.card.sites.length > 0; }
    get emptyYear() { return this.card && this.card.hasMeasures && this.card.sites.length === 0; }
    get canManage() { return this.card && this.card.canManage; }
    get measures() { return this.card ? this.card.measures : []; }
    get lastRun() { return this.card && this.card.lastRun; }

    get rows() {
        if (!this.card) { return []; }
        const ms = this.card.measures;
        return this.card.sites.map((s) => {
            const open = this.openSite === s.name;
            return {
                key: s.name,
                detailKey: 'detail-' + s.name,
                name: s.name,
                open,
                toggleLabel: (open ? 'Hide ' : 'Show ') + s.name,
                score: s.score === undefined || s.score === null ? '—' : s.score,
                scoreCls: s.color ? PILL[s.color] : 'cq-pill soft neu',
                band: s.band || 'Not scored yet',
                cells: s.cells.map((c, i) => ({
                    key: s.name + c.key,
                    latest: c.latest || '—',
                    cls: c.color ? PILL[c.color] : 'cq-pill soft neu',
                    title: (ms[i] ? ms[i].name : '') + (c.latestMonth ? ', ' + c.latestMonth : '') + (c.band ? ': ' + c.band : ''),
                    target: 'Target ' + c.target,
                    status: STATUS_NOTE[c.status],
                    hasStatus: !!STATUS_NOTE[c.status],
                    isManual: c.method === 'Manual',
                    ready: c.ready,
                    hasCourse: !!c.courseStatus,
                    course: c.courseStatus,
                    courseCls: COURSE[c.courseStatus] || 'cq-pill soft neu',
                    courseTitle: c.courseNeeded || ''
                })),
                trend: (s.trend || []).map((p) => ({
                    key: s.name + p.label,
                    label: p.label,
                    score: p.score === undefined || p.score === null ? '—' : p.score,
                    cls: (p.color ? PILL[p.color] : 'cq-pill soft neu') + (p.state === 'Future' ? ' future' : ''),
                    monthCls: 'month' + (p.state === 'Future' ? ' future' : ''),
                    title: p.label + ': ' + (p.state === 'Scored' ? 'score ' + p.score
                        : p.state === 'In progress' ? 'score so far ' + p.score + ' (month in progress)'
                        : p.state === 'Future' ? 'not here yet' : 'not scored'),
                    note: p.state === 'In progress' ? 'so far' : ''
                })),
                hasTrend: s.trend && s.trend.some((p) => p.score !== undefined && p.score !== null),
                details: s.cells.map((c, i) => ({
                    key: 'd' + s.name + c.key,
                    measureKey: c.key,
                    draftKey: s.name + '|' + c.key,
                    isManual: c.method === 'Manual',
                    autoCls: 'seg' + (c.method !== 'Manual' ? ' on' : ''),
                    manualCls: 'seg' + (c.method === 'Manual' ? ' on' : ''),
                    autoPressed: c.method !== 'Manual' ? 'true' : 'false',
                    manualPressed: c.method === 'Manual' ? 'true' : 'false',
                    manualValue: this.drafts[s.name + '|' + c.key] !== undefined ? this.drafts[s.name + '|' + c.key]
                        : (c.manualValue === undefined || c.manualValue === null ? '' : c.manualValue),
                    unsaved: this.drafts[s.name + '|' + c.key] !== undefined,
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

    toggle(event) {
        const site = event.currentTarget.dataset.site;
        this.openSite = this.openSite === site ? undefined : site;
    }

    async doRecalc() {
        this.busy = true; this.notice = undefined;
        try { this.card = await recalculate({ year: this.year }); this.notice = 'Targets and scores recalculated.'; }
        catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    async doSetup() {
        this.busy = true;
        try {
            const n = await setupMeasures();
            this.card = await recalculate({ year: this.year });
            this.notice = n + ' complaint measures added and scored.';
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    draft(event) { this.drafts = { ...this.drafts, [event.target.dataset.key]: event.target.value }; }
    saveOnEnter(event) { if (event.key === 'Enter') { event.preventDefault(); this.saveTarget(event); } }
    async chooseMethod(event) {
        const { site, measure, method } = event.currentTarget.dataset;
        this.busy = true; this.notice = undefined;
        try {
            this.card = await setTargetMethod({ measureKey: measure, site, year: this.year, method });
            this.notice = method === 'Manual' ? 'Manual target chosen. Type the target and save.' : 'Automatic target chosen and scored.';
            this.error = undefined;
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
    async saveTarget(event) {
        const { site, measure } = event.currentTarget.dataset;
        let raw = this.drafts[site + '|' + measure];
        if (raw === undefined) {   // nothing typed: keep the target already there
            const sr = this.card.sites.find((x) => x.name === site);
            const cell = sr && sr.cells.find((x) => x.key === measure);
            raw = cell && cell.manualValue !== undefined && cell.manualValue !== null ? String(cell.manualValue) : '';
        }
        const value = raw === undefined || raw === '' ? null : Number(raw);
        if (value !== null && Number.isNaN(value)) { this.error = 'Type a number for the target.'; return; }
        this.busy = true; this.notice = undefined;
        try {
            this.card = await setManualTarget({ measureKey: measure, site, year: this.year, value });
            const rest = { ...this.drafts };
            delete rest[site + '|' + measure];
            this.drafts = rest;
            this.notice = value === null ? 'Manual target cleared.' : 'Manual target saved and scored.';
            this.error = undefined;
        } catch (e) { this.error = this.msg(e); }
        this.busy = false;
    }
}
