# CQ Mobile Intake (unlocked package)

The mobile intake on its own: the reporter talks the problem through with CQ.AI (read-aloud questions), and it is sent
as a **Quality Event** for review, or as a **Case** for customer service when the problem was found at a customer
(each answer into its question's Case field, story and answers in the Description, the org's Case assignment rules route it).

No dependency on the CQ Triage Agent package: when its fields (Product, Product Caused Harm, Impact on Safety or
Environment) are in the org they are filled too; otherwise they are skipped.

The source here is **built from the main project** (`force-app`). Do not edit `force-app` in this folder: change the
main project, then rebuild:

    python3 scripts/build_mobile_intake_package.py          # from the repo root
    python3 scripts/build_mobile_intake_package.py --check  # is the package copy current?

## Versions

| Version | Id | Install | Notes |
|---|---|---|---|
| Managed 1.3.0-1 (beta) | `04tfn000007wyJ7AAI` | Sandbox: https://test.salesforce.com/packaging/installPackage.apexp?p0=04tfn000007wyJ7AAI | 2026-12-07. Managed package **CQ Mobile Intake Managed** (`0Hofn0000001aZJCAY`), `enablement` namespace, code locked. Needs **CQ 16.0**: orgs on CQ 15.6 upgrade CQ first. Fix: Case fields found by their namespaced name. 45 of 45 tests in a namespaced scratch org, 91% coverage. Not promoted yet (promote when ready: `sf package version promote --package 04tfn000007wyJ7AAI --target-dev-hub golden`). Never install it in dev (cqse-golden--dev). |
| 1.2.0-1 (beta) | `04tfn000007wVnNAAU` | Sandbox: https://test.salesforce.com/packaging/installPackage.apexp?p0=04tfn000007wVnNAAU · Scratch: `sf package install --package 04tfn000007wVnNAAU --target-org <alias> --wait 30` | 2026-11-21. The first question is read aloud on a first load (it was silent until a refresh). Built from CQ16BaseSnap. Beta. |
| 1.1.0-1 (beta) | `04tfn000007wQpJAAU` | Sandbox: https://test.salesforce.com/packaging/installPackage.apexp?p0=04tfn000007wQpJAAU · Scratch: `sf package install --package 04tfn000007wQpJAAU --target-org <alias> --wait 30` | First working version (2026-11-20). Built from CQ16BaseSnap. Beta: promote before installing in a production or trial org. |

## What is in it

| | |
|---|---|
| Screen | `cqIntakeConversation` (CQ.AI Report an Event) and its tab **Report an Event** |
| Apex | CqEventIntake (send: Quality Event or Case, quick log), CqIntakeChat (questions, clips), CqEventExtract (CQ.AI reads the story), CqEventParts, CqEventLotLink, all with tests |
| Trigger | QualityEventLotLink (fills the part from the lot) |
| Objects | Quality Event, Event Question (with Case Field), Event Answer, Quick Log Category, Quality Event tab |
| Fields on others | Case: Lot Number, Aware Date, Reported By, Where Found, Customer (As Reported), Supplier (As Reported), Product Affected, Injury Reported, Safety Risk Reported, Found By (Test or Inspection), Who Was Hurt. Nonconformance: Quick Log, Quick Log Category, Trend Event |
| Permission sets | CQ Mobile Intake User (report), CQ Mobile Intake Admin (questions, clips, categories) |
| Default data | 9 read-aloud clips (static resources `CQ_Intake_Clip_01`..`09`). `CqIntakeSetup.loadDefaults()` creates the 9 default questions with their clips, plus 4 quick-log categories: one line, `scripts/seed-questions.apex` |

Not in it (on purpose): the desktop Report a Problem form, the Quality Event review panel (it needs Ask CQ), agents.

## Needs in the org first

- ComplianceQuest 16.0, ComplianceQuest User Interface 16.0, CQ.AI Extension 16.0 (`sfdx-project.json` lists their versions in dev).
  If CQ protects them with installation keys, ask CQ for them.
- For CQ.AI to read the story: Einstein generative AI on, and CQ's prompt template **CQSS Entity Extraction** (comes with CQ.AI Extension).
  Without it the questions still work; the reporter just answers more of them.

## Test in a scratch org (you run these; log in yourself)

**One command** (PowerShell, from this folder): `.\setup-intake-test.ps1` runs steps 1 to 4 below
(it reuses the scratch org if `intake-test` already exists, and stops at the first step that fails).

Or step by step, from this folder (`packages/cq-mobile-intake`), with the Dev Hub logged in as `golden`. The scratch org comes from the
**CQ16BaseSnap** snapshot (the same one atlas-seed uses), so CQ 16 is already installed: no package installs.

```
# 1. scratch org from the CQ 16 snapshot
sf org create scratch --definition-file config\cq16-snapshot-def.json --alias intake-test --duration-days 7 --target-dev-hub golden --no-namespace --wait 30

# 2. deploy the intake and run its tests
sf project deploy start --source-dir force-app --target-org intake-test --test-level RunLocalTests --wait 30

# 3. access, then the default questions (with their read-aloud clips) and quick-log categories
sf org assign permset --name CQ_Mobile_Intake_User --name CQ_Mobile_Intake_Admin --target-org intake-test
sf apex run --file scripts\seed-questions.apex --target-org intake-test

# 4. try it
sf org open --target-org intake-test --path /lightning/n/Report_an_Event
```

Without the snapshot (`config/project-scratch-def.json`, an empty Enterprise org), install CQ first, in this order
(add `--installation-key <key>` if CQ gave you one):
`04tRn000000qxC5IAI` (ComplianceQuest), `04tRn000000qznNIAQ` (ComplianceQuest User Interface), `04tRn000000r0MsIAI` (CQ.AI Extension),
each with `sf package install --package <id> --target-org intake-test --wait 60 --no-prompt`.

Then in the scratch org: Setup > Object Manager > Case > Fields > Case Origin: add **Mobile Intake** (Case Origin
accepts it without, but reports and list views read better with it), and set a Case assignment rule if you want
customer reports routed to a queue.

## Make the package (after the scratch org test passes)

```bash
sf package create --name "CQ Mobile Intake" --package-type Unlocked --path force-app --no-namespace --target-dev-hub golden
sf package version create --package "CQ Mobile Intake" --code-coverage --installation-key-bypass --wait 60 --target-dev-hub golden
```

The build org comes from the **CQ16BaseSnap** snapshot (`definitionFile` in `sfdx-project.json`): a blank build
org cannot install ComplianceQuest, so building without it fails inside CQ's own classes. For a release a customer
installs, Salesforce recommends building without a snapshot; that needs a build org shape CQ installs into.

The version create prints an install link (`04t...`). Test it in a fresh scratch org: step 1, then
`sf package install --package <04t...> --target-org <new alias> --wait 30 --no-prompt`, then step 3.

## After installing in a demo org

1. Assign CQ Mobile Intake User (reporters) and CQ Mobile Intake Admin (whoever sets up questions).
2. Add the default questions: in Developer Console > Debug > Open Execute Anonymous Window, run `CqIntakeSetup.loadDefaults();` (or `sf apex run --file scripts\seed-questions.apex --target-org <demo>`). Safe to run again.
3. Add Mobile Intake to Case Origin; set the Case assignment rule.
4. Add the Report an Event tab to the app (and the mobile navigation) people use.
5. If the CQ Triage Agent package is there too, its own permission set gives access to its fields.

## Coming Back Later (checklist)

Everything needed is in this repo, on the **workspace-framework** branch (not `main`). Download it (Code > Download ZIP)
and work in `packages\cq-mobile-intake`. Then:

1. **Log in again** if the CLI says a session expired: `sf org login web --alias golden --set-default-dev-hub`
   (and `sf org login web --alias <name>` for any org you install into).
2. **Scratch orgs expire** (7 days here). Make a new one with step 1 above, or run `.\setup-intake-test.ps1`.
   It needs the **CQ16BaseSnap** snapshot on the golden Dev Hub: `sf org list snapshot --target-dev-hub golden`
   shows it. If it is gone, use `config\project-scratch-def.json` and install ComplianceQuest 16 first.
3. **Changed the intake?** Change it in the main project (`force-app`), then rebuild this folder:
   `python3 scripts/build_mobile_intake_package.py` from the repo root (I can do this step), and build a new version.
4. **Package versions stay** on the golden Dev Hub: `sf package version list --packages "CQ Mobile Intake" --target-dev-hub golden`.
   A version is **beta** until promoted: beta installs only into scratch orgs and sandboxes. For a demo org that is a
   production or trial org, promote it once: `sf package version promote --package "<04t... id>" --target-dev-hub golden`.
5. **Each org after install:** assign CQ Mobile Intake User and Admin, run `CqIntakeSetup.loadDefaults();`
   (version 1.1 and later; for 1.0 use the full `seed-questions.apex` from the 1.0 commit), add Mobile Intake to Case
   Origin, add the Report an Event tab to the app.

Known differences to remember:
- `cqse-golden--dev` has the intake built by hand (not installed from the package). Do not install the package there.
- The dev copies of the intake test classes are older than the repo's (the repo's run as a test user with the package
  permission sets). Deploying the repo's `force-app` to dev brings them level.
- Without CQ.AI (generative AI and CQ's CQSS Entity Extraction prompt), the intake reads only the title, lot and units
  by simple rules and asks the rest.
