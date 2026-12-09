# Training: design notes

Started 7 Dec 2026 with Lou. Training is large and will be built over many sessions, one area at a time. This note keeps
what CQ already does, what Lou has decided, and what is still open, so nothing is lost between sessions.

Mockups: canvas "Create a Complaint Mockup", row "Personnel and My Training" (boards Personnel 1, Training 1-3).

## Decided

- **Follow CQ, show our pages.** CQ's own records do the work (Personnel, Job Function, Training Plan, Document Training,
  Training Session, Assessment, forms). People only see our pages, never CQ's native screens.
- **Start from the person.** The Personnel workspace comes first: the person, their training plans, their open training.
- **Plans hold the job functions.** A person is given a training plan; the plan holds the job functions (CQ already links
  them: Training Plan Job Function). We do not assign job functions to a person one at a time on our pages.
- **My Training has a card on Quality Home and its own workspace.** The card shows what the person owes and opens the
  Inbox (a Training process); each training opens a dedicated Training workspace, built like our other workspaces.
- **Take it slowly.** Each area below is designed, mocked up and approved before it is built.

## What CQ has (as found in the dev sandbox, 7 Dec 2026)

| Piece | CQ object | In the sandbox |
|---|---|---|
| Person | Personnel (`SQX_Personnel__c`) | Priya Shah PSN-000014 and others |
| Person's job functions | Personnel Job Function (`SQX_Personnel_Job_Function__c`), with a Training Status (Current, Pending, Overdue) | Priya: 3001, 3005, 3008 |
| Plan | Training Plan (`SQX_Training_Plan__c`), status, description, "Apply change to personnel impacted" | 3 plans (TP-01 QC Analyst Onboarding, TP-02 Manufacturing Operator, TP-03 Annual Refresher 2026) |
| Plan's job functions | Training Plan Job Function (`SQX_Training_Plan_Job_Function__c`), with a Step | TP-01: 3001 GMP Fundamentals, 3002 Lab Safety Program |
| One person, one document | Document Training (`SQX_Personnel_Document_Training__c`): due date, status, level of competency, trainer, sign-offs, assessment, session, training form | 108 records: 67 Pending, 38 Complete, 1 Trainer Approval Pending, 2 Obsolete |
| Sessions | Training Session (`SQX_Training_Session__c`) and Roster: subject document, dates, schedule, location, online link, instructor | 17 trainings done through sessions |
| Quizzes | Assessment; a document carries an initial, refresher and revision assessment; Personnel Assessment and attempts | none attached to trainings yet |
| e-learning | Controlled Document of record type Course with SCORM content; SCORM Configuration setup list | 6 SCORM courses |
| Outside certificates | External Training on the person: issuer, credential ID and URL, issue and expiry dates, CEU | object exists |
| Forms | CQ forms (Controlled Document record type CQ Form); a Document Training has a Training Form doc and "form submitted" | to look into |

## Training modes

From Document Training's Level of Competency, plus the session, quiz, form and SCORM pieces:

1. **Read and Understand**: read the document, sign off with an e-signature (100 of 108 trainings).
2. **Read and Exhibit Competency**: read and sign off, then a trainer watches the work and approves (status Trainer
   Approval Pending).
3. **Instructor Led with Assessment**: a classroom or online session with a roster; attendance, usually with a quiz.
4. **SCORM e-learning**: a Course document played in the browser; finishing it completes the training.
5. **Quizzes**: an assessment that can be added to any of the above.
6. **CQ forms**: a training form filled in as part of the training.
7. **External training**: certificates from outside, kept on the person.

Refresher and Retrain are repeat rounds of these modes, not separate modes.

## The plan, one piece at a time

1. Personnel workspace: the person, their training plans and job functions, their open training.
2. My Training: Quality Home card, Inbox Training process, Training workspace for Read and Understand.
3. Trainer approval: Read and Exhibit Competency, with the trainer's side in their Inbox.
4. Quizzes inside the Training workspace.
5. CQ forms as a step in the Training workspace.
6. Sessions: instructor-led training, roster and attendance.
7. SCORM e-learning, then External Training.

## Open questions

- How CQ applies a training plan to a person: does it create the Personnel Job Functions itself, or do we create them for
  each of the plan's job functions? Check before building "Assign Training Plan".
- Whether SCORM playback is connected in this sandbox (the setup list exists; its settings were not checked).
- How CQ forms are used for training here, and which forms.
- What the Training workspace's steps are for each mode (first idea: Read, Sign Off, Trainer Approval; Attend,
  Assessment; Launch Course, Complete).
- Who sees whose training: the person, their manager, the trainer, quality.
