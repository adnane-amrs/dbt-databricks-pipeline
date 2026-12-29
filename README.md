# dbt + Databricks Pipeline

A dbt project that turns scraped job-posting data stored in Databricks into a documented, tested star schema, used to answer questions such as which skills are most in demand and how salaries compare.

## Overview

Raw job postings and their extracted skills live in a Databricks catalog (`raw.jobs`). The project reads them as dbt sources and builds three layers on top:

```
raw.jobs.raw_job_postings ─► stg_job_postings ─────────────► fct_job_postings ─► dim_company
                                    │                                │
                                    └─► stg_job_postings_current     └─► bridge_job_skills
                                              │                              ▲
                                              └─► job_postings_snapshot      │
raw.jobs.raw_job_skills ───► stg_job_skills ──┬──────────────────────────────┘
                                              └─► int_skill_observations ─► dim_skill ◄─ seed: skill_categories
```

*Staging cleans, intermediate thinks, marts serve.*

## Project status

| Area | Status |
|---|---|
| Sources | Done: `raw_job_postings`, `raw_job_skills` |
| Staging | Done: cleaning, salary parsing, benefit flags |
| Intermediate | Done: `int_skill_observations` |
| Marts | Built; `fct_job_postings` is incremental and de-duplicated (see [Known issues](#known-issues-and-next-steps)) |
| Seeds | Done: `skill_categories` (1,422 skills) |
| Macros and packages | Done: 3 macros, `dbt_utils` |
| Tests | Generic, singular and unit tests written |
| Snapshots | Configured: `job_postings_snapshot` |
| Analyses | `in_demand_skills`, `jinja_example` |
| Documentation | Descriptions persisted to Databricks, `dbt docs` supported |

## Tech stack

- [dbt Core](https://docs.getdbt.com/) with the [dbt-databricks](https://github.com/databricks/dbt-databricks) adapter
- Databricks SQL warehouse (Unity Catalog)
- [dbt_utils](https://github.com/dbt-labs/dbt-utils) package
- Python 3.13 with [uv](https://docs.astral.sh/uv/) for dependency management

## Repository structure

```
.
├── analytics/                  # the dbt project
│   ├── dbt_project.yml
│   ├── packages.yml            # dbt_utils
│   ├── models/
│   │   ├── sources.yml
│   │   ├── staging/            # stg_job_postings, stg_job_skills, stg_job_postings_current
│   │   ├── intermediate/       # int_skill_observations
│   │   └── marts/              # fct_job_postings, dim_company, dim_skill, bridge_job_skills
│   ├── seeds/                  # skill_categories.csv
│   ├── snapshots/              # job_postings_snapshot
│   ├── macros/                 # parse_salary, slugify, generate_schema_name
│   ├── tests/                  # singular tests and tests/generic/
│   └── analyses/               # ad-hoc analytical queries
├── docs/images/                # screenshots used in this README
├── src/                        # Python package stub
├── pyproject.toml
└── uv.lock
```

## Models

### Staging
**`stg_job_postings`**: one row per posting per scrape day. Rows flagged with `error` by the scraper are removed. Company names are trimmed, the `via ` prefix is stripped from the platform name (`source_platform`), and `search_time` becomes `searched_at`.

- **Benefit flags** are generated with a Jinja loop over a keyword list at the top of the model: `has_no_degree_mentioned`, `has_health_insurance`, `has_dental_insurance`, `has_paid_time_off`. To add one, add its exact text to `extension_keywords` and describe the new column in `staging.yml`.
- **Salary parsing** turns the free-text `job_salary` into `salary_min`, `salary_max`, `salary_avg`, `salary_period` and `salary_currency` (defaults to `USD` when no marker is present). Values are not converted between periods or currencies, so filter on `salary_period` and `salary_currency` before aggregating. Ranges are split on a plain hyphen (`-`).

**`stg_job_skills`**: one row per `(job_id, skill_keyword)`, keywords trimmed.

**`stg_job_postings_current`**: ephemeral model that keeps the latest scrape per `job_id` up to the `as_of` variable (default `2026-01-01`, set in `dbt_project.yml`). It is the source for the snapshot.

### Intermediate
**`int_skill_observations`**: re-grains skills from one row per (job, keyword) to one row per skill, with `postings_with_skill`.

### Marts
| Model | Grain | Notes |
|---|---|---|
| `fct_job_postings` | one row per job posting, latest scrape wins | incremental (`merge` on `job_id`); salary, benefits and job attributes |
| `dim_company` | one row per company | `total_job_postings`, `avg_salary_year` (USD, yearly only) |
| `dim_skill` | one row per skill | taxonomy from the seed plus `postings_with_skill` |
| `bridge_job_skills` | one row per (job, skill keyword) | links jobs to skills, restricted to jobs in the fact table |

**Incremental loading.** `fct_job_postings` keeps the most recent scrape of each job (`ROW_NUMBER()` over `job_id` ordered by `searched_at`). On later runs it only reads rows with a `search_date` newer than the latest one already loaded, and merges them on `job_id`, so re-scraped jobs are updated in place and new jobs are inserted. Use `dbt run --select fct_job_postings --full-refresh` to rebuild it from scratch.

Column descriptions live in `staging.yml`, `intermediate.yml` and `marts.yml` and are written to Databricks as comments (`persist_docs`).

## Macros

| Macro | Purpose |
|---|---|
| `parse_salary(part)` | Parses the `min` or `max` bound from the salary text |
| `slugify(text)` | Turns a keyword into a column suffix (`Paid time off` → `paid_time_off`) |
| `generate_schema_name` | Uses custom schema names as written (`staging`, not `default_staging`) |

## Testing

| Type | Examples |
|---|---|
| Generic (built in) | `unique`, `not_null`, `accepted_values` (`search_term`, `job_schedule_type`), `relationships` (bridge to fact and dimensions) |
| Generic (custom) | `non_negative`, applied to the salary columns (`tests/generic/`) |
| Singular | `assert_salaries_sane`: warns on yearly USD salaries of 100k or more |
| Unit | `test_parse_salary_shape`: checks salary parsing on a range, a single value and no salary |

```bash
dbt test
dbt test --select "test_type:unit"
```

## Snapshots

`job_postings_snapshot` keeps the history of each posting (SCD type 2) using the `check` strategy on job and salary attributes and `searched_at` as the data time. Run it with `dbt snapshot`.

## Analyses

- `in_demand_skills`: share of postings that mention each skill, optionally for one role (`--vars '{job_title: "Data Engineer"}'`). Run it with `dbt show --select in_demand_skills`.
- `jinja_example`: posting counts per search term, built with a Jinja loop and `dbt_utils.get_column_values`.

## Getting started

### Prerequisites
- Python 3.13+ and [uv](https://docs.astral.sh/uv/getting-started/installation/)
- A Databricks workspace with a SQL warehouse and the raw tables available
- A Databricks personal access token with **write** access to SQL (a read-only token cannot create schemas or views)

### 1. Install dependencies
```bash
uv sync
cd analytics
dbt deps
```

### 2. Configure your connection
Create `~/.dbt/profiles.yml` (never commit this file):

```yaml
databricks:
  target: dev
  outputs:
    dev:
      type: databricks
      catalog: dev
      schema: default
      host: <your-workspace>.cloud.databricks.com
      http_path: /sql/1.0/warehouses/<warehouse-id>
      token: <your-personal-access-token>
      threads: 4
```

### 3. Check the connection and build
```bash
dbt debug
dbt seed
dbt build
```

Models are created in the target catalog under the schema of their layer: `dev.staging`, `dev.intermediate`, `dev.marts`.

## Useful commands

```bash
dbt ls                                   # list models, tests and sources
dbt build                                # seeds, models and tests
dbt snapshot                             # update the snapshot
dbt docs generate && dbt docs serve      # browse the documentation (add --port 8081 if 8080 is taken)
```

## Exploring the data in VS Code

Databricks is connected to VS Code through the [SQLTools](https://marketplace.visualstudio.com/items?itemName=mtxr.sqltools) extension with the Databricks driver, to browse catalogs and run ad-hoc queries without leaving the editor.

![SQLTools connections in VS Code: dev, prod and raw](docs/images/sqltools-connections.png)

The dbt staging models appear as views in the `dev` catalog:

![dev catalog in SQLTools showing the stg_job_postings and stg_job_skills views](docs/images/dev-staging-views.png)

| Connection | Catalog | Used for |
|---|---|---|
| `raw` | `raw` | Source tables loaded by the scraper |
| `dev` | `dev` | dbt models built for development |
| `prod` | `prod` | Production models |

## Known issues and next steps

- **Rows with no `job_id`:** `fct_job_postings` now keeps one row per `job_id`, but postings with a null `job_id` collapse into a single row, so `not_null` on `job_id` can still fail. Decide whether to filter them out.
- **Incremental edge case:** a job re-scraped on the same `search_date` as the latest loaded date is not picked up until a later date arrives or you run `--full-refresh`.
- Ranges in the salary parser are split on a plain hyphen, so an en-dash (`–`) is not recognised.
- `job_schedule_type` has values outside the accepted list (the test is set to warn).
- `assert_salaries_sane` reads `dev.staging.stg_job_postings` directly instead of `ref()`.
- Planned: more marts and analyses (salary comparisons, top skills per role), and a `prod` target run.

## Security

Credentials stay out of the repository: `profiles.yml` and `.env` are git-ignored, and so are `logs/` and `.vscode/`.
