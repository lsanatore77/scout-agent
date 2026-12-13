# CQ.AI Workspaces: setup after installing the package

What an admin does in a subscriber org after installing CQ.AI Workspaces (first done in AI Comp, 13 December 2026,
version 0.1.0.3, `04tfn000007x1orAAA`). The package cannot carry secrets, agents or data, so these steps are manual.

## Before installing
- The org needs the 8 CQ 16 packages listed in `packages/cq-ai-workspaces/sfdx-project.json` (dependencies).
- Install: `sf package install --package 04t... --target-org <alias> --security-type AdminsOnly --wait 60 --no-prompt`
  (or the install link `https://login.salesforce.com/packaging/installPackage.apexp?p0=04t...`).
- If the org has OLD unmanaged copies of our classes (deployed before the package, no namespace), agents may still
  point at them. Check every agent action's class after installing (see Agents below).

## 1. Access
- Each user: permission set groups **CQ.AI Quality Base** plus one role group (Analyst, Approver, Contributor,
  Coordinator). Setup > Users > user > Permission Set Group Assignments.
- Admins who cannot pick CQ record types: permission set **CQ.AI CQ Record Types**.

## 2. Ask CQ (calls the PHR agent through the Agent API)
1. **External Client App** "Ask CQ Agent", Local, OAuth on, callback `https://login.salesforce.com/services/oauth2/callback`.
   Scopes: api, refresh_token/offline_access, chatbot_api, sfap_api. Tick **Enable Client Credentials Flow** and
   **Issue JSON Web Token (JWT)-based access tokens for named users**. Untick both "Require secret" boxes.
   Policies: Enable Client Credentials Flow, **Run As** an admin who has access to the agent.
2. **External Credential** `Ask_CQ`: OAuth 2.0, Client Credentials with Client Secret Flow, Identity Provider URL
   `https://<my domain>.my.salesforce.com/services/oauth2/token`. Principal `Ask_CQ_Principal` with the app's
   consumer key and secret.
3. **Named Credential** `Ask_CQ_Agent_API`: URL `https://api.salesforce.com`, External Credential Ask CQ, Generate
   Authorization Header on, **Allowed Namespaces for Callouts: `enablement`** (without it the package cannot use it).
4. **Permission set** "Ask CQ Access": External Credential Principal Access to `Ask_CQ - Ask_CQ_Principal`; assign users.
- Errors seen, in order: "named credential might not exist" (step 3 missing) > "couldn't access the credential"
  (step 4 missing) > "Agent API POST failed (404)" (token without JWT; after ticking JWT, re-enter the principal's
  secret so a fresh token is issued).

## 3. Ask Claude (demo orgs only)
- External Credential **Anthropic Claude (demo orgs only)** > Principal **Demo_Key** > Authentication Parameter
  **ApiKey** = the Anthropic API key. Add principal access `Anthropic_Claude - Demo_Key` to the users' permission set.
- Users need the **Ask Claude Demo** permission set (custom permission Ask_Claude).

## 4. Agents (not packageable)
- Create or update from the scripts, using the AI Comp versions that name package classes:
  - `PHR_Agent_Script_AskCQ_v27_AIComp.txt` (Scout / PHR agent, developer name PHR_Agent)
  - `Scout_Checklist_Agent_Script_v2_AIComp.txt`
- In the new Agentforce Builder: New Version > `</>` code view > paste > Save > 0 errors > Commit Version > Activate.
- Package classes are written `apex://enablement__ClassName`; their Lightning types `enablement__typeName`.
- Only `global` invocable classes are visible to agents in a subscriber org. In 0.1.0.3, GenerateDraftInvestigationSummary,
  SaveDraftInvestigationSummary, FindComplaintForSummary and GenerateAssociatedItemsReportAction were not global, so
  the scripts still name the old unmanaged classes for Draft/Save Summary until the next version.

## 5. Other
- Case Origin picklist value **Mobile Intake** (Object Manager > Case > Case Origin).
- NC queue "CQ Nonconformance Default Queue" with members.
- CQ e-signature policies (for example action `completephr` on Complaint) if a password should be asked when signing.
- PHR record page: add the **Scout PHR Workspace** component (pick the one under Custom - Managed).
