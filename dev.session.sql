SELECT 
    search_term,
    COUNT(*) AS postings
FROM dev.default_staging.stg_job_postings
GROUP BY search_term