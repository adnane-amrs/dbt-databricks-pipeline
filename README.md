# dbt + Databricks Pipeline

A dbt project that transforms scraped job-posting data stored in Databricks into clean, documented models ready for analysis.

## Overview

Raw job postings and their extracted skills live in a Databricks catalog (`raw.jobs`). This project reads them as dbt sources and builds a staging layer on top: renaming columns, trimming text, and dropping rows where the scraper reported an error.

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
│   ├── analyses/               # Jinja examples (not materialized)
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

### `stg_job_skills`
One row per `(job_id, skill_keyword)` pair. Skill keywords are trimmed.

Column descriptions are defined in [`staging.yml`](analytics/models/staging/staging.yml) and written to Databricks as comments (`persist_docs` is enabled).

## Getting started

### Prerequisites
- Python 3.13+
- [uv](https://docs.astral.sh/uv/getting-started/installation/)
- A Databricks workspace with a SQL warehouse and the raw tables available
- A Databricks personal access token with **write** access to SQL (a read-only token cannot create schemas or views)

### 1. Install dependencies
```bash
uv sync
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

Models are created in the target catalog under schemas named `<schema>_<custom schema>`, for example `dev.default_staging`.

## Exploring the data in VS Code

Databricks is connected to VS Code through the [SQLTools](https://marketplace.visualstudio.com/items?itemName=mtxr.sqltools) extension with the Databricks driver. It is used to browse the catalogs and run ad-hoc queries against the raw data and the dbt models without leaving the editor.

![SQLTools connections in VS Code: dev, prod and raw](docs/images/sqltools-connections.png)

The dbt staging models appear as views in the `dev` catalog, under the `default_staging` schema:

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
