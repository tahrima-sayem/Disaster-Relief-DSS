# Disaster Relief Data Warehouse — Bangladesh

An MSc Data Warehousing course project: a dimensional data warehouse (fact constellation)
covering disaster impact, aid distribution, resource deployment, and donations for
disaster relief operations in Bangladesh.

## What's real vs. simulated

- **Real:** the 8 disaster events (names, types, dates) and the division/district geography.
- **Anchored to reported tolls:** total deaths per event (table below). How those deaths are
  split between districts and days is simulated.
- **Simulated:** injuries, displacement, houses damaged, economic loss, aid, deployments,
  shelter occupancy, donations, vulnerability indexes and the per-district aid access factor.

| Event | Deaths used | Basis |
|---|---|---|
| Cyclone Sidr (2007) | 3,406 | doi.org/10.1007/s11069-008-9340-5 |
| Cyclone Aila (2009) | 190 | The New Humanitarian / IRIN, 6 Jul 2009 |
| Sunamganj Flash Flood (2017) | 10 | **Assumption:** no official toll found |
| Floods (2020) | 251 | The Watchers, 1 Sep 2020, citing officials (national) |
| Cyclone Amphan (2020) | 26 | AFP / phys.org, 22 May 2020, citing the health department |
| Sylhet-Sunamganj Flood (2022) | 59 | DGHS via Prothom Alo, **Sylhet division only** (152 nationally) |
| Cyclone Mocha (2023) | 0 | **Assumption:** no reported toll found |
| August 2024 Floods | 71 | IFRC final report MDRBD036 (national) |

National tolls are allocated only to the districts modelled here, so district figures are
illustrative and must not be quoted as real statistics.

## Folder structure

```
run_all.sh                       # One command: load, query and rebuild everything
disaster_relief_dw_project/
├── sql/
│   ├── schema.sql               # DDL: dimensions and facts (PostgreSQL)
│   └── dss_view.sql             # DSS scoring view
├── etl/
│   ├── simulate_data.py         # Generates all CSV data
│   └── etl_load.py              # Loads the CSVs and checks the SCD2 links
├── data/                        # Generated CSVs
├── queries/analytical_queries.sql
├── dashboard/
│   ├── export_*.py, build_*.py  # Warehouse -> JSON -> HTML
│   ├── *_template.html          # Page templates (edit these, not the built pages)
│   ├── dashboard.html, index.html  # Built dashboard (identical copies)
│   └── dss.html                 # Built decision support page
└── docs/README.md
```

## How to run it end-to-end

**GitHub Codespaces / Ubuntu**, from the repository root:

```bash
bash run_all.sh
python3 -m http.server 8080 --directory disaster_relief_dw_project/dashboard
```

**Manually** (PostgreSQL 14+, Python 3, `psycopg2-binary`), from `disaster_relief_dw_project`:

```bash
psql -U postgres -c "CREATE DATABASE disaster_relief_dw"
psql -U postgres -d disaster_relief_dw -f sql/schema.sql
python3 etl/etl_load.py
psql -U postgres -d disaster_relief_dw -f sql/dss_view.sql
psql -U postgres -d disaster_relief_dw -f queries/analytical_queries.sql
python3 dashboard/export_dashboard_data.py
python3 dashboard/build_dashboard.py
python3 dashboard/export_dss_data.py
python3 dashboard/build_dss.py
```

`python3 etl/simulate_data.py` regenerates the CSVs (needs `numpy`). It is not needed for a
normal run, because the CSVs are included.

## Part 2: Decision Support System (dss.html)

A rule-based district prioritization tool: for a chosen disaster event, which affected district
should be prioritized? It is built directly on the warehouse, not a separate system.

**How it works:** `sql/dss_view.sql` creates `dw.vw_dss_district_factors`, with one row per
event and district (plus an "all events" historical view). Scores are scaled within the event:
- **Impact severity:** 50% deaths, 30% displaced, 20% economic loss; each logged and min-max scaled first
- **Aid coverage gap:** aid (BDT) per displaced person, inverted, so the least-served district scores 1
- **Shelter overcrowding risk:** peak occupancy vs. capacity, min-max scaled
- **Baseline vulnerability:** `dim_location.vulnerability_index` / 10

`export_dss_data.py` pulls this view into JSON; `build_dss.py` embeds it into
`dss_template.html` to produce `dss.html`. The final dashboard lets you drag four
weight sliders and re-ranks all districts live, in the browser, with a plain-language
rationale per district (e.g. "shelters over capacity; high need relative to aid received").
This is intentionally transparent and rule-based rather than a black-box model, so every
ranking can be explained and defended in a viva.

**To reproduce a change flowing through to the DSS:** any INSERT/UPDATE to
`fact_disaster_impact`, `fact_aid_distribution`, or `fact_resource_deployment`, followed by
re-running the DSS view + export + build steps above, will change the rankings — this can be
demonstrated the same way the dashboard's live-data behavior was verified (see the project's
"how it works" discussion in your report's methodology section).


## Design notes for your report

- **Grain statements** (needed for your write-up):
  - `fact_disaster_impact`: one row per disaster event, per affected district, per day
  - `fact_aid_distribution`: one row per organization, per resource type, per district, per day
  - `fact_resource_deployment`: one row per organization, per district, per day (with optional shelter linkage)
  - `fact_donations`: one row per donation transaction
- **Slowly Changing Dimension**: `dim_location` is Type 2 — every district has two versions
  (pre-2022 and 2022-onward) with different population figures, demonstrating historical
  tracking. Each fact row links to the version valid on its own date, and `etl_load.py` stops the
  load if any row does not. Queries 6.1 and 6.2 in `analytical_queries.sql` show this.
- **Conformed dimensions**: `dim_time`, `dim_location`, `dim_disaster_event`, and
  `dim_organization` are shared across multiple fact tables — this is what makes it a
  fact constellation rather than a simple star schema.
- **Shelter as a resource**: rather than a fifth fact table, shelter capacity/occupancy
  are measures within `fact_resource_deployment`, linked via `dim_shelter`, since shelters
  are a resource organizations deploy and manage alongside personnel and vehicles.

## Known simplifications (worth acknowledging in your report's limitations section)

- Real-time/streaming ingestion is out of scope; this is a batch-loaded warehouse.
- Aid distribution and resource deployment are simulated with independent random draws
  per organization/day rather than a realistic logistics/coordination model.
- Donor identities are anonymized/generic donor-type categories, not real individuals or
  companies, which is intentional (privacy) but means donor-level analysis is illustrative only.
- Scores are relative: with only 2-5 districts per event, the lowest district scores 0 on a factor
  even when its need is serious. Compare the raw figures too.
- The 50/30/20 impact split and the default 40/30/20/10 weights are design choices, not
  estimates from data.
