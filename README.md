# dbt + Databricks Pipeline

A dbt project that transforms scraped job-posting data stored in Databricks into clean, documented models ready for analysis.

## Overview

Raw job postings and their extracted skills live in a Databricks catalog (`raw.jobs`). This project reads them as dbt sources and builds a staging layer on top: renaming columns, trimming text, parsing salary text and benefits, and dropping rows where the scraper reported an error.

```
raw.jobs.raw_job_postings ──► staging.stg_job_postings
raw.jobs.raw_job_skills   ──► staging.stg_job_skills
```

## Project status

| Layer | Status |
|---|---|
| Sources | Done: `raw_job_postings`, `raw_job_skills` |
| Staging | Done: `stg_job_postings`, `stg_job_skills` |
| Intermediate | Planned |
| Marts | Planned |

## Tech stack

- [dbt Core](https://docs.getdbt.com/) with the [dbt-databricks](https://github.com/databricks/dbt-databricks) adapter
- Databricks SQL warehouse (Unity Catalog)
- Python 3.13 with [uv](https://docs.astral.sh/uv/) for dependency management

## Repository structure

```
.
├── analytics/                  # the dbt project
│   ├── dbt_project.yml
│   ├── packages.yml            # dbt packages (dbt_utils)
│   ├── analyses/               # Jinja examples (not materialized)
│   ├── macros/                 # reusable Jinja macros
│   └── models/
│       ├── sources.yml         # raw tables
│       └── staging/
│           ├── staging.yml     # model and column descriptions
│           ├── stg_job_postings.sql
│           └── stg_job_skills.sql
├── src/                        # Python package stub
├── pyproject.toml              # dependencies
└── uv.lock
```

## Models

### `stg_job_postings`
One row per posting per scrape day. Rows flagged with `error` by the scraper are removed. Company names are trimmed, the `via ` prefix is stripped from the posting platform (`source_platform`), and `search_time` is renamed `searched_at`.

The raw `job_extensions_raw` JSON array is parsed and turned into boolean flags, generated with a Jinja loop over a list of keywords at the top of the model:

| Column | True when the posting lists... |
|---|---|
| `has_no_degree_mentioned` | No degree mentioned |
| `has_health_insurance` | Health insurance |
| `has_dental_insurance` | Dental insurance |
| `has_paid_time_off` | Paid time off |

To add another flag, add its exact text to the `extension_keywords` list in [`stg_job_postings.sql`](analytics/models/staging/stg_job_postings.sql) and describe the new column in `staging.yml`.

#### Salary parsing
The free-text `job_salary` is split into structured columns:

| Column | Meaning |
|---|---|
| `salary_min` | Lower bound, with `K` and `M` suffixes expanded |
| `salary_max` | Upper bound (equals `salary_min` for a single value) |
| `salary_avg` | Midpoint of the two |
| `salary_period` | `year`, `month`, `week`, `day` or `hour` |
| `salary_currency` | Currency marker, defaulting to `USD` when a salary has none |

Values are not converted between pay periods or currencies, so filter on `salary_period` and `salary_currency` before comparing or aggregating. Ranges are currently split on a plain hyphen (`-`).

### `stg_job_skills`
One row per `(job_id, skill_keyword)` pair. Skill keywords are trimmed.

Column descriptions are defined in [`staging.yml`](analytics/models/staging/staging.yml) and written to Databricks as comments (`persist_docs` is enabled).

## Macros

| Macro | Purpose |
|---|---|
| `parse_salary(part)` | Parses the `min` or `max` bound out of the salary text |
| `slugify(text)` | Turns a keyword into a column-name suffix (`Paid time off` → `paid_time_off`) |
| `generate_schema_name` | Uses custom schema names as written (`staging`, not `default_staging`) |

## Getting started

### Prerequisites
- Python 3.13+
- [uv](https://docs.astral.sh/uv/getting-started/installation/)
- A Databricks workspace with a SQL warehouse and the raw tables available
- A Databricks personal access token with **write** access to SQL (a read-only token cannot create schemas or views)

### 1. Install dependencies
```bash
uv sync
cd analytics
dbt deps        # install dbt packages
cd ..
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
cd analytics
dbt debug
dbt build
```

Models are created in the target catalog under the schema set for their layer, for example `dev.staging`.

## Exploring the data in VS Code

Databricks is connected to VS Code through the [SQLTools](https://marketplace.visualstudio.com/items?itemName=mtxr.sqltools) extension with the Databricks driver. It is used to browse the catalogs and run ad-hoc queries against the raw data and the dbt models without leaving the editor.

![SQLTools connections in VS Code: dev, prod and raw](docs/images/sqltools-connections.png)

The dbt staging models appear as views in the `dev` catalog:

![dev catalog in SQLTools showing the stg_job_postings and stg_job_skills views](docs/images/dev-staging-views.png)

| Connection | Catalog | Used for |
|---|---|---|
| `raw` | `raw` | Source tables loaded by the scraper |
| `dev` | `dev` | dbt models built for development |
| `prod` | `prod` | Production models |

## Useful commands

```bash
dbt ls          # list models and sources
dbt build       # run models and tests
dbt docs generate && dbt docs serve   # browse the documentation
```

## Security

Credentials stay out of the repository: `profiles.yml` and `.env` are git-ignored, and so are `logs/` and `.vscode/`.
