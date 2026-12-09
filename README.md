# CQ.AI Workspaces

Guided quality pages that sit on top of ComplianceQuest (CQ) in Salesforce. Each page walks one person through one
quality process step by step, with CQ.AI suggestions along the way. CQ stays the system of record: every save goes
through CQ's own objects, activity codes and e-signature policies, so CQ's validation rules, flows and stage changes run
as normal.

Built by Lou with Claude in the sandbox `cqse-golden--dev`, branch `workspace-framework`.

| Read this | For |
|---|---|
| This file | What is in the package, what it needs, how to deploy it, what is not finished |
| [`docs/PAGES.md`](docs/PAGES.md) | Each page: purpose, steps, the code behind it, the CQ objects and activity codes it touches, its rules |
| [`docs/CODE_MAP.md`](docs/CODE_MAP.md) | Every LWC (children, Apex calls) and every Apex class (sharing, CQ names used). Generated |
| [`docs/DATA_MODEL.md`](docs/DATA_MODEL.md) | Every object and field this project adds. Generated |
| [`docs/esignature.md`](docs/esignature.md) | How signatures work, and how to add one |
| [`docs/OVERVIEW.md`](docs/OVERVIEW.md) | The older one-page map, including intake, event review and the PHR agent |
| [`docs/hardening_todo.md`](docs/hardening_todo.md), [`docs/backlog.md`](docs/backlog.md) | What is left |

---

## 1. What is in the package

Salesforce DX source format, one package directory (`force-app`), API 67.0, no namespace.

| Type | Count | Notes |
|---|---:|---|
| Apex classes | 290 | 175 classes, 115 test classes |
| Apex triggers | 25 | Audit-row locks, lot status, field action, NC auto-triage |
| Lightning Web Components | 78 | Pages and their parts; `cqWsShell` is the shared frame, `cqStyles` the design tokens |
| Aura component | 1 | `cqNcNewOverride`, the New button override for Nonconformance |
| Custom objects | 42 | Our own objects, listed whole (fields included) |
| Fields on other objects | 86 | Fields we add to CQ objects and to Case, listed one by one so the deploy never touches the object itself |
| Visualforce pages | 4 | Report PDFs, the e-signature callback and test page |
| Lightning types | 5 | Agentforce output renderers for the PHR agent |
| Permission sets / groups | 22 / 6 | `CQAI_*` access, one set per role or step |
| Custom permissions | 12 | One per guarded step (Triage, Disposition, Investigate, Implement, Verify, Close...) |
| Apps, tabs, flexipages, layouts | 4, 13, 5, 3 | Quality Management app, Quality Home, Inbox, Demo Guide... |
| Custom metadata records | 5 | The three complaint up-front questions, the PHR report setting, the CQ action override |
| Named / external credential | 1 / 1 | `Anthropic_Claude` (demo orgs only; the key is not in the source) |
| Report folder + report, static resource, standard value set | 1+1, 1, 1 | |

`manifest/package.xml` lists every component. It is generated from the folders, so it never drifts:

```
python3 tools/build_manifest.py        # rewrites manifest/package.xml
python3 tools/code_map.py > docs/CODE_MAP.md
python3 tools/data_model.py            # rewrites docs/DATA_MODEL.md
```

## 2. How the code is built

- **One LWC per page, one Apex class per feature.** Names follow `Cq<Feature>` (`CqComplaintSteps`, `CqDecisionTree`,
  `CqVerifyInbox`). A page's class has an `@AuraEnabled getView()` (or `load()`) that returns everything the page shows
  in one call, and one method per action. There are no selector or service layers and no trigger framework.
- **Every class starts with a header comment** saying what it does, who decided it and when (for example
  "Lou, 8 Dec 2026"), and the CQ behaviour it relies on. Read the header before the code.
- **Working with CQ.** Changes go through CQ's own actions by setting `compliancequest__Activity_Code__c` in the same
  update (CQ's validation rules refuse Status or Completed By changes without it). Where CQ offers a callable action we
  call it with `Invocable.Action` (Redo: `compliancequest.SQX_Complaint_Task_Redo`; decision tree:
  `cqext.CQUI_Run_DecisionTree_Helper`; prompts: `cqext__CQSS_Entity_Extraction_Prompt`, `cqext__CQSS_Paraphraser`).
- **E-signatures.** Every signed action asks CQ's policy first and signs through CQ (`CqEsign` →
  `CqEsigGateway` → `CqEsigBridge`). Passwords go straight to CQ and are never stored. The page uses `c-cq-sign-seat`.
  See `docs/esignature.md`.
- **Who may act** is checked on the server, not only in the page: `CqAccess` (custom permission per step; an
  administrator with Modify All Data passes), plus owner / assignee checks in each action.
- **Sharing.** Page classes are `with sharing`; saves use `as user` / `WITH USER_MODE`. The 15 `without sharing`
  classes are the audit-row writers (`Cq*Audit`), PDF renderers, scheduled jobs and lot-status triggers; each says why
  in its header. `docs/CODE_MAP.md` lists the sharing mode of every class.
- **Audit trail.** `Complaint_Audit__c`, `NC_Audit__c`, `CAPA_Audit__c`, `Document_Audit__c` and
  `Field_Action_Review_Audit__c` keep one locked row per CQ.AI suggestion and per decision on it (triggers
  `Cq*AuditLock` refuse update and delete). They are written in system mode, so users need no access to them.
- **CQ.AI suggestions** are rules first (plain Apex, explainable, shown with "why"), with a prompt template only where
  rules cannot do it. A person confirms every decision.
- **Styling.** `cqStyles` holds the tokens; every page imports it. No framework other than LWC and SLDS.

## 3. What the target org needs first

A fresh org will not take this package until these are in place. The dev sandbox has all of them.

### 3.1 CQ managed packages (dev runs 16.0)

| Package | Namespace | Why |
|---|---|---|
| ComplianceQuest | `compliancequest` | Every CQ object (Complaint, NC, Investigation, Action, Controlled Document, Audit...) |
| ComplianceQuest User Interface | `cqext` | Decision tree helper, CQ's screen flows we follow |
| CQ Approval Extension | `cqext` | `CQAPR_Approval__c` / `CQAPR_Approval_Step__c`: approvals on Quality Home |
| CQ.AI Extension | `cqext` | Entity Extraction and Paraphraser prompts, similarity search |
| CQ Product Lifecycle Management Extension | `cqext` | Parts, revisions and assemblies in the PHR report |
| CQ Electronic Batch Record Extension | `cqext` | Batches and steps in the PHR report |
| CQ Document Extensions App | `cqcollab` | Controlled document pages |

Install order and post-install steps: `docs/cq16_install_notes.md`. Einstein, Agentforce and prompt templates must be on
for the CQ.AI parts.

### 3.2 Code from other projects in the same org

These classes are called by our code but belong to other projects in dev, so they are **not** in this package. Deploy
them first, or the deploy fails to compile:

| Class | Used by | From |
|---|---|---|
| `DocPdfAiSuggestions`, `DocPdfDocxReader`, `DocPdfFieldParser`, `DocPdfNumbering`, `GoogleVisionPdfService` | `CqDocNew`, `CqFileView` (New Document reads the file) | The Controlled Document Agent project (with its `Doc_PDF_*` objects and the Google Vision credential) |
| `DigitalThreadBatchService` | `CqFieldActionScope` (trace chain for a batch) | The Digital Thread project |

### 3.3 Set up by hand in the org (not metadata in this package)

| What | Where | Needed for |
|---|---|---|
| CQ e-signature policies | CQ Admin > eSig Settings | Without a row the action runs unsigned, like CQ's own screens. Rows used: Complaint `takeownershipandinitiate`, `completephr`, `verifystep`, `rundecisiontree`, close; NC `completedisposition`, `submitinvestigation`, close; Action `implementation_complete`, `implementation_skip`; Field Action close; committee approve/reject |
| E-signature policy provider for our objects | Run `CqFarEsigPolicies` once (registers Field Action and Field Action Review with CQ) | Signatures on our own objects |
| CQ complaint task templates | CQ setup | The complaint steps (PHR, Investigation, FDA decision tree...). CQ copies them onto a complaint when it is submitted, so a complaint submitted before a template existed does not have that step |
| Decision tree setup | CQ setup (the FDA tree and its questions) | The decision tree step. Nothing about FDA is coded |
| Queues | Setup > Queues, for Complaint and Nonconformance | Triage: who waits for triage, Take Ownership |
| Permission set assignments | Setup > Users | Assignments never travel in a package. Start with `CQAI_Quality` and the `CQAI_Role_*` groups |
| Anthropic API key | Setup > Named Credentials > External Credentials > `Anthropic_Claude` > principal `Demo_Key` > `ApiKey` | Ask Claude (demo orgs only) |
| Ask CQ credential | External Credential `Ask_CQ`, Named Credential `Ask_CQ_Agent_API` (definitions not in the repo; they hold secrets) | Ask CQ.AI panel |
| Agent `PHR_Agent` and prompt template `CQAI_Investigation_Summary` | Agentforce / Prompt Builder (not in the repo) | PHR agent, investigation summary drafts |
| Settings records | `CQ_AI_Workspace_Settings__c`, `Field_Action_Settings__c` (org default) | Optional. Blank means the standard behaviour |
| Setup data | `Event_Question__c`, `Quick_Log_Category__c`, `Signal_Rule__c` | Report a Problem questions, quick log, signals. Data does not travel |
| Daily job | Schedule `CqDocRelease` (CQ Document Release) | Releasing documents on their effective date |
| Page assignments | App Builder | `CQAI_Complaint_Workspace_Page` on Complaint; the NC record page with the NC workspaces is org-only (`CQEA_NC_Record_Page1`, not in the repo) |

## 4. Deploying

With the Salesforce CLI, into a sandbox that has section 3 in place:

```
# check only, runs the tests in the package
sf project deploy validate --manifest manifest/package.xml --target-org <alias> \
    --test-level RunLocalTests

# then for real
sf project deploy start --manifest manifest/package.xml --target-org <alias> --test-level RunLocalTests
```

`RunLocalTests` also runs the tests of everything else unmanaged in the org (other projects). Use
`--test-level RunSpecifiedTests --tests <our test classes>` to run ours only.

**What has been checked, and what has not.** Every component except the ones below is deployed and running in
`cqse-golden--dev`, so the code compiles against CQ 16.0 there. This package has **not** been deployed to an empty org:
there was no Salesforce CLI where it was assembled. Expect to work through a first round of missing dependencies.

- Rebuilt from the dev definition for this package (were in dev, not in the repo): object `Complaint_Audit__c` and its 14
  fields; fields `Case.Product__c`, `Case.Product_Caused_Harm__c`, `Case.Impact_on_Safety_or_Environment__c`,
  `compliancequest__SQX_Audit_Program_Scope__c.Assigned_Auditor__c`.
- In the repo but never deployed to dev, so never run: `CqComplaintDecideTest`, `CqComplaintInvNoteTest`, `CqDocNewTest`,
  `CqDocReviewersTest`, `CqIntakeSetupTest`, `CqIntakeTestData`, `CqNcAuditTest`, `CqPhrCompleteTest`.
- `PHR_Report_Setting.Default` (custom metadata record) is in the package. Deploying it overwrites the target org's
  record of that name.

## 5. Known gaps

- **Tests are uneven.** 31 classes are not named in any test, among them the document pages (`CqDocReview`,
  `CqDocRelease`, `CqDocRevise`, `CqDocTemplate`, `CqDocInbox`, `CqDocMatrix`), the audit pages (`CqAuditCreate`,
  `CqAuditHome`, `CqAuditProgramHome`) and the `Cq*Signable` writers (some may be covered indirectly). Others only cover
  the empty case (`CqVerifyInboxTest`).
  `CqComplaintInboxTest` fails: it still expects the group name from before the 7 Dec grouping change.
  Org-wide coverage in dev is 68% (all projects together); a managed package needs 75%.
- **Apex class access.** `CQAI_Quality` grants the tabs and fields but not yet every Apex class the newer pages call
  (verification, decision tree, PHR complete). Users without Modify All Data get "no access" errors on those actions.
- **Not tested on real records yet:** Verify, Send Back and Close on a complaint; No Reply Needed; the Verify Complaint
  tab on Quality Home and Waiting for Verification in the Inbox.
- **Complaint letter.** The opening line repeats the complaint title; the reply to the customer is not yet a CQ task.
- **Dev shortcuts:** some validation rules were turned off in dev to load sample data; quick-log NCs are closed directly;
  agent scripts are pasted by hand. See `docs/hardening_todo.md` and `docs/packaging_notes.md`.
- **`CqRoleUsers`** states no sharing keyword (it inherits the caller's).
- **CQ version.** Built and run on CQ 16.0 only. From CQ 16.9.0, approvals ask for a signature by default; the seat
  follows CQ's answer, but this has not been tried.
- **Event Review** is read-only: its decision actions (create NC or complaint from an event) are not built.

## 6. Conventions

- Screen words: "CQ.AI Suggests", Title Case headings and buttons, "relevant records" (not "related"). Green means
  positive only.
- No hard-coded record IDs, no namespace prefix written out in our own names (`compliancequest__` and `cqext__` names are
  CQ's), new fields get field-level security on `CQAI_Quality`.
- Every data-model change goes in `docs/data_model_log.md`; then rerun `tools/data_model.py`.
- Git history is the deepest record: `git log -- force-app/main/default/<path>`.
