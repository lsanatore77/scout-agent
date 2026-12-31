# CQ.AI Workspaces managed package: lessons learned

What we learned building the first released version of **CQ.AI Workspaces** (namespace `enablement`, package id
`0Hofn0000001amDCAQ`, Dev Hub `golden`), 10 to 12 December 2026. Read this before building the next version.

## How a build works here

- The package source is a copy: `scripts/build_workspaces_package.py` copies `force-app` into
  `packages/cq-ai-workspaces/force-app` (and Case Origin into `post-install`). Rerun it after every change, and run it
  with `--check` to confirm the copy is current. Never edit the copy by hand.
- Builds run from `packages/cq-ai-workspaces`, on Lou's machine (Windows, no git: download the GitHub ZIP and unzip
  with Replace):

      sf package version create --package "CQ.AI Workspaces" --installation-key-bypass --code-coverage --wait 180 --target-dev-hub golden

- If the terminal loses the result, the build keeps going on Salesforce's side:

      sf package version create list --target-dev-hub golden --created-last-days 1
      sf package version create report --package-create-request-id 08c... --target-dev-hub golden --json
      sf data query -t -o golden -r csv -q "SELECT Message FROM Package2VersionCreateRequestError WHERE ParentRequestId = '08c...'"

- `sf package create` rewrites the package's entry in `sfdx-project.json` with blank defaults (version, dependencies,
  definition file and `apexTestAccess` all gone). Put the entry back before the first build (Site Scorecard, 30 Dec 2026).

## Limits that shape the work

- **6 validated builds a day** (`Package2VersionCreates`, rolling 24 hours). Failed builds count. Check with
  `sf org list limits --target-org golden`.
- A plain-org build takes about 2 hours (it installs CQ's packages first); a snapshot build about 1.5.
- **3 active scratch orgs** on the Dev Hub. Delete one through the Dev Hub if the CLI no longer knows it:
  `sf data query -o golden -q "SELECT Id, SignupUsername FROM ActiveScratchOrg"`, then
  `sf data delete record --sobject ActiveScratchOrg --record-id 2AS... -o golden`.

## Rules we hit

1. **A version built from a snapshot can never be promoted.** Snapshots are fine for betas only. Released versions
   must use `config/cq16-ai-fresh-def.json`.
2. **An org made from a snapshot, or with a namespace, cannot itself be snapshotted.**
3. **Promotion needs a build with `--code-coverage` and 75%.** A version built without tests can never be promoted.
4. **Beta versions cannot be installed in production** (AI Comp is production).
5. **Plan as if released components can never be removed.** Salesforce Partner Support can switch on removal for many types, but most removed items stay in customer orgs, marked deprecated.

## Package contents

- Every Apex class needs its `.cls-meta.xml`, or the build silently leaves the class out ("Unable to find Apex
  action class"). Classes deployed to dev through the Tooling API do not need one, so dev never shows the problem.
- Lightning pages name our components `enablement:cqX` in the package copy (the build script rewrites `c:`).
  With `c:` every page failed: "couldn't retrieve the design time component information".
- Nothing dev-only may be referenced: tabs, home pages, logos (ContentAsset), external credential principals.
- Object and field names compared as text must come from schema tokens (`getLocalName()`, `String.valueOf(X.SObjectType)`):
  in the package every field is `enablement__X__c`. CqFarAudit logged autosaves until this was fixed.
- Dependencies must list every CQ package a dependency needs, in install order. PLM needs CQ Process Extension and
  CQ Design Extension first. The subscriber org (AI Comp) needs them too.
- Permission set groups cannot be deployed with plain `sf project deploy` into a namespaced scratch org; the package
  build handles them.

## Tests in the build org

The build org is a fresh org with our package and CQ's. The running admin has none of our access and none of CQ's
record types. What fixed it:

- `apexTestAccess` in `sfdx-project.json` assigns our 11 object/field permission sets to the test user. Assigning them
  from Apex in `@TestSetup` (CqTestAccess.grant) does not take effect there.
- `unpackagedMetadata` (`packages/cq-ai-workspaces/unpackaged`, build org only, never in the package):
  - an `Admin` profile with CQ's PLM Part, PLM Part Change and Investigation record types visible;
  - stand-ins for the CQ16AISnap snapshot's 16 broken sample tests (only matters for snapshot builds).
- In a fresh org the admin can use almost none of CQ's ~150 record types (CQ's own setup grants them in dev and the
  snapshot). CQ PLM's Part Revision trigger then fails with `CQPLM_RecordType_Unavailable` (it creates other CQ
  records behind the scenes). Fix: permission set CQAI_CQ_Record_Types (every CQ record type, no record access),
  assigned to the test user through `apexTestAccess`. Giving the part itself a record type was not enough.
- To see what fails without a 2-hour build, run `scripts/release-check-and-build.ps1`: a fresh scratch org that
  reproduces the build org exactly (same 29 failures), then the build itself when the tests are clean.
- In a plain build org the admin has CQ's data-migration permission (`SQXDataMigrationCustomPermission`), which
  switches off CqNcLots and CqNcAutoTriage. Both ignore it in tests that set `runInTests`.
- Role test users (CqRoleUsers): a permission set group that is not "Updated" is replaced by its permission sets.
  `Test.calculatePermissionSetGroup` is not used.
- CQ's NC flow emails the NC queue: tests add the running user to it (`CqTestAccess.joinNcQueue`).
- CqRoleAccessTest (workspaces opened as role users) raises "Internal Salesforce Error" in the build org; it skips
  itself when it has a namespace and still runs in dev.
- Tests whose outcome depends on CQ's setup (5 Why, investigation completion) accept either outcome.
- Never put `//` comments in the middle of a one-line method: it comments out the rest of the line.

## Finding what fails, without spending a build

"Internal Salesforce Error" names no class. Run the tests in a scratch org instead, where every test is named:

1. `sf org create scratch --definition-file config/<def>.json --alias <name> --target-dev-hub golden --duration-days 1 --wait 60`
2. `sf project deploy start --source-dir force-app --source-dir unpackaged --target-org <name> --wait 60 --ignore-conflicts`
   (move `permissionsetgroups` aside first; see above)
3. `sf org assign permset --name CQAI_Base ... --target-org <name>`
4. `sf apex run test --test-level RunLocalTests --code-coverage --result-format human --wait 120 --target-org <name> > testrun.txt`

This found the CqRoleAccessTest errors and measured coverage (75.1%) in 20 minutes, against 2 hours for a build.

## Coverage

The first passing build measured exactly 75.00%. Biggest remaining gaps (December 2026): CqImplementWorkspace,
DigitalThreadBatchService, CqDocNew, CqDecisionTree, CqCloseFlow, the document screens. Add tests before the next
version so a small change does not drop it under 75%.

## After the first install (13 December 2026)

- Invocable actions must be `global` (class, inner Request/Result classes, `@InvocableVariable` fields and the method)
  or agents in a subscriber org cannot see them. Four were `public` in 0.1.0.3; fixed for the next version.
- Subscriber orgs that had our code deployed unmanaged before keep both copies; agents keep pointing at the old ones
  until each action is re-pointed or the agent script is re-pasted with `apex://enablement__...` targets.
- Credentials created in the subscriber org need "Allowed Namespaces for Callouts: enablement" on the Named Credential.
- The full post-install steps are in `docs/POST_INSTALL_SETUP.md`.
