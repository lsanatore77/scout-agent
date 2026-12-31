# Site Scorecard dashboard (CRM Analytics)

Built in dev on 29 Dec 2026 through the Analytics REST API. These files are copies of what is in the org; they are not deployable metadata yet.

- `site-scorecard-dataflow.json`: joins Measure Results with measure, site and target into the dataset `CQAI_Site_Scorecard`.
- `site-scorecard-dashboard.json`: the dashboard `CQAI_Site_Scorecard_Dashboard`, in the app `CQAI_Site_Scorecard`.
- `site-scorecard-colours.json`: the on track, at risk and off track colours on the dataset.

The org also needs: data sync on for Measure Result, Measure Target, Quality Measure and Site; the Analytics Integration User with CQAI_Scorecard_Viewer; GPS on each Site.
Site scores here count every month. If Drop Best and Worst is turned on in the scorecard, the two will differ.

Lessons: a stacked bar chart in the first version crashed the whole page (`_buildColorConfig`, blank screen), so the on/off track grid is a heatmap. A heatmap needs exactly one measure and one to four groupings in the last group statement. The map (geomap) takes latitude, then longitude, then the measure, and ignores the chart's `bins`: its three colours are in the dashboard's own `xmd` (chartColor, type multiple), which only the bundle endpoint returns. The AlbersUSA projection shows US sites only; use World Countries for sites elsewhere.

Banner (Lou, 29 Dec 2026): copied from Quality Performance - Excel Output: rgb(0, 114, 188), filter panels in white, average score in #C6D3E1. The picture is the content asset CQAI_Scorecard_Banner in force-app (icon and title in one image, so there is no gap between them). Year, Area and Site are now dashboard filters; a filter's `value` is written as text, e.g. "[\"2026\"]".

Map scores (Lou, 29 Dec 2026): the map prints the score inside a bubble only when the bubble is big enough. Maximum Bubble Ratio is 7% (5% hid the lower scores). No chart markers, so a new site needs only its GPS location.

Target against actual uses Measure Result's Target To Date (29 Dec 2026), so heavier and lighter months show; rows without it fall back to the yearly target spread evenly. New fields on Measure Result must be switched on in its data sync before the dataflow can read them (PATCH .../wave/replicatedDatasets/{id}/fields, skipped false). A dashboard PATCH refuses `url` inside a dataset reference: leave it out.

Nightly refresh in dev (Lou, 29 Dec 2026): data sync of Measure Result, Measure Target, Quality Measure and Site at 4:10 am, then the CQ.AI Site Scorecard dataflow at 4:40 am, America/Chicago. Each has its own schedule (PUT .../wave/asset/{id}/schedule, weekly on all seven days), so the other objects on SFDC_LOCAL are not touched. An org setting, not part of the package: set it up in each org. It copies the saved scores; it does not recalculate them (that is CqMeasureJob or the Recalculate button).
