# Record quality score: design decisions (Dec 17, 2026)

Status: built in the repo Dec 17 (CqQualityScore, cqQualityScore, Quality_Check__mdt, Quality_Score__c); not yet deployed. Mockup: https://claude.ai/artifact/3QRqkASr8X3MjPBZqkN3cT
(A = today, B = compact score line (preferred on the record), C = full panel).

## Why our own
CQ's Quality Evaluation (Complaint / NC / CAPA QA agents on the Rating Framework, "Quality Evaluation"
Rating Model record type) ships in Winter '27 (v17). Dev and AI Comp are on Summer '26 (v16.0):
Ratings Framework 16.0 is installed but has only Supplier Performance and QMI record types.
We build our own now, shaped like CQ's, so we can switch to their Rating Model later.

## Model (same pattern as PhrQmsRelevance)
- Checks per stage (Triage, Investigation, Closure); each has a weight. Weights in custom metadata.
- Rule checks: all or nothing. CQ.AI checks: Meets 100% / Partly 70% / Missing 0% of the weight,
  with the reason. AI picks the level only, never a number.
- Score = earned / possible x 100. Checks that do not apply are left out of both.
- Bands: 85+ Strong, 70-84 Good, under 70 Needs work.
- Each check gives an observation and a fix; fixes go to the owner's Quality Home inbox.

## Save every score (for roll-ups)
Store one row per scoring: record, stage, score, date, failed checks. Compare like stages only.
Roll-ups: average score, % Good or better, top missed checks.

## Roll-up dimensions (Lou, Dec 17)
- Complaints: Org. Manufacturing Site (compliancequest__Org_Manufacturing_Site__c) over Org. Site,
  and Manufactured Date (compliancequest__Manufacturing_Date__c) over complaint dates.
- NCs: no manufacturing site field; use Org. Site (compliancequest__Org_Site__c).
- Deprecated lookups (SQX_Site__c, SQX_Manufacturing_Site__c, ...) are not used.

## Test data (later)
Dev, Dec 17: of 29 complaints, 1 has a manufacturing site and 5 a manufactured date; of 103 NCs,
32 have an Org. Site. Make sensible test data later, with Lou's OK.

## Starting triage checks (placeholders, Lou to tune)
Required triage fields 25 (rule) | Description says what failed and how 20 (AI) | Part and lot
traceable 15 (rule) | Patient impact stated 10 (AI) | Dates in order 10 (rule) | Contact 10 (rule) |
Same-lot complaints reviewed 10 (rule).

## Built (Dec 17)
- Quality_Check__mdt: Record Kind, Stage, Method, Weight (subscriber can change), Order, Active (subscriber can change).
  Seven Complaint/Triage rows. Code matches a row to its check by the API name's ending (_Required, _Description, ...).
- Quality_Score__c: one row when the score, its fixes or the judged wording change.
- CQ.AI checks: Prompt Builder template CQAI_Complaint_Quality_Check, input Input:Complaint_Text, answer JSON
  {"description":{"level":"Meets|Partly|Missing","observation":"...","fix":"..."},"patient":{...}}.
  Asked only when the wording changes. Without the template: keywords, shown as "Keywords (CQ.AI not set up)".
- Same-lot check: other complaints with the same part and lot; passes once the Decide step is saved.
