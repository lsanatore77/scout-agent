# Page Guide

One section per page: what it is for, its steps, the code behind it, what it reads and writes in CQ, and the rules it
enforces. Component and class names are exact; `docs/CODE_MAP.md` has every Apex call each component makes.

Conventions in this guide:

- **Activity code** means the value put in CQ's `compliancequest__Activity_Code__c` in the same update, which is how CQ
  knows which of its own actions is running.
- **Signed** means the page shows `c-cq-sign-seat` and the server calls `CqEsign.sign` before acting, **when CQ's
  e-signature policy for that object and action asks for it**. With no policy row the action runs unsigned.
- **Who may act** is always checked again on the server. An administrator (Modify All Data) passes every check.

Contents: [Quality Home](#quality-home) · [Inbox](#inbox) · [Report a Nonconformance](#report-a-nonconformance) ·
[Report a Complaint](#report-a-complaint) · [Report a Problem](#report-a-problem-intake) ·
[Event Review](#event-review) · [NC Triage](#nonconformance-triage) · [Disposition](#disposition) ·
[Investigation](#investigation) · [Implement and Corrections](#implement-and-corrections) ·
[NC Close](#nonconformance-close) · [Complaint Workspace](#complaint-workspace) ·
[Product History Review](#product-history-review) · [Controlled Documents](#controlled-documents) ·
[Field Action Review](#field-action-review) · [Field Action](#field-action) · [Audits](#audits) ·
[Lot Record](#lot-record) · [Demo Guide](#demo-guide) · [Shared Parts](#shared-parts)

---

## Quality Home

**Purpose.** The landing page of the Quality Management app: one card per process with what is waiting on the person,
and a place to approve, sign off and verify without leaving the page. Everything on it drives to the Inbox, not to
Salesforce list views.

**Where.** Tab `Quality_Home`, component `cqQmHome`.

**What it shows.**

- Cards: Nonconformances, Complaints, Controlled Documents, Field Actions, Audits, Audit Programs, Binders. Each card shows
  one number (what is waiting on the person), with overdue and "reported by me" under it. Open Inbox goes to the first
  Inbox view with something in it. A + on a card opens its create pop-up (Report a Nonconformance, Report a Complaint,
  Create an Audit, Create an Audit Program).
- Needs You: the person's records that are overdue, then due soon, then (for a triager) the records waiting longest for
  triage.
- Tabs:
  - **Waiting for Your Approval**: CQ approval steps assigned or delegated to the person, from any object. Approve and
    Reject are signed, then act on CQ's approval step.
  - **Triage Sign-off**: complaints the person owns in Triage whose triage work is done; Finish Triage in place.
  - **Verify Complaint**: one row per complete, unverified step on the person's complaints in Verification; Review opens
    the record, Send Back asks for a reason, Verify is signed.

**Code.** `cqQmHome`, `CqQmHome`, `CqApprovals`, `CqTriageSignoff`, `CqVerifyInbox`, `CqComplaintSteps`
(verify, sendBack), `CqDocInbox.counts`, `CqAuditHome`, `CqAuditProgramHome`, `CqBinders`, `CqMyWork`.

**CQ objects.** NC, Complaint, Complaint Task, Complaint Record Activity, Controlled Document, Audit, Audit Program,
Binder, `cqext__CQAPR_Approval__c` / `cqext__CQAPR_Approval_Step__c`.

**Rules.**

- Only objects with a signature log (`CqApprovals.SIGNABLE`) can be approved in place; others show Review.
- Verify and Send Back: the complaint's owner or an administrator.

## Inbox

**Purpose.** One list for every process, in place of a list view per object.

**Where.** Tab `Triage_Inbox`, component `cqTriageInbox`.

**Views** (`VIEWS` in `cqTriageInbox.js`): Waiting for Triage, Waiting for Verification, My Records, Assigned to You,
To Close, Reported by You, Waiting for Your Approval, Waiting for Your Review, All Quality Records (`CqRecordFinder`).
A Process row (All, Nonconformance, Complaints, Documents, Field Actions) filters every view. Columns sort (`cqSort`). A person can pin a view; the
pin is saved in `CQ_AI_Workspace_Settings__c.Inbox_Pinned_View__c` and checked against `VIEWS`.

**Actions.** Take Ownership (one record at a time; the person stays on the Inbox; if someone took it first the
answer says who), Reassign (owner to another queue member who can own the record), Verify (opens the complaint).

**Code.** `cqTriageInbox`, `CqTriageInbox` (NC and complaint queues), `CqVerifyInbox`, `CqMyWork`, `CqDocInbox`,
`CqRecordFinder`, `CqWsSettings`.

**Rules.**

- Only queue members with CQ's Can Own permission take a record.
- There is no release back to the queue.
- Administrators see every queue.

## Report a Nonconformance

**Purpose.** Anyone raises an NC in two steps, without intake.

**Where.** Utility bar and tab `Report_a_Nonconformance`, components `cqNcReport` (launcher), `cqNcReportModal`.
`cqNcNewOverride` (Aura) can replace CQ's New button.

**Steps.**

1. What happened, with a duplicate check while typing: lot numbers in the text are matched against lots on open NCs.
   No AI.
2. CQ.AI fills the record with CQ's Entity Extraction prompt and our field definitions (title, part, lot, quantity,
   failure, where found, type). CQ's Paraphraser suggests a clearer description.

Nothing is saved before Create. Create inserts the NC (plus impacted part and lot) and sends it straight to Triage and
its queue (`CqNcAutoTriage`). Merge adds the report to the existing NC as a feed post and a task for its owner.

**Code.** `CqNcReport`, `CqNcAutoTriage` (trigger `CqNcAutoTriage`), `CqNcLots`.

## Report a Complaint

**Purpose.** The complaint version of Report a Nonconformance, from the + on the Complaints card.

**Steps.**

1. What happened, with @ to pick a lot or part, files, and a possible duplicate (Merge or Create).
2. The duplicate again, CQ.AI's suggested description (Use This / Keep Mine), the fields CQ.AI filled in, and the
   up-front questions (custom metadata `Complaint_Question__mdt`: anyone hurt, malfunction, could cause harm). Answers
   are saved as `Complaint_Question_Answer__c`.

**Code.** `cqComplaintReportModal`, `CqComplaintReport`, `CqNcReport.mentions` and `suggestDescription`.

## Report a Problem (intake)

**Purpose.** The reporter's front door, mobile first: tell the story (typed or spoken), and CQ.AI asks only for what is
missing.

**Where.** Tab `Report_a_Problem`, components `cqEventIntake`, `cqIntakeConversation`, `cqEventIntakeChat`.

**What it saves.**

- Full Report makes a `Quality_Event__c` (Waiting for Review) with one `Event_Answer__c` per question.
- A problem found at a customer becomes a Case (Origin Mobile Intake) routed by the org's Case assignment rules.
- Quick Log makes an NC for an approved `Quick_Log_Category__c` and closes it at once.

**Code.** `CqEventIntake`, `CqIntakeChat` (conversation), `CqEventExtract` (entity extraction), `CqEventLotLink`,
`CqEventParts`, `CqEventLots`. Questions come from `Event_Question__c` (data, set per company). Read-aloud clips:
`docs/audio_readaloud_spec.md`.

**Rules.**

- Safety and injury are always asked.
- An answer listed in a question's Urgent When marks the event Urgent.

## Event Review

**Purpose.** The reviewer turns a submitted event into the right record.

**Where.** Record page `CQ_Quality_Event_Record_Page`, component `cqEventReviewPanel`, Apex `CqEventReview`.

**Status.** Read only. It shows the problem, CQ.AI's suggestion, open records on the same part, and similar events. The
decision actions (Create NC / Complaint, Add to open record, Not a quality issue) are not built.

## Nonconformance Triage

**Purpose.** Guided triage of an NC.

**Where.** Component `cqTriageWorkspace` with `cqTriageAssistant` and `cqTriageGlance`, on the NC record page (the page
itself is org-only).

**Steps.** Triage at a Glance, Containment, Impact, Risk, Next Steps, then Complete Triage.

**What it does.**

- CQ.AI suggests a risk, Investigate or Log Only, and whether a Field Action Review is needed.
- It flags a possible duplicate on the same lot and a repeat on the same part.
- Next Steps suggests whether a disposition and an investigation are needed, the due dates and the approval matrix.
- Complete Triage saves our triage and runs CQ's own Completing Triage.

**Code.** `CqTriageAssistant`, `CqTriageController`, `CqTriageDecide`, `CqTriageNext`, `CqTriageRisk`, `CqTriageImpact`,
`CqTriageRepeat`, `CqTriageContainment`, `CqTriagePhoto`, `CqTriageDraft`, `CqTriageLinks`.

**CQ writes.** NC fields we add (`Triage_Risk__c`, `Triage_Path__c`, `Triage_By__c`, `Triage_On__c`, `Triage_Notes__c`,
`Triage_Draft__c`, `Field_Action_Review__c`), containments (`containment_complete`), and CQ's move out of triage.

**Rules.**

- Choosing differently from a CQ.AI suggestion needs a reason; nothing is saved without it.
- The suggestion, the choice and the reason go to `NC_Audit__c` (`CqNcAudit`, written by `CqNcAuditJob`).
- Custom permission `CQAI_NC_Triage`.

## Disposition

**Purpose.** Decide what is done with each impacted lot.

**Where.** `cqDispositionWorkspace` (opened from `cqNcWorkspaces`). Apex `CqDispositionWorkspace`.

**Steps.**

1. Disposition at a Glance: CQ.AI's suggested disposition type and why, what triage decided, past dispositions on the
   part.
2. Dispose by Lot: Use As Is, Rework, Hold and so on, with split quantities.

**CQ writes.** NC Disposition records. The lot's draft disposition from triage is reused for the first row; splits are
new rows. Complete is signed (`completedisposition`, logged in CQ's NC Record Activity by `CqNcSignable`). CQ then
updates the disposed quantity and completes the NC's disposition. Any quantity left over gets a new draft.

**Rules.**

- Custom permission `CQAI_Can_Disposition`.
- Disposition approval is not handled here: an NC that needs it is left to CQ.

## Investigation

**Purpose.** Find the cause and decide what to fix, on an NC investigation or a complaint investigation.

**Where.** `cqInvestigationWorkspace` with `cqInvestigationCause`. Apex `CqInvestigationWorkspace`.

**Steps.** Investigation at a Glance, What Changed, Check History, Find the Cause, Actions, Conclusion.

**What it uses.**

- What Changed shows changes CQ holds, plus changes added by hand (`Investigation_Change__c`).
- Find the Cause tests hypotheses (`Investigation_Hypothesis__c`) against evidence (`Investigation_Evidence__c`) and
  records what was ruled out (`Investigation_Not_Relevant__c`). A confirmed hypothesis is saved as a CQ root cause.

**CQ writes.**

- Root causes and action plans on the investigation. On an NC the workspace adds corrections only; corrective and
  preventive actions go to a CAPA.
- Completing an NC investigation is signed (`submitinvestigation`).
- Completing a complaint investigation completes the investigation and the complaint's Investigation task in one
  request, with no approval.
- CQ does not fill Completed By on complaint investigations, so the page reads who completed it from the complaint task.

**Rules.**

- Custom permission `CQAI_Can_Investigate`.
- A complaint investigation is worked by its owner or an administrator.

## Implement and Corrections

**Purpose.** The NC owner follows every correction; each assignee completes their own.

**Where.** `cqImplementWorkspace` (owner), `cqCorrectionWorkspace` (assignee, on the CQ Action). Apex
`CqImplementWorkspace`, `CqCorrectionWorkspace`.

**Owner actions.**

- Send Reminder (CQ's own task notification).
- Reassign.
- Verify (`implementation_verify`, comment in Verified Comments).
- Send Back (opens CQ's Reopen).

**Assignee actions.**

- Complete (`implementation_complete`, signed).
- Skip (`implementation_skip`, signed, with a reason).
- Request Extension (opens CQ's own action, since extensions go through CQ's approval).

The procedure to follow is shown when a current controlled document is linked or named (for example SOP-PTCA-060).

**Rules.**

- Custom permissions `CQAI_NC_Implement`, `CQAI_NC_Complete_Corrections`, `CQAI_NC_Verify`. They share one class, so
  `CqAccess` keeps them apart.

## Nonconformance Close

**Purpose.** Close a verified NC, by someone who did not work on it.

**Where.** Inside `cqImplementWorkspace` when the NC is in Verification. Apex `CqCloseFlow`, `CqCloser`.

**How.** The owner either closes it ("I'll Close It", when the owner is an approver) or sends it to an approver. The
approver signs CQ's Close (`close`) with Resolution Effective or Ineffective and a closing summary, or sends it back
with a reason.

**Rules.**

- The approver list is everyone with the Approver role (`CQAI_NC_Close`), minus anyone who worked on the NC (assigned,
  completed or verified a correction or containment, investigated, dispositioned). The NC owner is the one exception.
- The check runs again at close.

## Complaint Workspace

**Purpose.** One page for a complaint from triage to close.

**Where.** Record page `CQAI_Complaint_Workspace_Page`, component `cqComplaintWorkspace` with `cqComplaintTriage`,
`cqComplaintSteps`, `cqDecisionTree`, `cqSignSeat`.

### While CQ has the complaint in Triage (`CqComplaintTriage`)

1. **Review**: what was reported, the up-front answers, what CQ still needs, possible duplicates. CQ's Submit hands
   the complaint to its queue, so the coordinator first takes it.
2. **Decide**: what the record is and its type (`CqComplaintDecide`), a first reportability call
   (`Triage_Reportability__c`), and Field Action Review. The choice saves when the person clicks out of the reason box;
   there is no Save button. Choosing differently from CQ.AI needs a reason, kept in `Complaint_Audit__c`.
3. **Assign and Finish**: one row per CQ complaint step, each given to a person or queue, then Finish Triage (CQ's
   `takeownershipandinitiate`, signed). CQ moves the complaint to In Progress, makes the finisher the owner and opens
   the steps.

### After triage

- **Overview** (`CqComplaintSteps.load`): every CQ step with who has it, status and due date, and "N of M CQ Steps
  Complete". The owner opens any step or reassigns one that is not complete.
- **FDA decision tree** (`CqDecisionTree`): CQ's decision tree questions, two or three to a row, with CQ.AI suggested
  answers.
  - Saving follows CQ's own Run Decision Tree flow: Question Responses, then CQ's helper
    `cqext.CQUI_Run_DecisionTree_Helper`, then the Decision Tree marked Answers Saved.
  - When the answers make it reportable, CQ creates the regulatory report itself.
  - Finishing is signed (`rundecisiontree`).
  - Nothing about FDA is coded: the questions, branching and outcomes are CQ's setup.
- **Respond to Customer** (`CqComplaintClose`): a reply drafted by rule from the complaint and its investigation,
  including What We Found in plain words (confirmed, not confirmed, cause names), edited by the person and emailed to
  the complaint's contact. Or No Reply Needed, with a reason.
- **Verification** (`CqComplaintSteps.verify` / `sendBack`): the same table, every row Complete. The owner verifies
  each step or sends it back.
  - Verify is our own action `verifystep`, signed when CQ's policy asks. A `verifystep` row in the complaint's Record
    Activity, with Comment `Step <Id>`, is the verification. CQ locks complete steps, so nothing is written on the step.
  - Send Back runs CQ's Redo (`compliancequest.SQX_Complaint_Task_Redo`) and writes a `sendbackstep` row with the
    reason.
  - The newest row for a step wins.
- **Close** (`CqComplaintClose`): checklist, closing summary and Conclusion Code (CQ requires one). Then close now
  (`close`, signed) or send to an approver who closes it or sends it back.

**Rules.**

- Only the owner or an administrator verifies, sends back and closes.
- The PHR is completed on its own page, not here.

## Product History Review

**Purpose.** The PHR page: relevant records, checklist, summary, report, then a signed Complete Review.

**Where.** `askCqWorkspace` (the Scout / PHR workspace) with `phrQmsRecordsPanel`, `phrChecklist`, `phrLead*`,
`associatedItemsReport`, and `cqPhrComplete` under Reports.

**Steps.** Relevant Records, Checklist, PHR Summary, Reports, Complete the Review (shown while the PHR is not Completed).

**CQ writes.**

- Complete Review sets the PHR to Completed with Completed By and Completed On, with activity code `completephr` in the
  same update (CQ's rule `Prevent_Modification_of_Fields` refuses it otherwise).
- It is signed when CQ's policy asks, and logged in the complaint's Record Activity by `CqComplaintSignable`. The
  signature and the status change are one request.
- CQ closes the complaint's PHR step when the PHR completes.

**Code.** `CqPhrComplete`, `PhrQms*`, `PhrLead*`, `PhrChecklistAction`, `ComplaintLeadRanking`,
`AssociatedItemsReportAction`, `PhrLeadReportController` (PDF, page `PhrLeadReportPDF`, template static resource
`PHR_Report_Default_Template`, setting `PHR_Report_Setting__mdt`). Agent: `PHR_Agent` (not in the repo); its
output renders through the Lightning types in `lightningTypes/`. More: `docs/README_scout_agent_2026-10.md`.

**Rules.**

- The checklist must be done and the summary written before Complete Review.

## Controlled Documents

**Purpose.** Start, create, revise, review, approve and release controlled documents.

**Where.** Tab `Document_Start` (`cqDocStart`), `cqDocNew`, `cqDocReview`, `cqDocRelease`, `cqDocCompare`,
`cqDocTemplate`, `cqDocMatrix`, `cqDocList`, `cqBinders` / `cqBinderFolder`, `cqFileViewer`.

**Steps.**

- **New** (`CqDocNew`): the file comes first. A Word file is read in Apex, a PDF by Google Vision. Title, description,
  category and number are suggested the way the Controlled Document Agent does it (`DocPdf*` classes, outside this
  package). Create makes a Draft with the file. Nothing here releases, approves or signs.
- **Revise** (`CqDocRevise`): the same screen filled from a Current document, with the number locked and the next
  revision. Revise makes a new record with a copy of the file, because CQ's own revise save does nothing in dev.
  Compare shows the two files side by side.
- **Review and Approve** (`CqDocReview`): What Changed, Content, Who Is Affected (training), Approve (signed, through
  `CqApprovals.act`), Release. Send for Approval creates CQ's Document Release Approval with approvers from the matrix.
  A matrix can be built on the spot (`CqDocMatrix`); the author cannot approve.
- **Release** (`CqDocRelease`): after approval the document is Pre-Release. The author picks the date. A later date
  waits, released by the daily scheduled job, because CQ's own release run did not release documents in dev.
- **Binders** (`CqBinders`): CQ's binders and their folders on Quality Home, read from CQ's JSON filters.

**Audit.** `Document_Audit__c` (`CqDocAudit`), comments `CqDocComment__c`.

## Field Action Review

**Purpose.** Decide whether an NC or complaint needs a field action, by committee.

**Where.** `cqFieldActionReviewWs` / `cqFieldActionReview` on `Field_Action_Review__c`.

**Steps.**

1. Review at a Glance: records on the same part and lot, signals, records by month.
2. Reviewer Assessment: a checklist (`Field_Action_Checklist*`), and CQ.AI scores the risk out of 100.
3. Recommendation: start a new Field Action or join an open one.
4. Committee Approval: a CQ Approval with one step per member, built by functional role (CQ Job Functions named
   "Field Action Committee - ..."). Each member signs approve or send back.

**Code.** `CqFieldActionReview`, `CqFarChecklist`, `CqFarSuggestions`, `CqFarCommittee`, `CqFarEsigPolicies`,
`CqFarSignable`. Audit: `Field_Action_Review_Audit__c`. Signature log: `Field_Action_Review_Record_Activity__c`.

## Field Action

**Purpose.** Run a recall or correction from scope to closure.

**Where.** `cqFieldActionWorkspace` / `cqFieldActionManager` on `Field_Action__c`, app `Field_Actions`.

**Steps.**

1. Field Action at a Glance.
2. Scope: lots from the batch records. Full scope includes later lots.
3. Strategy: action type and depth, what to tell customers, holds on stock and components.
4. Notifications: the letter.
5. Regulatory Report.
6. Recovery and Effectiveness: units returned, destroyed and corrected per lot; customers from Lot Shipments;
   recall tasks.
7. Closure: signed by the recall coordinator (`close`).

**Code.** `CqFieldActionScope`, `CqFieldActionStrategy`, `CqFieldActionDepth`, `CqFieldActionNotify`,
`CqFieldActionRecovery`, `CqFieldActionTasks`, `CqFieldActionClose`, `CqFieldActionProgress`, `CqFieldActionNumbers` (+
job). Objects `Field_Action_*`, `Lot_*`.

**Rules.**

- Field Action Settings > Demo Mode lets units, customers and tasks not block closing. Closing in Demo Mode is marked
  as such in the signature and the audit trail.
- A signed field action cannot be deleted (`CqFieldActionKeepSigned`).

## Audits

**Purpose.** Create an audit or an audit program from Quality Home.

**Where.** `cqAuditCreateModal`, `cqAuditProgramCreateModal`. Apex `CqAuditCreate`, `CqAuditProgramCreate`, `CqAuditHome`,
`CqAuditProgramHome`.

**What it saves.**

- An audit picks a program (or none), Internal or Supplier, and the checklists, each with its auditor
  (`Audit_Checklist_Assignment__c`). It is saved with CQ's Copy Checklist set, so only the picked checklists are used.
- A program has checklists (Audit Program Scope rows, each with an optional auditor, `Assigned_Auditor__c`) and its
  approvers (steps 1 to 5, or an Audit Program approval matrix). It is saved in Draft.

## Lot Record

**Purpose.** Everything about one CQ lot on one screen.

**Where.** `Lot_Record_Page`, component `cqLotRecord`, Apex `CqLotRecord`, `CqLotStatus`, `CqLotStock`.

**What it shows.**

- The lot's fields and how it was made (CQ's batch record, read live).
- Component lots, and where a component lot was used.
- Quality records against this exact lot. Guesses are shown as CQ.AI suggestions.
- On hand and locations.

Release status is kept by the lot triggers (holds, NCs and dispositions can make it stricter, never looser).

## Demo Guide

**Purpose.** For people who demo CQ: each use case names its record by number and opens it at the right step, with a
warning when the record has moved on.

**Where.** Tab `CQ_Demo_Guide`, component `cqDemoGuide`, Apex `CqDemoGuide`.

**Status.** Proof of concept; the use cases are listed in the page itself.

## Shared Parts

| Part | Job |
|---|---|
| `cqWsShell` | The frame every workspace uses: header, step rail (left or top), Ask CQ.AI panel |
| `cqWsTabs`, `cqWsSource`, `cqWsProblem`, `cqWsDraft`, `cqWsSuggestion`, `cqWsChoice` | Workspace building blocks: tabs, source facts, the problem, an editable draft, a CQ.AI suggestion, a choice with reason |
| `cqAiWhy` | "Why CQ.AI suggests this" |
| `cqSignSeat` + `cqEsign` | The signature seat and the policy cache (8 hours per object and action) |
| `cqStyles` | Design tokens and themes (`CqWsSettings` picks the theme) |
| `cqSort`, `cqMoreDetails`, `cqFileViewer`, `cqPartPicker`, `cqLotPicker`, `cqRecordFinder` | Sorting, details, file viewer, pickers, search |
| `cqAuditTrail` + `CqAuditTrail` | The audit trail tab on each record: CQ.AI suggestions, decisions, reasons, signatures |
| `cqAccessSetup` | Access Setup tab: scoping CQ.AI by site, department, division and so on. A demo screen: nothing on it is saved |
| `askCqPopover`, `AskCq*`, `AskClaude*` | Ask CQ.AI (Agentforce Agent API) and Ask Claude (demo orgs) |
