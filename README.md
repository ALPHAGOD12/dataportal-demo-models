# Data Portal Demo Models

Demo dbt project used by [Data Portal](https://github.com/ALPHAGOD12/dataPortal) for PR creation testing.

## Structure

```
models/
  bronze/       - Raw data ingestion layer
  silver/       - Cleaned and typed data
  intermediate/ - Business logic aggregations
  gold/         - Final reporting tables
  semantic/     - Semantic layer definitions
```

## Usage

This repo is automatically managed by the Data Portal backend.
PRs are created here when users approve data pipeline changes in the UI.
