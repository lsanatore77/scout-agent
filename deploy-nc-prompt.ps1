# Deploys the Prompt Builder template CQAI_NC_Quality_Check to dev (Lou, 27 Dec 2026).
# CQ.AI then judges NC descriptions in triage's Record Quality; without it, keywords are used.
# Run from the project folder:  .\deploy-nc-prompt.ps1
sf project deploy start `
  --source-dir "force-app\main\default\genAiPromptTemplates\CQAI_NC_Quality_Check.genAiPromptTemplate-meta.xml" `
  --target-org dev
