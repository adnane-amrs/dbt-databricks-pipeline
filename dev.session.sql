SELECT table_name, column_name, comment
FROM dev.information_schema.columns
WHERE table_schema = 'default_staging'
    AND table_name IN ('stg_job_postings', 'stg_job_skills')
ORDER BY table_name, ordinal_position;