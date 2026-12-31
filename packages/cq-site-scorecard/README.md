# CQ.AI Site Scorecard

Its own code base and package (Lou, 22 Dec 2026), separate from CQ.AI Workspaces. The source lives only here,
in `force-app`; the main project's force-app no longer has it.

- Needs ComplianceQuest 16 and nothing else.
- Measure 6, Average Record Quality, is added only when CQ.AI Workspaces (Record Quality) is in the org.
- **Average Audit Score** (Lou, 29 Dec 2026) is also added only with CQ.AI Workspaces: the five Audit Score fields moved
  there, beside the audit workspaces (read access in CQ.AI Base).
- Same `enablement` namespace as Workspaces. Component names must not repeat across the two packages, so the
  scorecard has its own style copy, `cqScorecardStyles`, and its own test helper, `CqScorecardTestAccess`.

## Sites (lookups only, Lou, 22 Dec 2026)
- **Site** (`Quality_Site__c`): the sites the scorecard scores, with GPS, parent site and the latest scores
  (refreshed on every recalculation of the current year).
- Records reach their Site by lookups, never by picklist or text values:
  - complaint → **lot** → its **batch record** → the batch's CQ Location → Site (Lou, 26 Dec 2026: the batch record is the
    one place where and when it was made are kept; triage only shows them). Without CQ.AI Workspaces' lot-to-batch link,
    the complaint's own **Manufacturing Location** (`Manufacturing_Location__c`) is used instead.
  - NC → its own CQ **Location** → Site; when the NC has no Location, its **batch** → the batch's CQ Location → Site
    (Lou, 26 Dec 2026). A Site Field can list a fallback path after a comma; the first path that reaches a Site is used.
  - audit, CAPA… → CQ's **Location** → Site
  - CQ Location → **Scorecard Site** (`Quality_Site__c`, our lookup on CQ Location); several locations can share a site.
- Each measure's Site Field is that path, e.g. `compliancequest__SQX_Lot_Info__r.Batch__r.cqext__CQEBR_Location__r.Quality_Site__c`. No site: Unassigned.
- Measure Target and Measure Result store the Site lookup.

## Areas (Lou, 26 Dec 2026)
- **Complaint Management**: # of Complaints, % Reportable, Cycle Time, Late MDRs, Aware to Reportability Decision,
  Average Record Quality.
- **Nonconformance**: # of NCs (by occurrence date), NC Cycle Time (open to close), Late Containment (containment due
  vs completed), % Repeat NCs (CQ's Reoccurring flag).
- The screen shows one area at a time, each with its own site scores. The Site record's summary is across every area.
- Orgs that already have the complaint measures get an "Add N new default measures" button for the new ones.
- **Average NC Record Quality** (Lou, 27 Dec 2026): added only where CQ.AI Workspaces scores NC triage (its Quality
  Score has the Nonconformance lookup). The site comes through the score's NC, with the same Location-then-batch paths.

## Permission sets
- **CQ.AI Scorecard Viewer**: see the scorecard (read only).
- **CQ.AI Scorecard Manager**: set up measures, choose Automatic or Manual targets, recalculate.

## Deploy to dev
From the project folder: `.\deploy-scorecard.ps1`

## Build org
Versions are built from `config/cq16-fresh-def.json`: a version built from a snapshot can never be promoted.
`cq16-snapshot-def.json` is for quick test orgs only.

## Two packages (Lou, 30 Dec 2026)
The scorecard is this package. Its CRM Analytics dashboard is a separate one, `packages/cq-scorecard-analytics`, so a customer without CRM Analytics licenses can still install the scorecard. CQ splits its own the same way (CQ EHS Extension and CQ EHS Extension Analytics).

Before a build, run `.\check-scorecard-package.ps1` from the project folder: it tests the scorecard in a clean org like the build's, without using one of the 6 builds a day.

## Package (not created yet)
The Dev Hub has no "CQ.AI Site Scorecard" package yet. Before the first version:
`sf package create --name "CQ.AI Site Scorecard" --package-type Managed --path force-app --target-dev-hub golden`
(run from this folder).

## Later (Lou, 22 Dec 2026)
- **CRM Analytics dashboard** for the scorecard. The data is already shaped for it: Measure Result has one row per
  measure, site and month (value, score, band, colour), and Measure Target has one row per measure, site and year
  (method, target, SD bands). Both can be dataset sources as they are.
- **World map** in CRM Analytics: each Site at its GPS position, coloured by its score (the GPS field is on Site already).
- **Target History**: a record for every target change (old and new value, who, when, why), for an audit trail.
- **More measures** on the same calendar: nonconformances, audits (higher is better), and others.

## Heavier and lighter months (Lou, 29 Dec 2026)

A manager can say which months are heavier or lighter for a count measure (# of Complaints, # of NCs, # of Audit Findings), on the scorecard's **Heavier and lighter months** button. Each month is a percentage of a normal month and the twelve average 100, so the year's target stays the same. The **Balance** button keeps the months that were typed and shares the difference over the rest.

- The same for every site. Averages, percentages and late counts keep a flat year.
- A pattern (Measure Month Pattern) starts in a year and carries on until a later year has its own. Past years cannot be changed; choosing the current year scores it again.
- Each Measure Result keeps the target it was scored against (Month Target) and the target up to that month (Target To Date). The forecast judges finished months on the share of the year they were expected to take.
- With automatic targets the standard deviation is not changed: the bands move with the month's target.

## Nightly scoring (Lou, 29 Dec 2026)

`CqMeasureJob` scores this year through today every night (all through January, last year too), the same as **Recalculate current year**. A manager turns it on with **Score every night** on the scorecard (1:05 AM in that person's time zone, as that person; Lou, 30 Dec 2026). A script cannot reach a packaged class, so `scripts/start-nightly.apex` is for dev only. `deploy-scorecard.ps1` pauses it for the deploy and starts it again. In dev the dashboard data then refreshes at 4:10 and 4:40 AM Central (see ../cq-scorecard-analytics/source/README.md).
