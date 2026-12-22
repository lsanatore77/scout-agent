# CQ.AI Site Scorecard

Its own code base and package (Lou, 22 Dec 2026), separate from CQ.AI Workspaces. The source lives only here,
in `force-app`; the main project's force-app no longer has it.

- Needs ComplianceQuest 16 and nothing else.
- Measure 6, Average Record Quality, is added only when CQ.AI Workspaces (Record Quality) is in the org.
- Same `enablement` namespace as Workspaces. Component names must not repeat across the two packages, so the
  scorecard has its own style copy, `cqScorecardStyles`, and its own test helper, `CqScorecardTestAccess`.

## Permission sets
- **CQ.AI Scorecard Viewer**: see the scorecard (read only).
- **CQ.AI Scorecard Manager**: set up measures, choose Automatic or Manual targets, recalculate.

## Deploy to dev
From the project folder: `.\deploy-scorecard.ps1`

## Package (not created yet)
The Dev Hub has no "CQ.AI Site Scorecard" package yet. Before the first version:
`sf package create --name "CQ.AI Site Scorecard" --package-type Managed --path force-app --target-dev-hub golden`
(run from this folder).

## Later (Lou, 22 Dec 2026)
- **CRM Analytics dashboard** for the scorecard. The data is already shaped for it: Measure Result has one row per
  measure, site and month (value, score, band, colour), and Measure Target has one row per measure, site and year
  (method, target, SD bands). Both can be dataset sources as they are.
- **Target History**: a record for every target change (old and new value, who, when, why), for an audit trail.
- **More measures** on the same calendar: nonconformances, audits (higher is better), and others.
