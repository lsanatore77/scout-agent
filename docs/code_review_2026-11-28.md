# Code Review: PHR_Agent_Project, branch `workspace-framework`

Reviewer: independent, read-only review (no org calls, no tests run, no files changed). Date: 28 Nov 2026.
Scope: `force-app/main/default` (128 Apex classes + 87 test classes, 23 triggers, 56 LWCs, 1 Aura, 4 VF pages, permission sets, credentials). Deep pass on the NC workspaces and the pieces Complaints will copy.

## 1. Summary

- **Overall:** the NC code is in good shape at the record level. It is consistently `with sharing`, SOQL is `WITH USER_MODE`, DML is `as user`, errors are mostly turned into plain-language `AuraHandledException`s, and every `without sharing` use in NC code is narrow and has a written reason. The e-signature design (CqEsign, a gateway, per-object Signable) is clean. The older Field Action and PHR modules do not follow the same standard.
- **Biggest risks:** (1) **42 of the classes LWCs call are granted in no permission set**, so the NC workspaces only work for admins; (2) the **NC Close button is live** although the backlog records that it does not close the NC, and it still leaves a signature row behind; (3) the **report and PDF controllers run `without sharing` and read any Complaint id from the URL**; (4) the **Field Action module skips CRUD/FLS checks** on all its `@AuraEnabled` paths; (5) **All Quality Records (CqRecordFinder) runs COUNT() over 6 objects with leading-wildcard searches**, which will hit limits as data grows; (6) the e-signature bridge accepts "CQ already recorded it" based only on a row count, **before** it validates the token.
- **Before Complaints:** pull the duplicated pieces into shared code: sign-then-save, the NC header read, three different pickers, about 30 copies of the error helper, three containment creators, four "repeat or duplicate" rules and four `isAdmin` checks. Also add permission-based tests, which no NC test has (0 `System.runAs` in NC tests).
- **Counts:** Tier 1: 8 · Tier 2: 13 · Tier 3: 16 · Tier 4: 12 areas checked and fine.

---

## 2. Findings

### Tier 1: Must fix

**T1-01 Most classes the LWCs call are granted in no permission set (Confirmed)**
- Files: `permissionsets/*.permissionset-meta.xml`. Checked against every `@salesforce/apex/...` import in `lwc/` and `aura/`.
- What is wrong: 42 Apex classes that LWCs import are not in any permission set's `classAccesses`, including CqTriageController, CqTriageAssistant, CqTriageImpact, CqTriageNext, CqTriageLinks, CqTriageRisk, CqTriageRepeat, CqTriageDraft, CqTriagePhoto, CqImplementWorkspace, CqCorrectionWorkspace, **CqInvestigationCause** (Find the Cause, which `CQAI_Can_Investigate` does not include), CqRecordFinder, CqLotSearch, CqWsSettings (wired by **every** cqWsShell), CqAuditTrail, AskCqService/AskCqAgents/AskCqWorkspaceController, every CqFieldAction* class, CqEvent*, CqIntakeChat and PhrQmsPanelController. `Field_Actions_User` grants no classes at all. `docs/permissions_log.md` lists the "CQ.AI Base" and "CQ.AI Quality (NC)" sets as "To build".
- Failure scenario: a quality engineer without Modify All Data / Author Apex opens an NC in Triage and sees "You do not have access to the Apex class named 'CqTriageController'". An investigator who has CQ.AI Can Investigate opens the Hypotheses step and it fails on CqInvestigationCause. Every workspace header calls CqWsSettings.get, so the wire errors too.
- Fix: build the Base and NC permission sets from the import list (scratch list: `apex_imports.txt`). Add a CI check that fails when an imported class is not granted in any permission set.

**T1-02 The NC Close action is live, although it is known not to close the NC (Confirmed)**
- Files: `classes/CqImplementWorkspace.cls:258-295` (close), `:76` (canClose), `lwc/cqImplementWorkspace/cqImplementWorkspace.js:329`, `.html:70-127`. `docs/backlog.md:231` records "BUG ... saves but does not close ... Do not use our Close".
- What is wrong: the UI shows Close whenever the NC is Complete and the user owns it. `close()` signs first (CqEsign.sign writes an NC Record Activity "E-Signature" row with action `close`), then saves Resolution and Closure Comment. When CQ does not close, the method returns `"... was saved, but CQ did not close it."` and **does not roll back**. `completeContainment()` (`:174-207`) has the same "saved but not completed" path.
- Failure scenario: the owner types their password and clicks Close. The audit trail now holds a "closed as Effective" e-signature and the closing summary, but the NC is still open in Verification. In a 21 CFR Part 11 context, that is a signature for an event that did not happen.
- Fix: hide or disable Close until the CQ close sequence is replicated. In `close()` and `completeContainment()`, roll back to the savepoint (signature included) whenever the post-save status is not the expected one, and throw.

**T1-03 Report and PDF controllers run without sharing and read any Complaint id from the URL (Confirmed)**
- Files: `classes/ComplaintReportPDFController.cls:25,171-186`, `PhrLeadReportController.cls:17,92-101`, `PhrReportData.cls:9`, `PhrReportRenderer.cls:18`, `AssociatedItemsReportAction.cls:37` (global, invocable), `GenerateAssociatedItemsReportAction.cls:20`. `PHR_Lead_Access` grants page `PhrLeadReportPDF` (`permissionsets/PHR_Lead_Access.permissionset-meta.xml:52`).
- What is wrong: `id` comes from `ApexPages.currentPage().getParameters()`, and the class reads the complaint, its part, BOM, NCs, CAPAs, change orders, inspections and investigation text in system mode. There is no `UserRecordAccess` check and no comment in the code explaining why. `permissions_log.md` only says "Review before release".
- Failure scenario: a user with the PHR Lead Access set opens `/apex/PhrLeadReportPDF?id=<any complaint id>` (or the ComplaintInvestigationReportPDF page) and gets a PDF of a complaint they cannot open in the UI, including linked NC and CAPA titles. Agentforce invoking `AssociatedItemsReportAction` returns the same data to any agent user.
- Fix: change to `with sharing` / `inherited sharing` with user-mode queries. If system mode is really needed, check `UserRecordAccess.HasReadAccess` for the complaint first and document the reason in the class header.

**T1-04 The Field Action module (and a few others) skip CRUD/FLS on @AuraEnabled paths (Confirmed)**
- Files (system-mode SOQL / total SOQL): CqFieldActionScope 27/27, CqFieldActionCases 24/24, CqFieldActionRecovery 16/16, CqFieldActionReview 15/16, CqFarChecklist 14/14, CqFieldActionStrategy 11/11, CqFarCommittee 8/8, CqFieldActionTasks 8/8, CqFieldActionNumbers 8/8, CqFieldActionNotify 4/4, CqFieldActionLots 4/4, CqLotStock 3/3, PhrQmsPanelController 18/18, CqTriageInbox 11/11, CqApprovals 3/3, AskCqWorkspaceController 13/15, CqEventIntake 11/13. DML is plain `insert/update` in the same classes. Example: `CqFieldActionScope.cls:492-498` `saveLot` does a query and an update with no user mode. `AskCqWorkspaceController.cls:263,349` updates PHR answers in system mode.
- What is wrong: these classes are `with sharing`, so record access holds, but object and field permissions are not enforced. That breaks the stated standard and `OVERVIEW.md` ("SOQL uses WITH USER_MODE").
- Failure scenario: a user whose permission set makes `Field_Action_Lot__c.Units_On_Hand__c` read-only can still change it from the Scope step. A user without read on a CQ field sees it in the Triage Inbox or PHR panel.
- Fix: apply the NC module's pattern (`WITH USER_MODE`, `as user`, catch `SecurityException` and return `CqSave.DENIED`) module by module. Mark any deliberate system-mode read (for example queue membership in CqTriageInbox) with a comment.

**T1-05 CqRecordFinder counts and searches 6 objects with leading-wildcard LIKE on every search (Plausible)**
- Files: `classes/CqRecordFinder.cls:50-75` (loop over KINDS: `countQueryWithBinds` plus `queryWithBinds` per type), `:84-91` (`LIKE '%term%'` on Name, title, lot and `Part__r.Part_Number__c`).
- What is wrong: the All view runs 6 `COUNT()` queries with no selective filter, plus up to 6 row queries, on every debounced keystroke (`cqRecordFinder.js:88`). The rows `COUNT()` counts go toward the 50,000 query-row limit. A `LimitException` cannot be caught, so the `try/catch` at `:70` does not help. Leading-wildcard and cross-object LIKE are non-selective on large tables. Separately, `catch (Exception e) { n = 0; }` hides real errors (for example a mistyped field) as "0 records".
- Failure scenario: once NCs, complaints, CAPAs, audits, documents and training sessions together pass about 50k rows (training sessions grow fast), opening Find shows a generic error for everyone. Before that, searches slow down or time out.
- Fix: count only the selected type, or use `COUNT()` with `LIMIT 1000` and show "1000+". Require 2 or more characters and search by prefix (or use SOSL). Log the caught exception and show it to admins.

**T1-06 The e-signature bridge treats a row-count increase as "CQ recorded it" before it validates the token (Plausible)**
- Files: `classes/CqEsigBridge.cls:51-66`, `CqNcSignable.cls:15-17` (counts **all** NC Record Activity rows, not only E-Signature rows), `CqContainmentSignable.cls:17-20` (counts all of the parent NC's activity rows).
- What is wrong: the code takes `before = signatureCount()`, calls `validateEsig`, then `if (signatureCount() > before) return;`, and only after that calls `isTokenValid(token)`. Any new activity row on the NC between the two counts, whether written by CQ during validation or committed by another user's concurrent action on the same NC, passes the check without validating the token. The code expects `validateEsig` might return without throwing (it checks for a blank token), so it is not certain that a bad password always throws.
- Failure scenario: a dispositioner mistypes the password while a colleague saves something on the same NC that writes an activity row. The disposition completes as "signed".
- Fix: validate the token first, always. Count only `Type_of_Activity__c = 'E-Signature'` rows for this action created by this user after a captured timestamp.

**T1-07 Report a Nonconformance sends files up to 3 MB through Apex as base64 (Plausible)**
- Files: `lwc/cqNcReportModal/cqNcReportModal.js:12,291-295`, `classes/CqNcReport.cls:359-367` (`attachFile`).
- What is wrong: a 3 MB file becomes about 4 MB of base64 text plus a 3 MB Blob on the heap (synchronous limit 6 MB), and the Aura request payload is also about 4 MB. A heap-limit error cannot be caught, so the friendly message at `:365` never shows. Upload runs after the NC has already been created.
- Failure scenario: a reporter attaches a 2.5 to 3 MB phone photo or PDF. The NC is created, the attach fails with a generic error, and the reporter cannot tell whether the NC exists.
- Fix: upload with `lightning-file-upload` / `ContentVersion` from the client (no Apex heap), or cap at about 1.5 MB and shrink images as cqTriageGlance already does.

**T1-08 Ask CQ: the client chooses the agent and session path, and answers come from the integration user's data (Plausible)**
- Files: `classes/AskCqService.cls:30-50` (`agentId` from the client, concatenated into `/agents/{agentId}/sessions`), `:66-70,79-82` (`sessionId` from the client, concatenated into the path), `:36` `bypassUser=false`. Header comment: the External Credential uses client credentials.
- What is wrong: with a client-credentials named credential, the Agent API session runs as the External Client App's run-as user, not the person asking, so the agent's record actions see what that user sees. Any user with access to the class can name any agent id. Path segments are not validated (no Id or UUID check).
- Failure scenario: a user with limited sharing asks "what NCs are open on part X" and the answer lists NCs they cannot open.
- Fix: validate `agentId` as an Id from an allow-list (CQAI_Quality, CQAI_Field_Action, PHR_Agent) and `sessionId` as a UUID. Confirm in the org which user the agent runs as, and if it is the integration user, document it and keep the agent's actions to the record on screen (or move to a per-user flow).

### Tier 2: Fix before Complaints

**T2-01 `isAdmin` is copied 4 times and checks only the profile (Confirmed)**
- Files: `CqTriageInbox.cls:401-405` (also used by CqApprovals:103), `CqImplementWorkspace.cls:366-371`, `CqFarCommittee.cls:48-51`, `CqFieldActionClose.cls:57-60`. The client side uses `@salesforce/userPermission/ModifyAllData` (`cqNcWorkspaces.js:5`).
- What is wrong: Modify All Data granted through a permission set is ignored on the server but counted in the browser.
- Failure scenario: an admin whose Modify All Data comes from a permission set sees both NC workspaces, but gets "Only the owner can reassign this NC" or "Only the NC owner can close", and does not see every queue in the inbox.
- Fix: one `CqAccess.isAdmin()` that checks `PermissionSetAssignment` where `PermissionSet.PermissionsModifyAllData = true` (this covers profiles too), cached per transaction.

**T2-02 The owner-only rule is enforced in Implement but not in Triage, Disposition or Investigation (Confirmed)**
- Files: `CqTriageNext.cls:194` (completeTriage gives a queue-owned NC to whoever completes it, skipping the Take Ownership checks: queue membership and CQ Can Own NC, `CqTriageInbox.cls:315-338`), `CqDispositionWorkspace.cls:407` (no owner or stage check), `CqTriageController.cls:170` (setFieldAction), `CqTriageImpact` saveLot/addContainment. Implement and Correction do check (`isOwner`, `refuseUnlessMine`).
- Failure scenario: any user with edit access (CQ shares, admins) can finish triage on an NC still in the queue and become its owner without Can Own NC. CQ's Qualified Owner rule may then refuse partway, leaving a partial triage (also noted in backlog).
- Fix: put one server-side guard in a shared helper (`CqNcGuard.requireOwner(nc)` / `requireStage`) and call it from every NC write. Complaints will need the same guard.

**T2-03 Sign-then-save is copied 7 times, and each Signable has its own static label (Confirmed)**
- Files: `CqCorrectionWorkspace.cls:121-145` (act), `CqImplementWorkspace.cls:174-207,223-255,258-295`, `CqDispositionWorkspace.cls:438-490`, `CqInvestigationWorkspace.cls:247-300`, plus FA closure. Signables `CqNcSignable`, `CqActionSignable`, `CqContainmentSignable`, `CqFaSignable` and `CqFarSignable` repeat the same row-building code and the same `VERIFIED = 'Password (CQ)'` constant. Each caller sets `CqXxxSignable.signing = ...` and so has to know which class signs.
- Why it matters: Complaints will add a sixth Signable and more copies of the savepoint, sign, update, rollback, `DmlException` / `SecurityException` block. One copy has already drifted (T1-02: no rollback when CQ ignores the change).
- Fix: `CqEsign.signAndSave(recordId, action, label, comment, password, List<SObject> changes, Callable verify)` owns the savepoint, the label, the DML and the rollback. Pass the label through the gateway instead of a static. Put a base class behind the Signables.

**T2-04 Three different pickers for lots and parts (Confirmed)**
- Files: `lwc/cqLotPicker` and `lwc/cqPartPicker` (the same 103-line file with different Apex: no arrow keys, Enter takes the first row, click on a `div role=option`, no input label); `lwc/cqNcLotPicker` (arrow keys, `aria-selected`, mousedown pick, "use as typed" row); plus the `@` mention list in `cqNcReportModal`.
- Why it matters: Complaints needs part and lot pickers, and three models already behave differently (keyboard, events: `change` with detail vs a bubbling `input`).
- Fix: one `cqPicker` combobox (keyboard, `aria-activedescendant`, a positioned list, an optional "use typed") driven by a fetch function. Make lot and part thin wrappers.

**T2-05 Each workspace reads and shows the NC header its own way (Confirmed)**
- Apex: separate `nc()` / `load()` readers in `CqImplementWorkspace.cls:378-385`, `CqTriageImpact.cls:259-267`, `CqTriageController.cls:205-215`, CqDispositionWorkspace.getView, CqCorrectionWorkspace, CqInvestigationWorkspace. LWC: `headerFields` built differently in `cqTriageAssistant.js:290`, `cqDispositionWorkspace.js:101`, `cqInvestigationWorkspace.js:125`, `cqImplementWorkspace.js:85` (Part and Lot merged, no part link) and `cqCorrectionWorkspace.js:56`.
- Failure scenario: the header changes from stage to stage (Title, Type and Severity in Triage; Root Cause and Owner in Implement; a Part link in some stages only). Complaints will copy whichever one it starts from.
- Fix: a shared `CqRecordHeader` (Apex: object, number, title, part, lot +N, owner, stage, due) plus a header-fields builder used by cqWsShell. Each workspace adds only its stage-specific field.

**T2-06 Containment creation lives in 3 places (Confirmed)**
- Files: `CqTriageAssistant.cls:50-75` (bulk, default 1-day due, assigned to the triager, errors caught as `e.getMessage()`), `CqTriageImpact.cls` addContainment (`:153-175`, with Lot and assignee, `CqSave` errors), and `CqTriageContainment.cls` (dead, see Appendix A).
- Fix: one `CqContainments.create(ncId, lotId, title, description, due, assignee)`. Delete CqTriageContainment.

**T2-07 Four different "repeat" and "duplicate" rules (Confirmed)**
- Files: `CqTriageInbox.cls:262-306` (any other NC on the part in 90 days is shown as "Repeat on this part"), `CqTriageRepeat.cls` (a recurrence after a closed CAPA, ranked by the PHR model), `CqTriageController.cls:54-71` (sameLot / complaints), `CqNcReport.duplicates` (`:84`). `REPEAT_DAYS = 90` is declared in CqTriageController:7, CqTriageInbox:25 and CqFieldActionReview:8.
- Failure scenario: the inbox marks an NC "Repeat on this part", the triager opens it, and Triage reports no repeat (a different rule). Users stop trusting the flag.
- Fix: one `CqSignals.duplicatesOnLot` / `repeatsOnPart` service with named rules, and rename the inbox flag (for example "Other NCs on this part").

**T2-08 Error handling is copied in about 30 LWCs and is not consistent (Confirmed)**
- Files: `msg(e)` / `errText(e)` / inline `e.body.message` in 33 components (for example `cqTriageInbox.js:212`, `cqQmHome.js:177`, `cqMoreDetails.js:232`, `cqTriageWorkspace.js:19`). None handles the array-shaped `body` that UI API wires return. `cqWsShell.html:85` shows errors in a `div` without `role="alert"`. On the Apex side, `CqTriageController.setFieldAction` (`:170-200`) and `AskCqService` (`:110`, a custom exception carrying the response body) let raw exceptions through, while NC code elsewhere uses `CqSave.why`.
- Fix: a `c/cqErrors` module (`reduceErrors`) imported everywhere, `role="alert"` on the shell error, and `CqSave.why` wrapping in every `@AuraEnabled` write.

**T2-09 Loading states are inconsistent (Confirmed)**
- cqTriageWorkspace, cqDispositionWorkspace, cqImplementWorkspace and cqCorrectionWorkspace render nothing until `getView` returns (`if:true={ready}`, no placeholder). Investigation, Inbox, Finder and QM Home show a loading line.
- Fix: the shell (or one `cqWsLoading` snippet) owns the first-load state, so every copied workspace gets it for free.

**T2-10 NC tests have no permission tests, untested classes, and pass silently when the org lacks setup (Confirmed)**
- No NC test uses `System.runAs` (0 in CqTriage*, CqDisposition*, CqInvestigation*, CqImplement*, CqCorrection*, CqNc*, CqRecordFinder, CqLotSearch). User mode is therefore never exercised against a non-admin.
- Untested: **CqTriageController** (216 lines, the triage glance), **CqTriageAssistant**, **CqTriageLinks**, **CqActionSignable**, **CqContainmentSignable**, **AskCqWorkspaceController** (472 lines). See Appendix B.
- Silent passes: 19 early `return`s when setup fails (for example `CqTriageInboxTest.cls:23,44,66,79,142` return when the org has no NC queue; `CqImplementWorkspaceTest.cls:81` returns when CQ refuses the action). In a clean packaging org these tests assert nothing.
- Triggers off: `CqNcAutoTriage.cls:31` and `CqNcLots.cls:25` disable themselves in every other test, so CqNcReport + auto-triage + lot sync are never tested together.
- Fix: create the queue in test setup (Group + QueueSobject), replace the early returns with `Assert.fail`, add a runAs test per workspace with a minimal user, and add one end-to-end test with both triggers on.

**T2-11 "Shared" pieces carry NC or FA assumptions and org-only dependencies (Confirmed)**
- `cqWsShell.js:29,37`: default placeholder "Ask about this review…" and `reopenLabel` "Reopen Review" are Field Action Review wording.
- `CqNcSignable.cls:23-25` reads `Field_Action_Settings__c.Demo_Mode__c`, so NC signatures depend on Field Action settings.
- `CqLotSearch.lotsFor` (`:19-27`) calls `CqTriageImpact.getImpact`, which runs the whole lot-suggestion engine (up to 500 lots + 500 complaints) only to list lots. Complaints cannot reuse it without an NC.
- `cqNcWorkspaces.js:7` hard-codes the workspace tag names.
- Agent names are hard-coded in workspace templates (`agent-name="CQAI_Quality"` ×5, `CQAI_Field_Action` ×3). The agents, the `Ask_CQ` external credential, the `Ask_CQ_Agent_API` named credential and the NC record page that holds the workspaces (CQEA_NC_Record_Page1) are **not in source**, so a fresh org gets no Ask CQ.AI and no NC workspaces on the page. That conflicts with "works with no configuration".
- Fix: neutral shell defaults, a Signable base that reads a generic CQ.AI setting, a `CqLotSearch.forPart(partId, excludeLots)` without Impact, and put the agents, credentials and the NC flexipage in source (or document them as install steps).

**T2-12 CqLotStatus runs without sharing with no stated reason, and its output reaches @AuraEnabled screens (Plausible)**
- Files: `CqLotStatus.cls:31` (the header explains the rules but not the sharing choice). `outlook()` is called from `CqFieldActionRecovery.cls:216` and `CqFieldActionStrategy.cls:151`. `explain()` is called from `CqLotRecord.cls:322`.
- Failure scenario: a Field Action user sees "held by NC-000180 · 5 of 5 units left" for an NC they cannot open.
- Fix: document why trigger-side system mode is needed, and filter `Outlook`/`Say` text through the caller's access (or run the read part with `inherited sharing`).

**T2-13 CqSignalJob can be run by any user with class access, and the result depends on who runs it (Plausible)**
- Files: `CqSignalJob.cls:15-33` (global `@RestResource` POST and `@AuraEnabled run()`, `with sharing`), about 20 queries with `LIMIT 5000` each.
- Failure scenario: a user with narrow sharing triggers a run. Signals built from records they cannot see "fade" and are updated for everyone. As a scheduled synchronous job, 12+ queries at 5,000 rows each can pass the 50k row limit.
- Fix: make it a Queueable or Batch that runs as the scheduler, drop `@AuraEnabled` (it is unused), and restrict the REST endpoint to the admin set.

### Tier 3: Clean up when convenient

- **T3-01 Dead code**: see Appendix A (CqTriageContainment, 12 unused `@AuraEnabled` methods, cqEventIntakeChat, the unused getters in cqInvestigationCause). (Confirmed for repo references.)
- **T3-02 Swallowed trigger failures**: `CqNcAutoTriage.cls:38-43` and `CqNcLots.cls:54-58,80` only `System.debug`. An NC that fails to route stays in Draft and nobody is told. Post to the NC feed or create a task for the creator. (Confirmed)
- **T3-03 Test hooks in production code**: `Test.isRunningTest()` in `CqNcAutoTriage.cls:31`, `CqNcLots.cls:25`, `AskCqService.cls:91`, `GenerateAssociatedItemsReportAction.cls:86`, and `@TestVisible` overrides that stand in for queue membership and Can Own NC (`CqTriageInbox.cls:28-33`), so the real membership code is untested. (Confirmed)
- **T3-04 Stale triage text**: `CqTriageController.cls:106-107` always adds "Hold status: Not known (no ERP connection)" and the gap "No ERP or MES connection", although Lot Shipment, Lot Stock and CqLotStatus (Release Status) now exist. (Plausible)
- **T3-05 Partial triage**: `CqTriageNext.cls:196-240` still creates draft dispositions when CQ refused the move to Disposition/Investigate (`d.moved = false`), leaving drafts on an NC still in Triage. (Confirmed)
- **T3-06 DML in a loop**: `CqInvestigationWorkspace.cls:279-284` runs one `update` per open investigation tool. Bulk it if CQ accepts it. (Confirmed)
- **T3-07 Two triggers on the NC object** (`triggers/CqNcAutoTriage.trigger`, `CqNcLots.trigger`), both after insert. Their order is not guaranteed (it is harmless today). Merge into one NC trigger. (Confirmed)
- **T3-08 `CqNcReport.attachFile` accepts any recordId** (`:359`). Restrict it to the NC just created or merged. (Confirmed)
- **T3-09 Accessibility**:
  - The Triage Inbox view picker options have `tabindex=0` but only `onclick`. Enter and Space do nothing (`cqTriageInbox.html:22`, `.js:87`), so keyboard users cannot switch to My NCs or Find.
  - "Not Relevant" is an `<a>` without `href`, so it is not focusable (`cqInvestigationWorkspace.html:257,304`).
  - The cqLotPicker and cqPartPicker inputs have no label, no arrow keys and no `aria-activedescendant`.
  - The shell error has no live region.
  - cqSignSeat refuses pasted or auto-filled passwords (`cqSignSeat.js:105-120`), which blocks password-manager users (WCAG 2.2 3.3.8). Confirm this is a policy decision.

  (Confirmed)
- **T3-10 Dev-only e-signature test in source**: `classes/CqEsigTest.cls` with pages `CqEsigTest` and `CqEsigCallback` (marked "remove before release" in permissions_log). (Confirmed)
- **T3-11 Duplicate source tree**: `packages/cq-mobile-intake/force-app` holds copies of 8 intake classes, their tests and LWCs (identical today). They will drift; generate them from the main tree only (scripts/build_mobile_intake_package.py already exists). (Confirmed)
- **T3-12 Hard-coded names**: `'CQ Nonconformance Default Queue'` (`CqNcAutoTriage.cls:21`), `CQ_Task_Custom_Notification` (`CqImplementWorkspace.cls:26`), `PHR_Agent` (`AskCqService.cls:18`), `NamespacePrefix = 'compliancequest'` (`CqTriageInbox.cls:435`), the FAR due date of +5 days (`CqTriageController.cls:192`), and the agent names in templates. They are reasonable defaults (no IDs, users or emails were found anywhere). Collect them in one constants class or setting. (Confirmed)
- **T3-13 Duplicated page-local CSS** that belongs in cqStyles:
  - `.cq-field input.date { width:170px }` in 5 components (Disposition, Investigation, InvestigationCause, Implement, Correction; Triage uses max-width 200px).
  - `.cq-tbl { table-layout: fixed }`, `.cq-tbl td { overflow-wrap:anywhere }` and `.cq-sr` repeated identically in cqTriageInbox and cqRecordFinder.
  - `.cq-mt16` in two components.
  - `.cq-card-title` and `.cq-ai-card` overridden in 3 to 4 components.
  - Raw hex colours, which ignore themes, in 22 components.

  See Appendix C. (Confirmed)
- **T3-14 Unused LWC members**: `cqInvestigationCause.js:636-638` (`cantSaveRoots`, `saveRootsLabel`, `handleSaveRoots`), already on the backlog. (Confirmed)
- **T3-15 AskCqService errors**: `AskCqException('Agent API ... failed (...): ' + res.getBody())` (`:110`) is not an `AuraHandledException`. Users get a generic "script-thrown exception" while the API response body is kept in the exception (logs). Map status codes to plain messages, as AskClaudeService.failure does. (Confirmed)
- **T3-16 Inconsistent date checks**: `CqDispositionWorkspace.toDate` (`:531-533`) accepts a future Completed On date, while corrections and containments refuse one. Bad input silently becomes today. (Confirmed)

### Tier 4: Looked at and fine

- **NC record access**: every NC Apex class is `with sharing`, NC SOQL is `WITH USER_MODE` (system-mode reads are only ContentDocument/Link, custom metadata, UserRecordAccess and one post-insert re-read) and DML is `as user`. `SecurityException` maps to `CqSave.DENIED`.
- **`without sharing` in NC code is narrow and documented**: `CqNcAutoTriage` (routing to a queue), `CqNcLots` (keeping lots in step), and `CqTriageInbox.Sys` (owner change after the explicit checks, `:445-460`). Each has a written reason.
- **Dynamic SOQL injection**: all 34 dynamic queries checked. Values are bound, object and field names come from constants (CqRecordFinder.KINDS, CqInvestigationCause's object list), and the one string value (stage) uses `escapeSingleQuotes`. No injection found.
- **Secrets**: none in code, metadata, scripts or docs. The Anthropic key is only referenced as `{!$Credential.Anthropic_Claude.ApiKey}`, Ask CQ uses a named credential, and the e-signature password goes straight to CQ and is never stored (only a SHA-256 fingerprint of CQ's token is kept).
- **Hard-coded IDs, users, emails and profiles**: none in Apex or LWC outside tests (scanned for 15/18-character Id patterns, emails, Profile.Name, RecordType names).
- **Governor limits in NC code**: queries are bulk-shaped with `LIMIT`s (200 / 500 / 2000). The two trigger handlers are bulk-safe (one query, one DML). No callouts in loops. The BOM walks (`CqInvestigationChanges.cls:100`, `CqInvestigationHistory.cls:239`) are capped at 5 levels.
- **CqEsign design**: policy unknown means the action is refused; `isSigner` blocks signing for someone else; the gateway interface keeps the CQ package dependency in one class; policies are cached client-side only for display and checked again on the server.
- **CqTriageInbox take ownership**: `FOR UPDATE` lock, a "taken by" message, queue membership and Can Own NC checks.
- **cqRecordFinder client**: debounced, with a sequence guard against stale responses.
- **cqMoreDetails**: generic (any object, layout driven, UI API so FLS and sharing are respected, read-only). A good model for Complaints.
- **cqWsShell**: an event-driven frame with a slot-based layout and the Change Workspace handshake. Apart from T2-11 it is reusable.
- **Tests**: no `SeeAllData`, and every test method has at least one assert (asserts per method are healthy across the NC tests).
- **CSS**: every component `@import`s `c/cqStyles`, and themes are applied via a host class.

---

## Appendix A: Dead-code candidates

Method: (1) grep for every `@salesforce/apex/Class.method` import in `lwc/` and `aura/`; (2) grep for `Class.method` calls in non-test Apex; (3) grep for class names across all metadata (pages, flexipages, tabs, triggers, apps, objects, quick actions, custom metadata); (4) for LWCs, `<c-...>`, `c/...` imports, `c:` Aura use, `lwcComponent` in tabs and flexipages. Test-only references are not counted as use. Agents and record pages that live only in the org cannot be seen from the repo.

**Apex classes with no reference outside tests**
| Class | Note |
| --- | --- |
| CqTriageContainment | `create()` is imported nowhere; replaced by CqTriageImpact.addContainment. **Delete.** |
| CqEsigTest (+ pages CqEsigTest, CqEsigCallback) | Dev only. |
| CqFieldActionAgentContext, FindComplaintForSummary, GenerateDraftInvestigationSummary, PhrLeadAddSelectedAction, PhrMissingDataAction | `@InvocableMethod`, no reference in repo. Probably agent actions defined only in the org: **verify in the org**. |
| CqIntakeSetup, CqFarEsigPolicies, CqSignalJob | Live: run from anonymous Apex, found by CQ by name, and scheduled/REST respectively. Not dead. |

**@AuraEnabled methods no LWC imports and no Apex calls**: AskCqWorkspaceController.acceptSuggestion and .saveAnswer (both also system-mode DML), CqEventLots.getLots, CqFarCommittee.getSign and .getSignFor, CqFieldActionRecovery.saveLot, .addCustomer and .setCustomer, CqFieldActionScope.saveLot, CqSignalJob.run (REST/schedule use only), PhrLeadListController.addLeads, CqTriageContainment.create. (CqIntakeChat.start is called inside its class, so only its `@AuraEnabled` annotation is unneeded.)

**LWCs**
| Component | Note |
| --- | --- |
| cqEventIntakeChat | Exposed, referenced nowhere; OVERVIEW calls cqIntakeConversation the current redesign. Plausibly dead. |
| askCqRecordsDemo | Demo; used only inside askCqWorkspace. |
| Exposed with no in-repo placement: askCqWorkspace, associatedItemsReport, cqCaseResponse, cqCorrectionWorkspace, cqFieldActionManager, cqFieldActionReviewWs, cqFieldActionWorkspace, cqImplementWorkspace, cqIntakeConversation, cqNcWorkspaces, cqTriageWorkspace, phrChecklist, phrLeadLists, phrLeadPackage, phrLeadSelect, phrMissingData, phrQmsRecordsPanel | Placed on record pages in the org via App Builder (those flexipages are not in source). Not dead, but see T2-11. |
| JS members | `cqInvestigationCause.js:636-638`. |

## Appendix B: Classes without a test class

No test references at all: **CqTriageController**, **CqTriageAssistant**, **CqTriageLinks**, **CqActionSignable**, **CqContainmentSignable**, **AskCqWorkspaceController**, CqSignable (interface), AssociatedItemsAssemblyInfo, AssociatedItemsInvestigationInfo, AssociatedItemsLineItemInfo, AssociatedItemsPartInfo, AssociatedItemsRecordInfo and PhrLeadRecord (data holders).

Covered only indirectly through another class's test (no test of their own): CqTriageContainment, CqTriageDraft and CqTriagePhoto (CqTriageHelpersTest), CqTriageRisk (CqTriageRepeatTest), CqNcSignable (CqDispositionWorkspaceTest), CqFaSignable, CqFarSignable, CqAuditTrail (FA tests), CqApprovalBridge, CqApprovalGateway, CqEsigGateway, CqFieldActionLots, CqFieldActionTasks, CqFieldActionProgress, CqFieldActionNumbersJob, CqLotStock, CqLotShipments, CqLotExpiry, CqRichText, ComplaintInvestigationGrounding, FindComplaintForSummary, GenerateDraftInvestigationSummary, SaveDraftInvestigationSummary and the Phr* data and settings classes.

## Appendix C: Page-local CSS overrides by component

Columns: rules in the component CSS / rules with no cq- class (purely page-local) / raw hex or rgba colours (these ignore themes) / cqStyles classes the page restyles.

| Component | Rules | Local-only | Raw colours | cqStyles classes overridden |
| --- | --- | --- | --- | --- |
| **NC and shared** | | | | |
| cqWsShell | 43 | 27 | 2 | cq-box, cq-hl, cq-hl-k, cq-hl-v, cq-rail, cq-ws-foot, cq-ws-main, cq-ws-side (plus .navarrows/.arrow from backlog) |
| cqTriageAssistant | 143 | 104 | 11 | cq-ai-card, cq-card-title, cq-chip, cq-chips, cq-col, cq-field, cq-know, cq-kv, cq-modal, cq-modal-body, cq-msg, cq-note, cq-opts, cq-recur, cq-sub, cq-tbl, cq-tblwrap (incl. `.lotswrap { overflow: visible }`) |
| cqTriageGlance | 44 | 41 | 6 | cq-msg, cq-tile, cq-tiles |
| cqTriageInbox | 37 | 31 | 0 | cq-grouplabel, cq-hl-title, cq-pick-n, cq-tbl (+ .cq-sr duplicate) |
| cqDispositionWorkspace | 52 | 39 | 0 | cq-ai-card, cq-ai-head, cq-card-title, cq-cols, cq-field, cq-msg, cq-note, cq-pcard, cq-prob, cq-strong, cq-tile, cq-tile-v |
| cqInvestigationWorkspace | 113 | 99 | 11 | cq-ai-card, cq-ai-head, cq-card-title, cq-cols, cq-field, cq-msg, cq-pager, cq-pcard, cq-pill, cq-prob, cq-tbl (wc-* What Changed, .capabox/.capatitle) |
| cqInvestigationCause | 122 | 104 | 2 | cq-ai-head, cq-card-title, cq-chip, cq-field, cq-grow |
| cqImplementWorkspace | 49 | 41 | 0 | cq-field, cq-modal, cq-modal-body, cq-modal-head, cq-mt16, cq-statcard-v, cq-step-intro (the -6px intro fix), cq-sub |
| cqCorrectionWorkspace | 22 | 20 | 1 | cq-field, cq-mt16 |
| cqNcReportModal | 36 | 33 | 1 | cq-ai-card, cq-btn-ai, cq-btn-outline, cq-link |
| cqNcLotPicker | 11 | 10 | 0 | cq-pick |
| cqRecordFinder | 17 | 14 | 0 | cq-tbl (+ .cq-sr duplicate) |
| cqMoreDetails | 29 | 23 | 0 | cq-note, cq-strong, cq-sub, cq-tbl, cq-tblwrap |
| cqQmHome | 36 | 32 | 0 | cq-btn-primary, cq-btn-sm (the `.aacts` fix on the backlog), cq-card, cq-pill |
| cqSignSeat | 23 | 20 | 0 | cq-field, cq-pill |
| cqWsChoice / cqWsProblem / cqWsSuggestion / cqWsSource / cqWsTabs | 21 / 10 / 18 / 6 / 7 | 21 / 8 / 11 / 5 / 7 | 1 / 1 / 0 / 0 / 0 | – / cq-tile(s) / cq-ai-eyebrow, cq-ai-verdict, cq-krow, cq-stack, cq-sub / cq-link / – |
| cqAiWhy, cqAuditTrail | 12, 47 | 8, 45 | 0, 0 | cq-pill; cq-modal, cq-modal-back |
| cqNcWorkspaces, cqNcReport, cqTriageWorkspace, cqLotPicker, cqPartPicker, cqNcNewRouter | 0 to 1 | | 0 | – |
| **Field Action** | | | | |
| cqFieldActionWorkspace | 165 | 133 | 4 | cq-rail and cq-hl (draws its own rail, still with checkmarks), cq-ai-eyebrow, cq-ai-verdict, cq-box, cq-field, cq-know, cq-krow, cq-kv-v, cq-label, cq-link, cq-modal, cq-msg, cq-note, cq-stack, cq-step-title, cq-sub, cq-tbl, cq-tblwrap, cq-tile(s) |
| cqFieldActionReviewWs | 108 | 86 | 0 | cq-field, cq-know, cq-kv-v, cq-label, cq-link, cq-modal, cq-msg, cq-note, cq-rchev-btn, cq-sortbtn, cq-step-title, cq-tbl, cq-tblwrap, cq-tile |
| cqFieldActionRecovery | 43 | 29 | 0 | cq-ai-card, cq-btn-outline, cq-chip, cq-field, cq-pill, cq-statcard-v, cq-step-intro, cq-stepcard(-head) |
| cqFieldActionStrategy / Manager / Notify / Closure / Review | 33 / 30 / 20 / 15 / 5 | 27 / 22 / 13 / 10 / 3 | 0 | cq-field, cq-label, cq-tbl / cq-card, cq-para, cq-pill, cq-tbl(wrap) / cq-step-intro, cq-stepcard(-head), cq-tbl / cq-check-body, cq-field, cq-link, cq-step-intro, cq-stepcard-head / cq-chip, cq-msg |
| cqLotRecord, cqCaseResponse | 29, 10 | 25, 7 | 1, 0 | cq-ai-text, cq-link, cq-tbl; cq-field, cq-tbl |
| **Intake, Ask CQ, PHR** | | | | |
| cqIntakeConversation | 69 | 69 | 20 | – (fully local) |
| cqEventIntake / cqEventIntakeChat / cqEventReviewPanel | 29 / 19 / 18 | 22 / 17 / 15 | 0 | cq-field, cq-kv, cq-msg, cq-note, cq-step-intro / cq-msg, cq-pill / cq-chip |
| askCqPopover / askCqRecordsDemo / askCqWorkspace | 41 / 39 / 18 | 41 / 36 / 15 | 8 / 8 / 0 | – / cq-tbl, cq-tblwrap / cq-chip, cq-msg, cq-note |
| associatedItemsReport, phrChecklist, phrLeadLists, phrLeadPackage, phrLeadSelect, phrMissingData, phrQmsRecordsPanel | 33, 15, 15, 24, 17, 7, 23 | all local | 8, 9, 3, 10, 2, 0, 11 | – (pre-cqStyles screens; raw colours throughout) |

Most repeated overrides to move into cqStyles first: `.cq-field input.date` (5×), `.cq-card-title` (4×), `.cq-ai-card` (4×), `.cq-tbl` fixed layout + `.cq-sr` (2× identical), `.cq-mt16` (2×), `.cq-step-intro` margin (Implement; backlog), `.cq-btn-sm` (QM Home; backlog), and the shell's own `.navarrows/.arrow`.
