# Backlog (parked, not forgotten)

Things agreed to come back to. Newest at the top of each section.

## Ideas

### CQ.AI fills in the record, the person confirms (24 Nov 2026, Lou)
AI in quality so far sits beside the form; the bigger step is CQ.AI drafting records from evidence that already exists,
with the person reviewing, correcting and signing. Rules: every AI-filled value shows as a suggestion until confirmed,
the source evidence is kept and linked to each value, the audit trail records who confirmed or changed what, signatures stay human.

**First pilot (chosen): CoC documents filling in lot records.** Claude reads a certificate of conformance, fills the lot's
fields and points to where each value came from; the person confirms. Ties in with the CoC data cleanup below.
Builds on the Google Vision text extraction CQ already uses on PDFs (Lou, 24 Nov). Not in this repo or the dev org yet:
find out where it runs, whether it returns text with positions on the page, and where the text is stored.
Salesforce options (checked 24 Nov): **Data 360 Document AI** (OCR + LLM to fields from a JSON schema, confidence per field;
needs Data 360 credits, an LLM enabled, and Agentforce switched on, which clashes with "leave Agentforce alone");
**Intelligent Document Reader** (Amazon Textract OCR per page, needs an add-on licence; text only, the field mapping is ours).
Either way the new work is the same: map text to the lot's fields and show each value for a person to confirm.
Dev org check (24 Nov, read only, nothing changed): Agentforce, Data Cloud (Starter) with its default data space, and
Einstein generative AI are all on. Document AI is not offered anywhere (Setup search, Data Cloud Feature Manager, App
Launcher), and Digital Wallet opens "Page doesn't exist", so the org shows no credit balance. Intelligent Document Reader
is not provisioned. Agentforce is fine to use (Lou, 24 Nov). Next: ask Salesforce what turns Document AI on for this org
(likely a Data 360 edition with credits beyond Starter). **Decision (Lou, 24 Nov): Lou is requesting Document AI; until it
arrives the pilot uses Google Vision.** Keep the reader behind one step so Document AI can replace it later without changing the screens.
Other candidates: customer response emails filling Field Action cases; supplier replies; failure and severity coding;
regulatory report drafts from a complaint and its investigation.

### Claude for Manufacturing plugin (Nov 2026)
Anthropic's plugin for plant teams (17 skills; quality skill covers a failed inspection to a corrective action report; no
QMS connectors). Early version, aimed at manufacturers. Later: compare its full skill list with CQ.AI, and consider a CQ connector.

### Field Action Review: record fields, and our own approval matrix (24 Nov 2026, Lou)
- **Record fields.** The review's progress lives in the workspace and a draft field; a standard record page shows "In Review"
  and little else. Write each step's values to real fields as the step is completed, add Review Step (picklist), Started On,
  Submitted On, Days Open and Overdue, rename status Closed to Withdrawn, and put a Path on the record page. Then check the
  other workspaces (Triage, Investigation, Disposition, Field Action) for the same gap. Lou: needed for analytics and reports.
- **Approval matrix.** Neither CQ's Approval Matrix (no Field Action record type) nor CQ's approval engine (no CQAPR Approval
  Setup record for Field_Action_Review__c) knows the object; our code builds the CQ Approval from the coordinator's picks among
  the "Field Action Committee - " job functions. Lou: we need our own approval matrix for now.
  Checked 24 Nov (read only): the CQAPR Approval Setup custom metadata shows a **New** button in Setup, so the org can add its
  own setup record. Plan: our own matrix object (seats per step, chosen by risk level, recall class or emergency) plus a CQAPR
  Approval Setup record for Field_Action_Review__c whose steps flow reads it, so CQ's engine handles submit, emails, locking and
  field updates. Waits on Lou's signature review.

## Work queue

- **Still open (Lou, 28 Nov, NC-000199 as Test Chicago): after Complete Triage the page has to be refreshed before the Investigation workspace shows.** CQ makes the investigation (and the disposition) a few seconds after the NC moves to Disposition / Investigate, so the record page still has the old stage and no investigation when triage finishes. Fix idea: after Complete Triage, wait for CQ (poll the NC stage and investigation for a few seconds), then refresh the record page (getRecordNotifyChange / RefreshEvent) so the workspace switches by itself; show "Setting up the investigation…" while waiting.
- **Report a Nonconformance: Supplier type without a supplier (Lou, 28 Nov):** CQ.AI set Type to Supplier from "Supplier records show…" in the description, and CQ refused the save at the end ("Supplier is required"); the screen has no Supplier field. Proposed: show a Supplier field when the type is Supplier, check it before Create, and pick Supplier only when the text says the defect came from a supplier. Waiting on Lou.
- **BUILT 29 Nov (card 5A and the Inbox views).** **Quality Home, Reported by You arrow (Lou, 28 Nov, as Test Dallas):** opens the standard Salesforce Nonconformance list (Recent), not one of ours (cqQmHome go('reported')). The Triage Inbox has no Reported view. Same card: Dallas has an open disposition on NC-000199 but the card says "Reported by You 0 open" and has no line for work assigned to him (CqQmHome counts owned NCs only). Proposed: an "Assigned to You" line (dispositions, corrections, containments, investigations he has) and a Reported view in the Inbox for the arrow. Mockup first.
- **Implement header, found 28 Nov (Lou, NC-000199):** (1) Root Cause shows the root cause's Description, which held the procedure name ("PTCA Catheter Final Assembly (PD-PTCA-1000 Rev 001)"); show the code and category first ("Inadequate in-process inspection · Method"), the Description only when there is no code. (2) As admin the Owner reads "Test Chicago (you)": the "(you)" comes from isOwner, which lets admins stand in; label it only for the real owner. (3) No Change Owner: our header replaced the standard one, so an admin had to use the list view's Change Owner. Add Change Owner for the NC owner and admins.
- **BUILT 29 Nov (Ready to Close in Needs You, To Close in the Inbox).** **Quality Home, Ready to close (Lou, 28 Nov):** an NC in Verification is not in Needs You, so the Approver is not told it is ready to close. Fold into the Assigned to You mockup.
- **BUILT 29 Nov (Assignee in every workspace header).** **Show who has the work, not only the owner (Lou, 28 Nov, NC-000199):** the NC page shows the Owner only; the dispositioner (assignee on the open dispositions) and, once the picker exists, the investigator are not visible. Idea: in the NC header next to Owner, "Disposition: Test Dallas" / "Investigation: …", from the open records' assignees, and the same line in the Disposition workspace for someone who is not the dispositioner. Mockup first.
- **BUILT 29 Nov (approved, analysts only).** **Investigator picker in triage (mockup shown 28 Nov, waiting on Lou's approval):** CQ makes the investigation owned by the NC owner and it has no assignee field, so the owner is the investigator today. Test first whether CQ lets a non-owner complete the investigation.

- **Close made safe (28 Nov, code review T1-02):** Close and Complete Containment now undo everything, the signature included, when CQ does not close or complete the record, and say so ("CQ kept it Complete, so nothing was saved and no signature was recorded"). The real close fix still waits on CN-00026 and NC-000072.
- **Access Setup demo screen, built 28 Nov (cqAccessSetup, tab Access_Setup in Quality Management, set CQ.AI Admin assigned to Lou Admin for the tab):** the five tabs from the board (Scope, Objects, Sites, People, New Records & CQ.AI), clickable, saves nothing, a Demo banner says so; admins only. Data is a dev snapshot (28 Nov). Page-local CSS: tabs, option cards, toggles, chips (CSS on hold). Next: Job Functions demo screen, then wiring after discussion.
- **Permission sets built 28 Nov (deployed to dev, assigned to nobody):** 8 custom permissions (CQAI_NC_Triage, _Implement, _Complete_Corrections, _Verify, _Close, CQAI_Find_Records, CQAI_Ask_CQ, CQAI_All_Divisions); 12 new sets (CQAI_Base, _Quality_Home, _Report_a_Problem, _Find_Records, _Inbox, _Ask_CQ, _NC_Triage, _NC_Implement, _NC_Complete_Corrections, _NC_Verify, _NC_Close, _All_Divisions); CQAI_Can_Disposition and CQAI_Can_Investigate relabeled "CQ.AI NC Disposition" / "CQ.AI NC Investigate" and filled out. Groups: CQ.AI Quality Base (Base, Quality Home, Report a Problem, Find Records, Inbox, Ask CQ; approvals live in Quality Home) and CQ.AI Nonconformance (the 7 NC sets). Field Actions stay separate. Old CQAI_Quality left in place (assigned to Lou Admin): retiring it is Lou's call. Ask CQ set does not include the Ask_CQ External Credential principal access: an admin adds that. Next: step 4, server-side checks of each custom permission in Apex, then LWCs use them, then the 5 sharing tests with the Dallas/Chicago users.
- **Step checks built 28 Nov (CqAccess):** one shared check, CqAccess.has / require: an administrator (Modify All Data on the profile) passes, anyone else needs the step's custom permission. CqImplementWorkspace: close needs NC Close, verify NC Verify, reassign and reminders NC Implement, completing a containment NC Complete Corrections; CqCorrectionWorkspace complete and skip need NC Complete Corrections. getView returns the flags (canClose, canVerify, mayImplement, mayComplete) and both screens hide what the person cannot do; the assignee without the set sees why. isOwner's admin check now uses CqAccess.isAdmin. Triage, Find Records and Ask CQ need no check: their classes are in only their own set. Disposition and Investigate custom permissions are still unchecked (their classes are their own too). Tests: CqAccessTest (the org refuses User inserts in Apex, so non-admin cases switch off the admin bypass); the assigned-set case is for the Dallas/Chicago users.
- **Triage workspace by permission, 28 Nov (Lou):** admins always get it; someone with CQ.AI NC Triage gets it when they can edit the NC (owner, or CQ shared it); everyone else sees the NC header and More Details only. With the set and the NC in one of their queues: a line and Take Ownership, which opens the workspace. With the set and a queue they are not in: a line saying to ask the administrator. CqTriageController.getAccess. Found testing with Test Chicago: Triage's glance read Field Action Review in user mode and failed without Field Actions (fixed, 1f1f7d0). Gaps: the Inbox says nothing to someone who can own NCs but is in no triage queue; Triage still offers Send for Review to someone without Field Actions (it will fail); CQ.AI suggested description named the part as the pin (wording). More found testing with Test Chicago, 28 Nov: What Changed failed with Salesforce's 'Variable does not exist: tmpVar1' (a user-mode query on a field the person cannot read: Change Order dates and Part, CQ's PLM objects). Each source is now skipped on its own and listed in View.notShown (fixed); **to do: show notShown on the What Changed step** ("Not shown: change orders, supplier deviations; you do not have access"). Decide whether investigators should read CQ PLM, Change Order dates and Supplier Deviation fields (then add them to CQ.AI NC Investigate). After Done in Triage, the in-page Glance showed stale containment and lot (reload fixes it; refresh it after Complete Triage). Field Action suggestion ignores impacted lots (reads only the NC's Lot field). Complete Triage let the Field Action choice stay blank. Assignee pickers could suggest people before typing. Every read step of the NC workspaces now passes as Test Chicago (probe test, removed). Actions step: picking an Owner in Add/Edit Correction froze the pop-up (the picker re-reported its value on each redraw, an endless loop); fixed and checked as Test Chicago. Actions step has no verification option on a correction. Small wording: "Saved as one cq root cause" (lowercase); Check History repeats "Nothing in CQ matches" twice and claims a BOM search it skipped for this user. Signing as Test Dallas: CqEsign was only in NC Disposition (now in CQ.AI Base); our signature rows (NC and Action Record Activity) were written in user mode, and CQ gives no one edit on Action Record Activity fields and Task Assignees no edit on NC Transaction Id. The three NC signable classes now write and count signature rows in system mode (an audit row written only after CQ checks the password; users get no rights to write log rows). **To do: the same change in CqFaSignable and CqFarSignable (Field Actions).** Done after a stage completes should open the next stage's workspace (Triage, Investigation). "2 Correction" plural.
- **Access design, drafted 28 Nov (Lou: "important now"):** doc "CQ.AI Access Design: Permissions and Site Scoping" (claude.ai artifact MjDM4ehiSPGrGqvxYHeaoG) and board "Site Access". 17 single-purpose permission sets (Base, Quality Home, Report a Problem, Find Records, Triage Inbox, Can Triage/Disposition/Investigate/Implement, Complete Corrections, Can Verify, Can Close, Ask CQ, Approvals, Field Actions User, Admin, All Sites), groups by job later. Site scoping: Scope Records By setting (default None), home site from CQ Personnel Org Site, Site Access list (Read/Edit, end date), All Sites set, enforced by groups + criteria sharing rules; never changes the org-wide default. Waiting on Lou's decisions in the doc.
- **Roadmap (Lou, 25 Nov): CQ's core modules, in order.** Nonconformance (finish over the Thanksgiving break), then
  Complaints, CAPA, Audits, Controlled Documents, Training, Personnel. Finishing NC means the whole path: Event Review's
  decision actions (create the NC or Complaint, and the Safety Event), Triage, Investigation and Disposition each getting
  the Field Action treatment (step and progress on the record, CQ.AI's suggestions kept beside the choice with a reason,
  page layout), then the NC's own close. Start with a gap survey of the three workspaces, as for Field Action.
  Survey done 25 Nov (doc "Nonconformance: Workspace Survey"). **Decision (Lou, 25 Nov): keep building on CQ's NC, not a
  ground-up NC of our own.** Use CQ's unused NC fields where they fit (Risk Justification, Conclusion, Risk Assessment,
  Recommended Action, Invalid Nonconformance, Corrective / Preventive Action) before adding our own.
  **Report a Nonconformance (built 25 Nov: CqNcReport + CqNcReportTest 10/10; LWC cqNcReport is the launcher and cqNcReportModal the LightningModal popup; placed in the Quality Management and Field Actions utility bars and on the Report_a_Nonconformance tab, which opens the popup on arrival; CQAI_Quality grants the tab and the CqNcReport/CqEventParts classes; mockup "Report a Nonconformance Mockup"). Still to do: the NC list view button (WebLink to /lightning/n/Report_a_Nonconformance) could not be created through the API and needs adding in Setup; browser test of Create (does CQ's submit move it to Triage?), Merge, files and the part picker.** A two-step popup anyone can
  use: describe it, Next, then check and Create and Send to Triage (submitted on create, no Submit task). Step 1: a
  one-line Possible Duplicate check under the description while typing (lot numbers in the text matched against open NCs'
  impacted lots, no AI; Merge or Create; merging skips step 2). Step 2 repeats the check only when CQ.AI finds a lot step 1
  missed. Step 2: CQ.AI Suggested Description (CQ's CQSS_Paraphraser prompt, Use This / Keep Mine) and CQ.AI Filled In
  6 Fields (Title, Part, Lot, Defective Quantity, Type, Failure; one Edit).
  CQ.AI runs on Next (5W2H, part and lot, paraphrase and title, side by side); measure the wait in dev and only start it
  early (on a pause) if it feels slow. Nothing is saved before Create. CQ's 5W2H extractor and risk action both work on unsaved values (tested in dev).
  Risk and the lot hold stay in Triage, not creation.
  **Title rule (Lou, 25 Nov):** item, defect, where found ("Balloon burst below rated pressure at final inspection"); no
  lot, quantity, date, part number or names; under 80 characters; sentence case, no full stop; the product's own words.
  Written by our own prompt, not CQ's 5W2H "What".
  **Type (Lou, 25 Nov):** all three stay. Customer NCs are used on purpose as a light complaint record. CQ.AI rule:
  Customer if it came from the field (hospital, patient, procedure, returned device), Supplier if found at incoming
  inspection on supplier material, otherwise Internal.
  **Accuracy test (25 Nov, 30 dev NCs, nothing saved):** lot 4/4 where written, never invented; quantity right every
  time it was in the text; part exact 1/30 (generic words otherwise), so part comes from the lot record; type 21/30 (all
  4 Customer missed: needs the rule above); Failure from the extractor's DEFECT, not 5W2H How; titles from CQ's
  default 0/30 to the rule, with the rule as the entity definition 10/10 in form, 5/10 with where found (add FOUND AT
  when missing). One CQ entity extraction call with our own entity definitions replaces 5W2H and a new prompt
  template; CQ's 5W2H action handles only one input per call.
  Build notes: Merge (addToExisting) posts the report on the NC's feed and gives its owner a task (people only, not queues);
  CQ.AI's suggestions are kept as a note "CQ.AI at creation" and the words as reported as a Quick NC "As Reported" row;
  files are held in the popup and attached after Create or Merge (3 MB each). CQ's Submit did not move a new NC to
  Triage when run from anonymous Apex (nor an existing Draft NC); check from the popup in the browser. If it stays in
  Draft the done screen says so, and Triage's start submits it anyway.
- **@ in the Report a Nonconformance description (Lou, 25 Nov; built, new NCs only; standardise later if it works).**
  Optional: typing @ then the start of a lot or part lists up to five lots (number starts with the term, each with its
  part) and five active parts (number or name contains it), just under the box; arrows, Enter or Tab, Esc; click works.
  Picking writes "lot L26-0915" or the part number into the text and records the real record; on Next a pick still in
  the text wins over what CQ.AI read (a lot brings its part). Plain typing works as before. CqNcReport.mentions.
  Parts are ranked: number or name starting with the term first, then parts that have lots. Spellcheck is off on the
  description box (lot and part numbers were underlined). The list opens at the @ (mockup "At-Cursor Picker Mockup"),
  one line per item, moved left near the right edge, above the line when the popup has no room below (it never
  makes the popup grow or scroll; a long list scrolls inside itself); a hidden copy of the box finds where the @ is.
- **New NCs go straight to Triage (Lou, 25 Nov; built).** Every new NC, wherever it is created, skips Submit: an
  after-insert trigger (CqNcAutoTriage) sets Record Stage Triage, Submitted By the creator, and the owner the queue
  (the Department's Queue Id, else CQ's Default Queue Name setting, else the CQ Nonconformance Default Queue).
  Report a Nonconformance defers it until its children are saved, then sends it. Left alone: Quick Log NCs and loads by
  users with CQ's Data Migration permission. Why not CQ's Submit: setting Activity Code 'submit' from Apex or the API is
  not processed in this org (tested on NC-000192 and fresh NCs, several ways; CQ's Submit quick action needs an
  e-signature and runs in CQ's own component). The workspace's startTriage now moves an older Draft NC with the same
  code and keeps its owner. Follow-up: confirm with CQ whether an API-level Submit exists, and whether CQ's own
  audit trail (NC Record Activity) should get a "submitted" row.
  Open (Lou, 25 Nov; resolve later, it will come up): imported Draft NCs. A load by a user with CQ's Data Migration
  permission keeps its Draft NCs in Draft (CQ's own rule for imports); a load by anyone else sends them to Triage and
  the queue. NCs imported already past Draft keep their stage either way. Decide whether migrated Draft NCs should
  stay in Draft or go to Triage (a one-line change in CqNcAutoTriage.afterInsert).
  Rule (Lou, 25 Nov): people using our UI do not use CQ's standard screens for NCs. So CQ's own create paths (the
  New button, the "Report NC" list button / NC wizard, Report Issue) should be replaced by Report a Nonconformance or
  hidden for regular users. Known risk if they stay: CQ's wizard opens an edit screen after the save, and by then the
  NC belongs to the queue, so a non-admin creator likely cannot save it (untested).
  Packaging (Lou, 25 Nov): CQ's standard NC screens are an Enterprise-tier feature; customers on our UI who want
  them upgrade to Enterprise. Our tier ships with CQ's standard create paths replaced or hidden.
  New button (built 25 Nov): Aura wrapper cqNcNewOverride (standard button overrides take Aura) holds LWC
  cqNcNewRouter, which opens the Report a Nonconformance tab, or CQ's wizard (SQX_Nonconformance_Wizard) for users
  with the custom permission CQAI_CQ_Standard_NC_Screens (Enterprise tier; not assigned to anyone). The object's New
  override stays CQ's compliancequest:SQX_Action_Override, which reads CQ's CQ Action Override custom metadata; our
  record CQAI_Nonconformance_Create (create, Order 0, c:cqNcNewOverride) sits beside CQ's CQUI_Nonconformance_Create
  (cqext:cquiNonconformanceCreate). Untested which record CQ picks when two match: if CQ's still opens, deactivate
  CQ's record (IsDeactivated) or switch the object override in Setup to c:cqNcNewOverride. Still to do: remove the
  "Report NC" and Import list buttons for our tier.
- **NC ownership and access (Lou, 25 Nov; decided, not built).** The rule: only the owner can edit; everyone else is
  view only. Today the triage workspace has no such check: it shows to anyone who can open an NC in Draft or Triage and
  saves as the user, so read-only users hit permission errors partway through, and anyone with edit access (admins,
  CQ shares) can triage, take ownership from the queue on Complete, and leave a partial triage when CQ refuses the move.
  Findings: CQ submit hands the NC to a queue (dev: CQ Nonconformance Default Queue, 7 members); CQ's Department has a
  Queue Id (blank in dev) that appears to route by department; CQ's Qualified Owner rule already requires Can Own NC to own
  an NC from Triage on. Salesforce admins can override, as always (Lou). Triage Inbox (Lou, 25 Nov): Submit puts the NC in Triage owned by the queue; a Triage Inbox (Quality Management home) lists them; queue members click "Take Ownership" (that wording for now), which lets them triage it. No release back to the queue: it must be reassigned, and for now queue members reassign themselves (supervisor rules later if it becomes a problem). Take Ownership takes one NC and leaves you on the inbox: the row moves to My NCs, a message says it is yours with an Open link, and one already taken says who took it (Lou, 25 Nov). Taking several at once is for a future version. Open: a supervisor override, read-only users adding a note
  or photo, the reporter's view, the draft on owner change, routing rules beyond department (Type, Site, part family),
  and applying the same check to Disposition, Investigation and agent actions. Mock the read-only states before building.
- **Later (Lou, 24 Nov): Field Action numbers kept current straight away.** For now a nightly job and a Refresh Numbers
  button work them out. Records change in many places (workspace, tasks, cases, ERP loads), and the numbers being right
  matters, so move to updating on change, handing large loads to a background job (bulk limits, record locks).
- **Field Action record fields (24 Nov, built).** 26 fields (doc "Field Action: Proposed Fields"): Workspace Step, Started On,
  Days Open, Days to Notify, Check Overdue, the scope, notification and recovery numbers, Numbers Updated On, CQ.AI's suggested
  action, depth and check level, and Strategy Reason. Numbers: CqFieldActionNumbers (one place), the nightly
  CqFieldActionNumbersJob (2:17 am) and Refresh Numbers in the workspace header. Strategy needs a reason when it differs from
  CQ.AI; the audit trail shows the latest confirm against CQ.AI's suggestion. Page layout rebuilt in sections. Status unchanged;
  regulatory report fields wait for that step. Note: the audit trail entry is read from the record, so only the latest
  confirm shows; a log of every confirm would need its own rows (later, with the approval matrix work if wanted).
- Field Action Review: page layout done 24 Nov (Progress, Checklist, Recommendation and Committee sections). Lou: no Path,
  related lists as they are, no field history (the Audit Trail is the record). FAR-0004 restored. Design system on hold.
- Field Action Review and the other screens onto the shared grey `.cq-card` (list in cqstyles_centralising.md).
- Sorting rollout: Triage Assistant (5 tables), then the rest.
- Customers and Tasks table rework (Recovery).
- Case page: Response by Lot.
- "Not Sent" status for customers added automatically from shipments (decide first; reminder set for 25 Nov).
- FA-0001 Notifications: 5 acknowledged without the submit flow ("0 submitted to Recovery").
- Data cleanup: CoC documents, and the 11-account roster.
- Salesforce bell notifications.
- **Quality Management home and Triage Inbox (Lou, 25 Nov; mockup "Triage Inbox Mockup"; built).** Quality Home tab
  (cqQmHome, CqQmHome) is the Quality Management app's landing tab: one card per process (unbuilt ones "Coming Soon"),
  the Nonconformance card with a line per role (Triage: waiting, yours; My NCs: past triage, overdue; else Reported by
  You), each opening its view of the Triage Inbox. Waiting for Your Approval (CqApprovals): open CQ approval steps
  assigned or delegated to the person, any object; Approve and Reject open the signature seat (c-cq-sign-seat) in a
  popup and sign first through CqEsign, then act on the step as the FA committee does; only objects with a signature log
  (CqApprovals.SIGNABLE, kept in step with CqEsigBridge) can be signed there, others say "Approve on the record". Needs
  You: records, not workflow tasks (overdue, due within 7 days, triage waits of 3+ days). Triage Inbox tab
  (cqTriageInbox, CqTriageInbox), list view style: Waiting for Triage (queues you are a direct member of; admins see all
  NC queues) with flags (possible duplicate on the lot, repeat on the part in 90 days) and Take Ownership one at a time
  (Can Own NC required, stays on the page, says who took it first); My NCs by stage with the nearest due date, Reassign
  (owner only, to queue members who can own NCs, note to the feed) and Continue Triage / Open. Open: members through
  public groups or roles are not followed; investigation and disposition roles and My Investigations; owner-only
  editing.
- **cqStyles: small buttons sit low (Lou, 25 Nov; for when the design system resumes).** `cq-btn-sm` cuts the buttons'
  0.1875rem bottom lift to 1px, so the text sits low in the pill, and the filled button is 1px shorter than the outline
  one (no border). Quality Home's approval card overrides both locally (cqQmHome.css, `.aacts`); fix `cq-btn-sm` in
  cqStyles and remove the override.
- **NC record page in Disposition / Investigate: one workspace at a time (Lou, 27 Nov; mockup "Disposition /
  Investigation Switch Mockup"; built: cqNcWorkspaces).** A tab switch (the selected tab filled light blue, no due dates):
  custom permissions CQAI_Can_Investigate and CQAI_Can_Disposition, each in its own permission set (CQ.AI Can
  Investigate / CQ.AI Can Disposition, with its workspace's Apex); administrators (Modify All Data) always see both.
  Investigation opens first; one role shows just its tab; neither shows a note. Each workspace loads on first open and is
  kept. Page state c__part = investigation or disposition opens a side. To finish: on CQEA_NC_Record_Page1, replace the
  Disposition workspace (header, Stage = Disposition_Investigate) with CQ.AI NC Workspaces (Lou in App Builder), and
  assign the permission sets. Later: the home page's Investigation and Disposition lines open their side.
  Update 27 Nov: the tabs became a small Change Workspace link at the bottom right of the workspace header (cqWsShell asks
  the page with the cqworkspacehost event; only cqNcWorkspaces answers). The App Builder swap is done.
- Investigation, What Changed (built 27 Nov, mockup "What Changed Side-by-Side Mockup"): the chart and the table side by
  side; Look back is a link on the chart with a menu (14/30/60/90 days); the table shows 5 changes a page (cqStyles
  cq-pager), one line each with an ellipsis, numbered; each number marks the change on the chart with a label for the kind
  of record and a bubble on hover or focus; other pages' changes are faint dots. Page-local styles (wc-*) to fold into
  cqStyles with the design-system work. Next: go through the other Investigation steps, then e-signature on Complete
  Investigation.

## Find the Cause: side by side (27 Nov, built)
- Hypotheses tab is a list (left) beside the one being tested (right, "Testing H1 · Category"), in four steps: 1 Evidence (cqStyles table: Kind, What It Shows, Source, Supports It?), 2 Could This Be the Root Cause?, 3 How Do You Know?, 4 Decide (Rule Out / Mark Confirmed / Reopen, off until How Do You Know is filled).
- One "+ Add Evidence" button. Link a CQ Record folded into the test popup: a Check Records test can attach the CQ record it checked (Record_Id__c on the same Evidence row). Old CQ Record rows still show. 5 Why: "+ Add Evidence" per why.
- What Stands Out removed from all five tabs. Root Causes keeps the "still Open" warning in its save note; an infobox shows when there is no root cause yet.
- Later: optimize the Add Evidence popup (suggested records, search by title).

## Footer arrows and suggestions card (27 Nov, built)
- cqWsShell: Back and Next are arrow icons side by side at the bottom right of every workspace footer, after the blocker and the step's own buttons. A Next that names an action (Submit to Committee, Complete Triage) shows as its button and greys the forward arrow. Page-local CSS (.navarrows, .arrow) while cqStyles is on hold: move into cqStyles later.
- Find the Cause: CQ.AI's suggested hypotheses moved into a card under the Hypotheses list (+ Add as Hypothesis link, Not Relevant). Rule Out / Mark Confirmed kept as buttons.
- Still open: the footer standard (one blue button, saves in the footer, tab-aware Next), Decide as a menu.
- 27 Nov, later: the footer is two rows at the right: the blocker and the step's own buttons (Save Actions, Save Root Causes, Complete Investigation, a named Next) on top, the Back / Next arrows underneath. The row hides when it has nothing in it.
- Tidy next time cqInvestigationCause.js is deployed: cantSaveRoots / saveRootsLabel / handleSaveRoots are unused (Save Root Causes stayed in the workspace footer); remove them and their comment.
- 27 Nov: Glance cards (Investigation and Disposition) match: the CQ.AI card title is 15px (--cq-fs-body) like The Problem's title, and The Problem's text is 13px muted (--cq-fs-meta) like the CQ.AI card text. Page-local rules (.cq-cols.wide .cq-ai-head, .cq-cols.wide .cq-prob) in both workspaces. When cqStyles resumes: decide whether .cq-ai-head is 15px everywhere and .cq-prob is muted everywhere, put that in cqStyles, and delete the page-local rules.

## NC actions are corrections only (Lou, 27 Nov)
- Decision: an NC fixes what is wrong now. Corrective and preventive actions (removing the cause) go to a CAPA, where CQ checks they worked; effectiveness is developed in CAPA, not NC. The Investigation's Actions step adds Corrections only (server refuses a new non-correction plan); plans of another type made on CQ's own screens still show and can be edited.
- Escalate to CAPA opens CQ's own Escalate CAPA quick action on the NC in a new tab (/lightning/action/quick/...cqext__cqui_Escalatecapa). Not yet tried in a browser.
- Still to do: "Link to an Open CAPA" (mocked, not built). Page-local CSS .capabox / .capatitle in cqInvestigationWorkspace.css while cqStyles is on hold.
- Next: Implement, two views (NC owner on the NC; assignee on the CQ action) and the Quality Home tasks (Complete, Verify, Overdue; extension approvals). Optional "Procedure to Follow" card (linked controlled document, PDF thumbnail, Salesforce file viewer); check first whether CQ records or watermarks document views. Mockups: Find the Cause Side-by-Side canvas, boards Actions, Implement, Correction, HomeTasks.

## Implement: the assignee's Correction workspace (27 Nov)
- Built: cqCorrectionWorkspace (on the CQ action) with CqCorrectionWorkspace, CqActionSignable (Action added to CqEsigBridge.SIGNABLE; not yet to CqApprovals.SIGNABLE, which is for approvals from Quality Home). Complete (implementation_complete: Remark, Completion Date) and Skip (implementation_skip: Activity Comment) as CQ's own actions; Request Extension opens CQ's quick action (setting the extension fields directly does nothing: CQ routes extensions through cqaprExtensionRequest).
- Procedure to Follow: a Current controlled document linked on the NC or named in the correction's title or description (document number pattern). PDF (secondary) first, else the primary file; thumbnail from the Salesforce rendition; the file opens in Salesforce's viewer only when CQ's default Print and Download Control allows both, else CQ's document page.
- The bundle was first created without its js-meta.xml resource, so App Builder did not list it. Fixed 27 Nov: added the js-meta.xml as a LightningComponentResource with Format 'xml' (not 'js'). A new LWC bundle made through Tooling needs this resource. Lou placed it on the Action record page (CQUI Implementation Record Page Desktop).
- Procedure thumbnail fell back to the PDF icon on SOP-PTCA-060 rev G: the THUMB720BY480 rendition didn't load. Find out whether the rendition isn't generated yet or the URL is wrong.
- Next: the NC owner's view on the NC (all corrections, reminders, reassign, verify) and the Quality Home tasks.

## Procedure to Follow: how a document is found (Lou, 27 Nov: good enough for now)
- Today: the controlled document linked on the NC, plus any document number named in the correction's title or description (Current revision only).
- Recommended later: a controlled document picked on the correction itself, set in the Investigation's Actions step. Check whether CQ's Action or Action Plan already has a controlled document field; add one if not. Order: the correction's document, then the NC's, then a number named in the text.

## Implement workspace, the NC owner's view (built 27 Nov; cqImplementWorkspace, CqImplementWorkspace)
- Every correction on the NC: assignee, due (late in red), status, verification. Counts: Done, Overdue, To Verify.
- Open, not mine: Send Reminder (CQ_Task_Custom_Notification to the assignee, bell and mobile) and Reassign (changes Assignee).
- Open, mine: Complete or Skip in a panel under the row, through CqCorrectionWorkspace (same checks and signature).
- Done, Verification Required = Yes, not yet verified: Verify for the named verifier, or the NC owner when none is named. Code implementation_verify, comment in Verified Comments (as CQ's CQUI_Action_verify and ACT-000040 in dev). Send Back opens CQ's Reopen in a new tab.
- An administrator (Modify All Data) stands in for the owner.
- Not built: Extensions Waiting count (no reliable field found yet); closing the NC from Verification (next); Quality Home tasks.
- Untested in a browser: Send Reminder, Reassign, Verify, Send Back, the owner's Complete panel. NC-000072 has only one correction, already complete.

## Verification and close (Lou, 27 Nov)
- No override: an NC with an open correction cannot be closed. Ways out: the assignee skips it with a reason, the owner reassigns it, or the NC is voided.
- Later, if needed: let the owner skip someone else's open correction (reason and signature required). Check first that CQ accepts a skip from a non-assignee.
- Close mocked on the canvas (Close.dc.html): Resolution Effective or Ineffective (the only values valid once the NC is Complete), Closing Summary into Closure_Comment__c, signature, CQ's Close action ('close'). Ineffective prompts Reopen Implementation or Escalate to CAPA before closing.
- Close built 27 Nov (CqImplementWorkspace.close, cqImplementWorkspace): shows when the NC is Complete and the user is the owner (or an administrator). Activity Code 'close', Resolution__c, Closure_Comment__c, signed first with CqEsign (NC policy, action close). Ineffective offers CQ's Reopen Implementation and Escalate CAPA in a new tab. Closed NCs show a read-only summary. Untested in a browser; NC-000072 is ready to try.
- Draft It for the closing summary (on the canvas as a proposal): needs a new Prompt Builder template, as CQAI_Investigation_Summary. Not built.
- cqStyles (on hold): .cq-step-intro has margin-top -6px, which with a heading's bottom margin leaves the intro touching the heading. The Implement workspace overrides it locally (heading 8px below, intro margin-top 0) and separates Close with a full-width line (.divided). Fold into cqStyles when the design system work resumes.

## Close test on NC-000072 (27 Nov, all probes rolled back)
- CQ refuses close while a containment is open (CQ_ERR_MSG_FOR_PREVENT_NC_CLOSURE_CHILD_EXISTS). With CN-00026 removed, the leftover Draft INV-0000000045 and DSP-PTCA-01 (Oct 11 seed data) did not block, except in one run where Activity_Comment__c was also set: unexplained.
- BUG in CqImplementWorkspace.close(): Activity Code 'close' with Resolution saves but does not close (NC stays Complete / Verification, no Close Date). CQ's own Close button does more. Do not use our Close until it matches what CQ's Close records: Lou to close NC-000072 with CQ's button after completing CN-00026, then read what CQ wrote.
- The leftovers cannot be deleted (CQ references); void them in CQ if they turn out to count.

## GAP: containments are never completed in our workspaces
- Created in Triage (CqTriageContainment, Add Containment), then nothing completes them. CQ does not gate Implement on them, only Close, so every NC with a containment hits the wall at Close.
- Options: list containments in the Implement workspace beside the corrections with Complete for the assignee (preferred: one list of what must finish before Close), or complete them in Disposition/Investigate. The Close section lists anything still open as a backstop (mocked: CloseBlocked.dc.html).

## Containment in the Implement workspace (built 27 Nov)
- Containment table above Corrections, in Implement and Verification: assignee, due (late in red), status. The assignee's Complete opens one pop-up with What Was Contained, Completed On, Evidence and the signature (CQ's containment_complete: Containment_Summary__c, Completion_Date__c). The owner reminds and reassigns as for corrections.
- Every row action now opens the same pop-up (containment Complete, correction Complete/Skip, Verify, Reassign); the signature sits in it (c-cq-sign-seat popup). The only signature on the page is Close.
- Close lists what is still open (open containments, any open correction) with a Complete button for your own, and holds the signature; close() also refuses before signing while a containment is open.
- Containment signatures: CqContainmentSignable writes the NC Record Activity (text Activity Code containment_complete; it is not in Activity Code2's values). CqEsigBridge.SIGNABLE has the Containment. Not yet checked whether CQ has a signature policy row for containment_complete in this org.
- Still open: the Close fix (CQ's close code alone leaves the NC Complete). Waiting on Lou closing NC-000072 with CQ's button after CN-00026 is done.

## Dispositions in Implement, and the dispositioner (built 28 Nov; board "Dispositions in the Implement workspace")
- Why: NC-000197 reached Verification with its disposition still Draft. CQ completes a disposition only while the NC is Open and will not close the NC while one is open, so it was stuck.
- Triage: the Disposition pop-up has a Dispositioner picker (starts as you; anyone active). Every disposition Triage makes is assigned to that person (CQ's Assignee, SQX_User__c; CQ shares the record with them, Edit; unlike containment the owner stays the triager). A warning shows when the person lacks CQ.AI NC Disposition (CqTriageNext.dispositioner; no warning when it cannot be told). One dispositioner per NC for now (Lou); per lot later if needed, Reassign covers it meanwhile.
- Implement: a Disposition table between Containment and Corrections (lot, quantity, decision, assignee, due, status) and a Disposition tile. Only the dispositioner completes (CQ.AI NC Disposition; admins pass the server check but see no button): decision chips (CQ's four Disposition Types), quantity (fewer leaves a new draft for the rest), completed on, evidence, justification (required for Use As Is), signature on the NC under CQ's Completing Disposition policy, saved with CQ's own Complete (Activity Code complete); if CQ does not complete it, nothing is kept. The owner reminds and reassigns, never records someone else's decision.
- Disposition data is read in system mode with stripInaccessible (CQ's assignee sets miss some fields, e.g. Disposition Quantity has no FLS row), so the page never fails over one field.
- Close: an open disposition is a blocker in Verification with a Reopen Implementation button; close() refuses before signing while one is open.
- CQ.AI NC Disposition now also grants CqImplementWorkspace.
- Not done: disposition approval (Triage's Needs Approval) is still left to CQ's Disposition tab; the Quality Home "Disposition due" task waits for the Home task list; warn at Complete Investigation when a disposition is open (point 2).
- **Tested 28 Nov on NC-000198, and it does not work in Implement:** completing a disposition makes CQ update the Impacted Product, and CQ's managed rule Allow_adding_to_NCs_open_or_draft refuses any Impacted Product change while the NC stage is Implement (or the NC is locked). So CQ completes dispositions only in Disposition / Investigate. Nothing was saved. The Triage picker, the sharing and the Implement view all worked.
- **Decided (Lou, 28 Nov), board "Dispositions are finished before Implement", not built yet:** Complete Investigation checks for open dispositions; while any is open the Conclusion step shows them (lot, quantity, dispositioner, due, status; Send Reminder for the owner; Open Disposition when it is yours), the sign button waits, and the server refuses too. The NC stays in Disposition / Investigate. Implement shows dispositions read only; an open one offers CQ's Reopen Investigation (also replaces Reopen Implementation in the Verification blocker). Our screens only for now: no guard on CQ's own Complete Investigation (Lou).
- **Built 28 Nov (second pass):** CqInvestigationWorkspace.completeInvestigation refuses while a disposition on the NC is open (message names the lot and dispositioner; nothing signed); openDispositions() and remindDisposition() for the Conclusion step; new component cqOpenDispositions (the box: lot, quantity, dispositioner, due, status, Send Reminder for the NC owner, Open Disposition when it is yours via the page's workspace switch). Implement shows dispositions read only (Complete pop-up and completeDisposition removed); an open one shows a line with CQ's Reopen Investigation (cqui_Reopeninvestigation), also in the Verification blocker. Reminder line when you have both: approved by Lou (keep Change Workspace too), not built.
- **Still to deploy:** placing c-cq-open-dispositions in the Investigation workspace's Conclusion step and holding its sign button (docs/pending/investigation-open-dispositions.patch: 1 line of markup, the blocker and handler in the script, 2 lines of CSS). Not in dev or in the files yet; apply the patch and deploy the three cqInvestigationWorkspace files. Until then the server refusal is what stops it, with its message.
- NC-000198 now sits in Implement with its disposition Draft, like NC-000197. CQ's Reopen Investigation (CQUI_Nonconformance_reopeninvestigation) should take it back; Lou's call to try.
- To test: a new NC triaged by Test Chicago with Test Dallas as dispositioner (Dallas needs CQ.AI NC Disposition added). NC-000197 stays stuck (Lou: move past it).

## Decided 28 Nov 2026, not built yet (board "Lots on an NC")
- **All Quality Records, built 28 Nov (CqRecordFinder + cqRecordFinder, in the Inbox as c__view=find; Nonconformance tab removed from the app):** a third Inbox list view under "Find" (Waiting for Triage and My NCs under "Your Work"). Starts on All: shared columns (Type, Number, Title, Part, Lot, Stage or Status, Owner), one search across types (number, title, part, lot), Owner and Opened filters, a count per type on the picker. Picking a type (Nonconformances first) switches to its own columns and adds its Stage filter (incl. Closed); the search stays. NCs open in the workspace; other types open their CQ page until their workspaces exist. The Nonconformance tab comes out of the Quality Management app. Later: My NCs -> My Work with the same picker; the NC record page trimmed to the workspace with a collapsed Record Details link.
- **More Details, built 28 Nov (cqMoreDetails, opened from cqWsShell; board "More Details on an NC", option C; tabs and two columns per board "More Details: tabs and two columns"):** Two tabs, Details and Related (with the number of lists that have records). Details: fields in two columns with a line under each, label above the value; a value over 80 characters takes both columns; a field alone in its row gets an empty partner so the lines stay even. Related: the lists with records two to a row. a More Details link at the left of the workspace footer, on the same line as the Back/Next arrows (alone on the footer when a workspace has no arrows, e.g. a closed NC). It opens a panel under the workspace with the record's own fields and related lists in our style, so people don't drop into the standard Salesforce sections. No setup: fields and sections come from the page layout (empty fields hidden; the first two sections with values open, the rest show a one-line summary), related lists from the layout's lists (first 5 rows, 4 columns, empty lists named on one line). Read-only. Lists the UI API can't read (activities, files, notes, approval history) stay behind Open in CQ. `hideDetails` on the shell turns the link off. Next: trim the NC record page (CQ's header, quick links and tabs) once Lou has seen this; mock up first.
- **Review Steps standard (every workspace):** numbers only, no green checkmark. Current step = filled blue number; finished = blue-outlined number with a blue digit; not reached = grey. Green is kept for outcomes (Complete, Passed), not progress. Lives in the shared shell, so it changes every workspace at once (needs the cqStyles hold lifted, or a shell-local override).
- **Step markers deployed 28 Nov in cqWsShell.** Not yet on the Field Action workspace, which draws its own rail (still shows checkmarks): move it onto the shell or copy the markers when that page is next touched.
- **Triage:** Triage at a Glance is no longer a step. A "Triage at a Glance" link at the bottom right of the header card opens it read-only in a pop-up. Triage only for now.
- **Triage step 1 is Impact** (replaces Containment): lots table (Lot, Quantity, Containment = record number or + Add Containment, Remove), + Add Lot, + Containment for All Lots, CQ.AI Suggests Other Lots (shared component lot, same sterilization load, complaint on the lot, made nearby; + Add Lot / Not Affected), What We Know. No "No Action" choice.
- **Add Containment pop-up:** CQ.AI suggestions fill the title; Title, Description, Due Date, Assignee, Lot. Created straight away, not signed.
- **Lots rule:** an NC's lot is always one of its stored lots (CQ Impacted Product); the user only ever sees "lot". Guard on NC save adds it (Defective Quantity); no quantity -> Impact or Dispose by Lot asks. Lot can't change from Implement on. Containment gets our own Lot lookup (none = all lots). Header label stays "Lot" (L26-1102 +1).
- **+ Add Lot searches the part's lots (built 28 Nov, cqNcLotPicker + CqLotSearch).** The Impact step's Lot box lists the part's lots from CQ's lot records, newest first, with made date and status; typing narrows; lots on the NC left out; CQ.AI's suggested lots marked; the last line always uses the typed lot (reported lots are often not in CQ's lot records). The list opens past the lots table's edge, so Triage sets `.cq-tblwrap.lotswrap { overflow: visible }` page-locally while cqStyles is on hold. Report an NC's Lot field uses the same list for the part on the form (lotsForPart, built 28 Nov); Report a Problem keeps its own lot-first cqLotPicker. Dispose by Lot's rail says "Needs a Quantity" while the NC lot waits for one.

- **On hold (Lou, 28 Nov): Disposition workspace does not enforce the dispositioner.** Anyone with CQAI_Can_Disposition who can edit the
  disposition (e.g. the NC owner who created the draft) can sign and complete it. Split rows and leftover-unit drafts take the signer as
  Assignee, not the dispositioner. Proposed: read-only view for non-assignees with Send Reminder / Reassign; admins pass. Discuss and mock up first.
- **Ask CQ.AI on an NC for someone without triage field access** (CqQualityAgentContext.build reads Triage_* WITH USER_MODE): likely the same
  "No such column 'Triage_Risk__c'" error for a dispositioner without CQAI_Can_Disposition's new field read. Use CqDispositionWorkspace.triage().
- **Reopened investigation, Actions step (28 Nov):** CQ marks action plans Approved when the investigation is first completed
  and refuses changes to them. saveActions now leaves unchanged approved plans alone and explains when one is edited or removed.
  Not done: showing approved plans read-only in the Actions step, and checking what CQ does with approved plans on the second completion.
- **Found on NC-000198 (28 Nov): CQ's Reopen Investigation skips the NC's open corrections** (ACT-000089/090 set Skipped at the
  reopen, 00:53:49Z). On the second completion the plans were already Approved, so CQ made no new actions; the NC went straight
  through and was closed Effective with 0 corrections done. To decide with Lou: warn before reopening, carry the corrections
  over, or recreate them on the second completion.
- **NC record page (org only, CQEA_NC_Record_Page1, not in the repo):** the Implement workspace now also shows on stage Closed
  (was Implement or Verification only), so a closed NC shows its read-only summary instead of a blank page.
- **Roles created in dev (28 Nov, Lou approved):** permission set CQAI_NC_Analyst_Records (Read/Create/Edit + View All on the NC
  and 11 related objects; no Delete or Modify All); groups CQAI_Role_Contributor, _Coordinator, _Analyst, _Approver; CQAI_Nonconformance
  relabelled "CQ.AI Quality Lead" and given Analyst Records. Each role is assigned with a CQ group (Task Assignee / NC Owner / NC Approver),
  since a group cannot hold groups.
  Test users: Chicago = Quality Lead + Contributor (+ CQ Task Assignee, CQ NC Approver added); Dallas = Contributor + Analyst (+ CQ NC Owner added).
  To revert Dallas: remove the two role groups and CQ NC Owner; re-add CQAI_Can_Disposition, CQAI_NC_Complete_Corrections, CQAI_NC_Verify.
  To revert Chicago: remove Contributor, CQ Task Assignee, CQ NC Approver.
  Known gaps: Close is owner-only in CqImplementWorkspace (an Approver who is not the owner can't close); Verify is still a separate set (in Analyst).
- **Roles caveat (28 Nov):** roles are enforced in our workspaces (custom permission + Apex class access per stage), not in CQ's
  standard pages: every working role also gets a broad CQ group (NC Owner etc.), so through CQ's own pages a Coordinator could
  still investigate or close. Options later: keep users in our workspaces (current direction), or slimmer copies of CQ's groups
  (must be redone on CQ upgrades).
- **Closing in steps (tabled by Lou, 29 Nov):** several closers in ordered steps (same step number = in parallel, as CQ's Approval Matrix steps do), with a rule per step: All, Majority or Any One. Proposed: a Closure Approval checkbox of ours on CQ's Approval Matrix Step so closing steps live in the same matrix as disposition and investigation approval; a per-step rule field; dissenting votes kept on the record. Open: what a tie does (2-2), and a rejection in an All step (back to the owner, as CQ does). Mockup "NC Assignments Mockups", board 3, is the table Lou liked. For now: one Closer picked at triage, like Dispositioner and Investigator.
- **Closer automation (later build, Lou 29 Nov):** pick the closer automatically when the NC enters Verification. Options discussed: select the only eligible approver; a default closer (and backup) per site; the least busy eligible approver at the site; or from the Approval Matrix (closing in steps, above). Owner can always change it; the record shows it was picked automatically. First build is manual only.
- **Close, first build (agreed 29 Nov, mockup "NC Assignments Mockups" board 3):** the closer is picked only at Verification, in Close the Nonconformance (not at triage). Opens on I'll Close It (Send to an Approver when the owner is not an approver). The table lists eligible approvers only, with Job Function (CQ personnel) and Site (division); people who worked the NC are left off. Buttons Select / Chosen. Admins get Close as Administrator with a reason.
- **Training on Quality Home (later, Lou 29 Nov):** proposed both: training due shows in Needs You and as a Training process card on the home page; the full work (My Training, matrix by job function, assignments, retraining on a new document revision) on its own tab. Job function links Personnel, Training and Controlled Documents.
  **Lou's direction (29 Nov):** a new employee lands on the Training page first (nothing for them on Quality Home yet). After onboarding, ongoing training shows as a card on Quality Home. When there is a lot to redo (say a batch of retraining after document revisions), they work through it on the Training tab.
- **Quality Home card: option 5A chosen (Lou, 29 Nov; mockup "NC Assignments Mockups" board 5A).** The Nonconformance card shows one number ("N waiting on you"), one line under it (overdue; reported by you still open) and Open Inbox. Needs You lists the items; Waiting for Your Approval stays on the right above it. The Inbox carries the views (My NCs, Assigned to You, To Close, Reported by You). Data from CqMyWork.
- **Inbox views across processes (agreed with Lou, 29 Nov):** one fixed set of views for every process: Waiting for Triage, Assigned to You, To Close (To Approve), My Records (renamed from My NCs now), Reported by You, All Quality Records. A Process filter beside the view menu (All, Nonconformance, Complaints, CAPA...) lists only deployed processes the person can use; hidden while only NC is live. A process card's Open Inbox opens with its process filtered; rows show a process tag under All. Default view when opened from Quality Home: the first view with something in it, in that order (proposed, Lou has not overruled); remembering the last view can come later as a preference.
- **Built 29 Nov (deployed to dev, tested, pushed):**
  - Close flow: the closer is picked at Verification (CqCloseFlow, CqCloser; fields Closer__c, Closer_Asked_On__c, Closer_Note__c, Closer_Sent_Back__c). I'll Close It / Send to an Approver, Remind, Change Closer, Take It Back, Send Back, Close as Administrator with a reason. The closer gets an Edit share while asked.
  - Quality Home card 5A and the Inbox views (Assigned to You, To Close, Reported by You, My Records); Open Inbox opens the first view with something in it (CqMyWork, CqQmHome).
  - Triage: Investigator picker, analysts only (CqTriageNext.investigators, CQ.AI Can Investigate via CqCloser.holders). Required; starts as you when you are an analyst. The investigator becomes the owner of CQ's investigation and gets a notification; kept on Triage_Investigator_Id__c.
  - Assignee in the headers: Triage (the person triaging, or the queue), Disposition (the open dispositions' assignees), Investigation (the investigation owner), Implement (open correction and containment assignees; the closer in Verification).
  - Investigation Conclusion: the open-dispositions box; Complete waits until the dispositions are done.
- **Open (Lou):** in Implement, list every open assignee, or only the next one due?
- **Found testing 29 Nov (Lou, as Test Chicago), to come back to:**
  - Report a Nonconformance, Possible Duplicate is weak: "Balloon deflated on lot L26-0929" matched NC-000073 (marker band offset) on the lot alone. Proposed: duplicate only when the lot matches and the problem is similar; the same lot alone shows as "Same lot" information.
  - Assigned to You also counts items on NCs the person owns (they are in My Records too) and containments on NCs still in Draft or Triage. Decide whether to hide either. **Decided and built 29 Nov (Lou: yes):** both are left out (CqMyWork.assigned), so Quality Home counts the same.
  - A Draft disposition left on an NC past Disposition / Investigate (NC-000197, "Scrap") stays in Needs You and Assigned to You, though CQ no longer completes it. **Decided 29 Nov (Lou: both): built.** NC-000197's Draft "Scrap" voided with CQ's own disposition_void; trigger CqNcStaleDispositions voids any Draft left when an NC moves into Implement, Verification or Closed (CqStaleDispositions, Queueable after the stage change; Open and In Approval are left alone).
  - The owner of an NC in Verification who can close it gets no Ready to Close line in Needs You (only a named closer does). **Mockup 29 Nov:** canvas board 7 (with Sent back, and the My Records status). **Built 29 Nov:** Needs You shows Ready to close for an owner who can close it (CqQmHome; CqTriageInbox.closing).

  - Triage Data Check step (Lou, 29 Nov): "not really relevant here". Discuss later: drop it, fold it into Impact, or show it only when something is missing. **Decided 29 Nov: dropped for now; built.** Triage is Impact, Risk, Next Steps; drafts saved before move up a step. To come back in a cleaner form.
  - Triage Next Steps, the two people pickers differ (Lou, 29 Nov): Dispositioner is a search box over every active user (with a warning if they can't complete dispositions); Investigator is a drop-down of analysts. Make them the same control. Proposed: both drop-downs of who can do the job (Dispositioner: CQ.AI NC Disposition holders), with the same "(you)" mark; a search box only if a list grows long. **Decided and built 29 Nov:** the Dispositioner is now a drop-down of people who can complete dispositions (CqTriageNext.dispositioners), checked on save too.
  - Triage Complete summary (29 Nov, NC-000200): the Created row puts "Containment" in front of everything made, so a disposition reads "Containment Disposition for Lot L26-0929 (35)" (cqTriageAssistant handleNext). Label each by kind. **Fixed 29 Nov:** the Created row lists the record names as they are (CN-…, DSP-…), no "Containment" prefix.
  - Investigation Conclusion with open dispositions (Lou, 29 Nov, discuss later): hide the Conclusion, Investigation Summary and the signature box while any disposition is open; show only the open-dispositions box (with Send Reminder) until they are done.
  - Investigation: only the named investigator completes it? (found 29 Nov, NC-000200): Test Chicago (Analyst via Quality Lead) could work and sign INV-0000000103 though Test Dallas is the investigator; CqGuard INVESTIGATE checks role and stage, not the person. Option A (recommended): only the investigation owner, or an admin, saves and completes; others read-only with Send Reminder, as dispositions do. Option B: any analyst. Waiting on Lou. **Decided 29 Nov: option A.** Server rule built on branch investigator-only (every investigation save goes through CqInvestigationWorkspace.forWork; View has investigator, canWork, workBlocker), not deployed. Next: mockup of the read-only Investigation page for others (banner and Send Reminder, like Disposition), then deploy both together. Read-only mockup: canvas board 8. **Built and deployed 29 Nov with board 8:** others see the Investigation read only (banner naming the investigator; no editing controls; the Cause step too), and the NC owner or an administrator gets Send Reminder and Change Investigator (CqInvestigationWorkspace.remindInvestigator, changeInvestigator). Not yet: the Look back menu, Show Them and Not Relevant are hidden for readers with the other editing links; revisit in the UI rework. Edit in the header is hidden for readers too (29 Nov): it opened CQ's own edit page, where CQ's sharing let them save. Open: block saves on CQ's own Investigation pages for anyone but the investigator (a server-side check that lets CQ's background updates through); part of the "what CQ's own screens can break" discussion.
  - Inbox tidy, pin and bulk reassign (Lou, 29 Nov; canvas boards 9 and 10). **Built and deployed 29 Nov:** less side space; grey column headings; white group rows in dark blue capitals; titles on one line with "…" and the full title on hover, in every view; step buttons name the step only (Triage, Disposition, Investigation, Implementation, Verification; the kind in Assigned to You), one width. Assigned to You is the My Records table (NC, Title, Item, Part, Status, Owner), grouped by kind. A pin beside the view name makes it the view the Inbox opens on, per user (CQ_AI_Workspace_Settings__c.Inbox_Pinned_View__c; CqTriageInbox.pinView). My Records has a tick on each row and a tick-all box; Reassign (n) beside Refresh hands the ticked NCs to one queue member (CqTriageInbox.reassignMany; up to 100; the ones that can't move are named with why, the others still move). The per-row Reassign link is gone.
  - Investigation Conclusion: "Getting your signature ready…" spinner (29 Nov): checked, it finishes (seen as Test Dallas). Closed.
  - Investigation hand-off sends two notifications (29 Nov, Test Dallas): ours ("Investigation assigned: INV-…", says who assigned it) and CQ's own task notice on the owner change ("Please review and complete the task… submit Investigation… Due …"). Proposed: drop ours for the investigation; keep ours only where CQ sends nothing (Ready to Close, Sent Back, reminders). Lou to decide. **29 Nov: Lou, wait on notifications.**
  - Inbox, Assigned to You (29 Nov, Test Dallas): the item link (e.g. "Disposition for Lot L26-0929") opens CQ's plain record page, where the work can't be done. Make each row open its NC on the right workspace (c__part: disposition, investigation, correction/containment), with a button like My Records ("Dispose", "Investigate", "Complete"). **29 Nov: Lou, wait.**
  - NC page in Disposition / Investigate opens on Investigation even when the person has an open disposition (29 Nov, Test Dallas, NC-000200). Since dispositions come first, open on Disposition while the person has one open; otherwise Investigation. **Built 29 Nov:** opens on Disposition while you have an open disposition there (CqMyWork.hasOpenDisposition); a c__part link still wins.
  - Automatic redirect after a step completes can be jarring (Lou, 29 Nov: Investigation complete jumped to Implement by itself). Options: show the summary with a "Go to Implement" button and let the person move on; or a short countdown with Stay Here. Same for Triage Done and any other auto-switch.
  - Close the Nonconformance, button layout (Lou, 29 Nov, discuss): too many large option buttons close together (Who Closes: I'll Close It / Send to an Approver; Resolution: Effective / Ineffective) beside the signature box. Ideas: radio rows or a segmented control for Who Closes; Resolution as a compact pair or drop-down; more space between groups; one primary action only (Sign and Close). Mockup first.
  - Closing summary not kept on the NC (29 Nov, NC-000200; also NC-000198/199): CQ's close clears Comments (Closure_Comment__c) and our re-write after close fails for a standard user (a closed NC is read-only). The summary survives only in the e-signature activity ("Summary: test"); CQ's own close activity has no comment because Activity Comment was empty. Fix (agreed): put the summary in Activity_Comment__c on the close update so CQ logs it, and write Closure_Comment__c after the close in system mode (our checks already passed). **Fixed 29 Nov:** the summary goes in Activity_Comment__c on the close (CQ logs it), and Closure_Comment__c is written again after the close in system mode (CqImplementWorkspace.closeAs).
  - Closed NC screen, UI rework (Lou, 29 Nov, discuss): the "NC-000200 Closed" summary under the corrections table needs a redesign together with the Close the Nonconformance section. Mockup first.
  - Close section, found 29 Nov (Lou Admin, NC-000155): (1) "I'll Close It" says "You are the owner and on the approver list" for an admin who is not an approver; say "You are the owner (administrator)". (2) The Next line reads "No corrections on NC-000155 yet. They are added in the investigation." while the NC is in Verification; word it by stage. (3) Job Function and Site show "—" when the approver has no CQ Personnel record or Division; consider hiding empty columns or a hint. **Fixed 29 Nov:** (1) an admin who is not an approver reads "You are the owner, and an administrator."; (2) with no corrections in Verification the Next line says "No corrections were needed." and who closes. (3) still open.
  - Close section (29 Nov): the send button uses the first name ("Send to Test" for Test Chicago); use the full name. **Fixed 29 Nov:** full name.
  - Close waiting box (29 Nov): no space between "Waiting for Test Chicago to close." and "Sent Nov 29". Same in the closer's box: "Lou Admin(owner)". **Fixed 29 Nov:** both spaced.
  - CQ close tasks (29 Nov, Test Chicago): CQ sent two "Please close the Nonconformance NC-000200 · Status: Not Started" task notices, and they still read Not Started after our close. Check whether CQ's own close task is left open when we close (and why two were made); if so, complete CQ's task as part of our close. **Fixed 29 Nov:** checked: both close tasks on NC-000200 are Completed, so CQ closes its own task. Not a bug. Seen while checking: "Please submit Nonconformance NC-000200 for triage" (Test Chicago, the reporter) is still Not Started, and NC-000155 has an open "Please submit Investigation" task; our Report and Complete Investigation may leave CQ's submit tasks open. To look at. **29 Nov: Lou, wait on the submit tasks.**
  - Needs You misses a sent-back NC (29 Nov, Lou Admin, NC-000155): after the closer sends it back, the owner finds it only in My Records (Verification) or from the bell. Add "Sent back by <closer>" to the owner's Needs You (with the reason), next to the owner's own Ready to Close gap above. Same in My Records: the status reads "Waiting to be closed"; show "Sent back by <closer>" in amber, and "With <closer> to close" while one is asked. **Mockup 29 Nov:** canvas board 7. **Built 29 Nov:** Needs You has Sent back by <closer> with the reason under the title; My Records' status reads Sent back by, With <closer> to close, Ready to close, or Send to an approver to close.
  - Inbox, pin a default view (Lou, 29 Nov): a refresh always goes back to Waiting for Triage. Add a Salesforce-style pin next to the view picker so each person opens on their pinned view (saved on their user, so it follows them across devices; Waiting for Triage until they pin one). Roll into the larger UI refresh; mockup first.
  - Close blocked by a hidden investigation (29 Nov, NC-000155): CQ refused the close ("close all the child records") because INV-0000000078 (Draft, Nov 5 test data, made outside our screens) still pointed at the NC while the NC's own Investigation field was blank. Voided at Lou's request. Safety net (proposed): list any investigation on the NC that is not Complete, Closed or Void with the other open records before signing.
  - Discussion (Lou, 29 Nov): what can be done in CQ's own screens that breaks what our screens expect (unlinked investigations, dispositions finished after Implement, reopened triage, owner changes, and so on). List them and decide per case: guard, repair, or say clearly.
  - People pickers tied to job function and training (Lou, 29 Nov, future): the Dispositioner and Investigator lists should only offer people with the right CQ job function who are trained on it. CQ has some of this in later versions; we could also build our own. Plan it with Training on the roadmap.
  - Ask CQ.AI's triage context (CqQualityAgentContext) still names the old steps (Containment, Data Check, Risk) by index, so it can name the wrong open step. Bring it in line with Impact, Risk, Next Steps.
  - Implement Verify pop-up, Send Back (found fixing the above, 29 Nov): two handlers were both named handleSendBack, so the correction's Send Back (CQ's Reopen) ran the closer's Send Back instead. **Fixed 29 Nov:** renamed handleReopenCorrection.
  - Close section wording (29 Nov, NC-000197 as Lou Admin): "Nobody else on the approver list can close NC-000197: everyone with the Approver role worked on it" when the only approver is the owner (Test Chicago). Say why each approver is out (owner, worked on it). **Fixed 29 Nov:** the box now says "Not available:" with each approver and why ("Test Chicago, the owner"; "Test Dallas: has correction ACT-…"), from CqCloser (CqCloseFlow.State.leftOut).

## Triage Impact screen (board 11, decided with Lou 29 Nov; **built and deployed 29 Nov**)
- Lot table: Lot, Part, Where Is It?, Quantity (5 digits, right-aligned), Containment, Containment Title. Nothing under the lot name; Remove only on a lot added in triage. Clicking a containment opens our popup filled in (Save Changes), never CQ's containment page.
- Where Is It? (new custom field on the NC lot line): In Stock, In Production, At Receiving, Shipped, In Finished Goods, Unknown. Drives the containment suggestions in the popup. Filled from lot stock and shipment records if a customer ever keeps them.
- + Add Lot and + Containment for All Lots as plain links, instructions on hover (no icon). Instruction line under the title at body size.
- Other NCs on These Lots: a table under a separator (NC, Lot, Title, Stage, Owner, Reported), all NCs, open first. Possibly Related marks one to look at without saying it is the same problem (pale amber row, tick, Undo); kept on this NC for the Investigation and shown on the other NC. What We Know is gone from this step.
- Review Steps rail: active solid blue, done green tick, not started empty grey. Three type sizes (20 / 14 / 13). No Back on the first step.
- Decided: "Possibly Related" kept; Remove kept (a Draft containment is deleted, a started one voided through CQ's own void action); "Next: Risk" is a button (shell: a named Next on a step with no Back takes the arrows' place). Green tick for finished steps in every workspace's rail.
- Built as: Where_Is_It__c (picklist) on CQ's Impacted Product, offered from Lot Stock / Lot Shipment records when they know; Possibly_Related__c (Ids) on the NC, shown on the other NC too (a custom object could not be created through the Tooling API). Both written in system mode after an edit-access check, so no field permission is needed.
- Risk: reviewed with Lou 29 Nov and left as is (arrows kept).
- Field Action Review on Next Steps: a triager without Field Actions access got "sObject type 'Field_Action_Review__c' is not supported" on Not Needed (Test Chicago, 29 Nov). Fixed: the review record is read and written in system mode after the NC is saved as the user.
- Field Action Review card turned off for now (Lou, 29 Nov): greyed out, nothing clickable, for everyone. Turn it back on with Setup > Custom Settings > Field Action Settings > Field Action Review in Triage (org default). The server refuses a choice while it is off.

## Unit tracking (design note, Lou 29 Nov; not planned yet)
CQ dispositions by lot and quantity; the NC, its lot lines and dispositions have no serial number field. Today nothing traces a disposition to individual units or to inventory. If we go further, in layers:
1. Identify units: the reporter may enter the serials in hand; the containment assignee records the units actually held when the containment is done (the official list; it checks the triage estimate, and a gap is a finding). The triager only estimates the quantity.
2. Decide per unit at Disposition, with reconciliation (held = decided + open; a unit is never decided twice, also across NCs). A part says whether it is serialized.
3. Prove it happened: each decision carried out with evidence (who, when, scrap ticket, ERP transaction number, rework order, RMA).
4. Inventory stays in the ERP: record the ERP reference by hand, or a per-customer integration later. Look at CQ's Material Transaction object (has a Serialized flag) before designing.
Also for Disposition: warn when a lot is also held by another NC (releasing here does not release that hold), and show decisions already made on the lot by other NCs (scrapped, accepted as is, reworked, returned).
Serial numbers, boards 13 and 14 (Lou, 29 Nov; mockups only, not built):
- Assume an ERP integration from the start: the ERP supplies which serial numbers make up a lot and where each one is. In dev a stand-in object plays the ERP (ERP Unit, Lot_Unit__c: serial, lot, part, status, location or customer, shipped on), like Lot Stock and Lot Shipment. Our screens only read it, so a real integration swaps the source and the screens stay the same.
- Our own record of which units are on an NC: NC Unit (NC_Unit__c: NC, impacted lot, ERP Unit, serial as text, CQ disposition and type). A Serialized checkbox on the part.
- Impact (board 15): for a serialized part, Quantity becomes Units (the count picked; can be more or fewer than reported, never more than the lot has in the ERP; written to CQ's Lot Quantity). Clicking the count opens a units pop-up: scan or type (same box), paste a list, filter by where, Pick All In Stock. A serial the ERP does not know for the lot can be added anyway with a required reason (Lou, 29 Nov), marked Not in the ERP. NC Unit needs a reason field for that when built. Open: shipped units pickable? Where Is It? when units are in several places ("Mixed")? Units already on another NC: allow or warn?
- Impact: + Serial Numbers on each lot row picks from that lot's ERP units (search, scan, filter by where); Quantity becomes the count. Disposition (board 14): each disposition has Type on the left and a tickable table of this NC's units on the right; a unit taken by another disposition is greyed with its type; Units is the number ticked.
- Disposition and units, held for later discussion (Lou, 29 Nov): units are picked once, at Impact; Disposition does not pick them again. A lot with one type: every unit takes that type, shown read-only ("Units: CF3-2611-0131 – 0135 (5)"). Only a split asks which units go to which row (tick units instead of typing a quantity); this replaces the board 14 side table. On signing, each NC Unit gets its Disposition__c and Disposition_Type__c; the ERP units (Lot_Unit__c) are not touched, since the ERP owns the unit's state. Optional: flag units CQ has scrapped while the ERP still shows them In Finished Goods, as a reminder to post the scrap in the ERP.
- Board 16 (Lou, 29 Nov; mockup, not built): Dispose by Lot without the CQ.AI line, signing note only "By signing, you confirm: Completing Disposition." (password sentence and the paragraph under the card dropped, Disposition only), Sign the Disposition at the top of the right column.

## Workspace layout pattern from Implement (Lou, 29 Nov; boards 17 and 18)
Implement now has: the header and page card full width like every workspace; the content in a centred column, 80% of the card (full width under 900px); each section (Containment, Disposition, Corrections) in a light grey card with a 16px title, a Complete or Pending tag and its count; a darker blue-grey table header; Reassign before the main button; no stat tiles (Overdue and To Verify as tags only when above 0). Page-local in cqImplementWorkspace.css. If Lou wants the other workspaces to match, mock one with a step rail first, then move the classes (.inner, .seccard, .sechead, .cnt) into cqStyles.
- **Section cards in cqStyles (Lou, 29 Nov: the cqStyles hold is lifted for these).** `.cq-sec` (grey card; `.first` for the first on a step),
  `.cq-sec-head` (16px title, soft pill tag, `.cq-sec-count`), white tables under a `--cq-sec-th` header, `.cq-step-instr` (black 14px
  instruction under the step title) and `.cq-pill.soft.ready` (blue tag). Implement and Triage use them; Disposition and Investigation
  will as they move to the new design. Other page-local pieces waiting on cqStyles are still listed above.
- **Footer Back as a text link (Lou, 29 Nov: liked the mockups' "← Back", to discuss later).** The mockups draw Back as a blue
  "← Back" link at the left with the named button at the right; the live footer has More Details at the left and the round
  Back / Next arrows at the right. Not now.
- **Next Steps on a repeat problem (board 25, Lou picked Option A, 29 Nov; waiting for "build it"):** Field Action Review,
  Disposition and Investigation three across; CAPA as a full-width amber strip at the bottom of the Decisions card
  (suggestion left, choices right, what each does with links to the earlier NC and CAPA under them); count 3 of 3.

## Complaint roles (Lou, 7 Dec 2026)

Decided: each role is a group (a queue) that people pick work from. Start with these roles and change them as needed.

| Role | Does |
|---|---|
| Reporter (anyone: customer service, sales, field) | Creates the complaint with the Report a Complaint popup (+ on the Complaints card) |
| Complaint Coordinator | Triage (Review, Decide, Assign and Finish); owns the complaint to closure |
| Quality Engineer | Product History Review |
| Investigator | Investigation |
| Regulatory Affairs | Decision trees (FDA, EU vigilance, any other) and regulatory reports |
| Field Action Reviewer / committee | Field Action Review, when sent |
| Customer Service | Respond to the customer |
| Closure Reviewer | Closure review, when required (CQ: never the owner) |

Related decisions, same day:
- The popup is our Draft. Create should submit the complaint straight to Triage (CQ activity code `submit`); finishing triage is CQ's `takeownershipandinitiate` (In Progress). Not built yet.
- A complaint made from Quality Home is a Complaint (Resolution set at Create); triage picks the type.
- Triage is 3 steps (mockup "Create a Complaint Mockup", boards Triage 1-3). Step 3 lists one row per CQ Complaint Step on the complaint (dynamic), each assigned to a person or queue (Complaint Step: Assignee / Assignee/Queue).
- One generic Decision Tree workspace for any CQ decision tree (CQ: Task Question -> Answer Option -> Next Question; per complaint Decision Tree + DT Answer; Reportable result).
- Org today has one complaint queue: CQ Complaints Default Queue (Complaint, PHR, Investigation, Complaint Regulatory, Task). The role queues do not exist yet.
- Triage built (7 Dec 2026): CqComplaintTriage + c-cq-complaint-triage, shown by the complaint workspace while Stage = Triage. Popup Create now submits (CQ `submit`); finish runs `takeownershipandinitiate`. Tried on COM-0000000037 by REST (CQ cleared the Description on insert: the popup now puts it back). Test complaint for Lou: COM-0000000038. Not yet: the Inbox does not list Triage complaints owned by a queue; the popup's done screen still says "in your Inbox".

## Training (Lou, 7 Dec 2026; not started)
Large; built one piece at a time. Everything known so far, the decisions, the modes and the order are in docs/training.md.

## Controlled documents: PDFs (Lou, 7 Dec 2026)
- A document whose main file is a PDF works with the binder viewer as it is (tested with SOP-PDF-001[001], made in dev on 7 Dec).
- CQ's own PDF copy (Secondary Content = Auto) has never produced a PDF in dev. If we turn it on from our screens, we must also set
  Secondary Format Setting (CQ_Portrait, CQ_Landscape or CQ_Landscape_11x17): Auto with that left empty makes CQ fail on Submit with
  "Attempt to de-reference a null object" (found on PROC-000001[002], 7 Dec; put back to Disabled).
- Binder thumbnail: a LightningModal cannot navigate, so c-cq-binder-folder closes with { fileId } and c-cq-binders opens the viewer.
- Lou, 7 Dec: leave CQ's PDF copy as it is in dev; test it again in another org.

## Complaints in the Inbox (Lou, 7 Dec 2026)
- My Records splits In Progress by open step: Product History Review, Investigation, and Other (every Decision Tree step and any other kind; the row names the step). Both buttons still open the complaint page, which cannot open on a chosen step yet.
- The 8 old Draft complaints in dev (COM-0000000002, 008-013, 030) were submitted to Triage on 7 Dec, so there is triage work to try.
- CQ's complaint flow submits one complaint per save: submitting several in one update fails ("Expected only one CQTaskRequest"). Any bulk submit must go one at a time.

## Complaints after triage (Lou, 8 Dec 2026; mockup "Create a Complaint Mockup", boards Owner Overview and Verification)
- Owner page after triage: Overview (one row per CQ step: assignee, status, due, Open, Reassign; the owner can work any step),
  Respond to Customer, Verification (verify or send back each finished step, then Close at the bottom, as for NCs).
- Every step must be complete before In Progress -> Verification: our screens, plus a guard (trigger) for CQ's own Complete.
  COM-0000000032-034 reached Verification with Draft steps through CQ's Complete (3 Dec), so CQ alone does not stop it.
  Open question: does Send Back from Verification take the complaint back to In Progress?
- Verification here is a check that the steps were done and agree; effectiveness belongs to a CAPA opened from the Investigation.
- Corrections (fixes for this complaint) are extra steps: + Add a Correction at triage (Assign and Finish) and on the Overview.
  They use the org's own Complaint Management Step templates of Task Type "Task", listed by their names; none: a line for the admin.
- CQ Task template "Correction" (a4kW4000000hR9pIAE) made in dev for testing: Complaint Management Step, Task, Step 1, 5 days,
  INACTIVE, because CQ seems to add every active step template to every new complaint (not yet tested).
- Later (Lou, 8 Dec): a setup or pre-deploy script that creates the CQ Task templates we rely on (Correction first) when an org
  has none, since templates are records and cannot ship in the package. Active or inactive: decide after testing how CQ adds them.
- Finish Triage is signed when CQ's policy asks (action takeownershipandinitiate) and checks only what it needs, because CQ's
  move out of triage uses most of the 100-query limit (hit 101 on COM-0000000002 before the change).
- A complaint code must have Type = Complaint Code, or CQ refuses the Investigation it creates at Finish Triage ("Defect Code
  does not match filter criteria"). Intermittent Power Loss and Balloon Failed to Deflate were fixed in dev on 8 Dec.
  Idea: warn on triage Review when the complaint's code is not a Complaint Code.
- Built (8 Dec, dev): the workspace after triage is Overview / Respond to Customer / Verification (c-cq-complaint-steps, the same
  table on both; CqComplaintSteps). Verify is our own signed action (verifystep; Lou chose it over CQ's Step Review, which needs
  Review Required on the template); the verification is a Record Activity row, since CQ locks a complete step. Send Back runs
  CQ's own Redo (invocable SQX_Complaint_Task_Redo). Close waits for every step verified and the reply. Not yet tried in dev on a
  complaint whose steps are all complete (none exists): Redo's effect on the stage is unchecked.
- Escalate to CAPA on a complaint (Lou, 8 Dec): mockup first. Few CAPAs: link to an existing one first, Not Needed with a reason,
  Request a New CAPA as the rare path (approved by a CAPA owner). The strip on the Overview, the decision shown again on Verification.
  Unchecked: whether CQ's CAPA Escalation checkbox creates a CAPA by itself.
- Source case on close: leave, log, or close it too. Not decided.
- Built (8 Dec, dev): the decision tree step (FDA) runs inside the complaint workspace (c-cq-decision-tree, CqDecisionTree):
  CQ's own questions, branching and outcomes, two to a row, CQ.AI suggestions by rule, saved the way CQ's "Run Decision Tree"
  flow saves (Question Responses, CQ's helper for the answers, Decision Tree + Answers Saved, step activity rundecisiontree).
  Checked with a rollback-only test on COM-0000000036's FDA step: Not Reportable completes the step; Reportable also makes CQ
  create "US:30-Day MDR". CQ's own save action (CQUI_Decision_Tree_Action_Processor) is not callable from our code.
  Not yet tried on a real complaint in the UI: no complaint outside Triage has an open FDA step in dev.
- Correction steps (CQ Task type "Task") have no page yet: next after the decision tree.

## Demo Guide (Lou, 8 Dec 2026)
- Proof of concept built in dev: tab "Demo Guide" (CQ_Demo_Guide, LWC cqDemoGuide, Apex CqDemoGuide). Processes (Complaints,
  Nonconformance, Quality Home and Inbox) with use-case cards: story, talking points, Start Demo. A card names its record by
  number; CqDemoGuide finds it in this org with its stage now, and the card warns when the record has moved past the stage the
  demo expects (reset it). Start Demo opens the record at the right step (c__step=triage for a complaint in Triage, c__part for an
  NC's Disposition/Investigate side) or a page (Inbox views, Report a Nonconformance, Quality Home).
- If wanted for every org: move the use cases from the component into a list each org keeps (custom metadata or a small object),
  with the record as a lookup plus its number as the fallback; and decide how demo records are reset (button or script).
- The talking points are Claude's drafts from what was built; demoers should rewrite them.

## Verify from Quality Home and the Inbox (Lou, 8 Dec 2026)
- Built in dev: CqVerifyInbox.mine() lists the complete, not yet verified steps on the complaints you own in Verification.
  Quality Home: a third tab, Verify Complaint, on the Waiting for You card; one row per step with Verify (signs in a popup
  when CQ's policy asks, CqComplaintSteps.verify) and Send Back (reason, CQ's Redo). Inbox: a view, Waiting for
  Verification (Complaints process); Verify opens the complaint, which lands on its Verification page.
- Not yet: the pin for Waiting for Verification (CqTriageInbox.pinView does not know the view); CqVerifyInboxTest only covers
  the empty case (a complaint in Verification needs CQ's own flow to set up).
