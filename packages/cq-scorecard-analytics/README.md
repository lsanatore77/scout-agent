# CQ.AI Site Scorecard Analytics

The CRM Analytics dashboard for the Site Scorecard, as its own package (Lou, 30 Dec 2026). It needs CQ.AI Site Scorecard and CRM Analytics licenses.

- `source/template/`: the analytics template exactly as retrieved from dev (made from the dashboard on 30 Dec 2026). Never edited by hand.
- `force-app/`: what the package ships, built from it by `python3 scripts/build_template.py`, which puts the package prefix (`enablement__`) on every custom object and field. `--check` says whether it is up to date.
- `source/*.json`: the dashboard, dataflow and colours as first built, and `source/README.md`, how.
- `dev-only/`: the banner tied to dev's Analytics app `CQAI_Site_Scorecard` (never packaged). Salesforce makes a template only when every picture on the dashboard belongs to its app; `.\dashboard-picture.ps1` deploys it.
- `test-setup/`: turns on CRM Analytics in the test org (never packaged).
- `.\check-scorecard-dashboard.ps1`: tests the template in the clean org (alias `scorecheck`) that `.\check-scorecard-package.ps1` makes.
- `.\test-scorecard-install.ps1`: installs both built packages in a new clean org (alias `scoreinstall`), with sample scores.

Built 30 Dec 2026: CQ.AI Site Scorecard 1.0.0-1 `04thk000003KAJFAA4`, CQ.AI Site Scorecard Analytics 1.0.0-1 `04thk000003KAW9AAO` (both promoted to released by Lou, 30 Dec 2026).

After changing the dashboard in dev: update the template (PUT /wave/templates/{id} with the app as folderSource, API 64 or later), retrieve it from this folder with `sf project retrieve start --metadata "WaveTemplateBundle:CQAI_Site_Scorecard" --target-org dev`, move it to `source/template/`, then build.
