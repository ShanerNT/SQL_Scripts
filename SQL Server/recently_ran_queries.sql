-- ============================================================
-- Recently Executed Queries
-- Shows the most recently executed queries from the plan cache,
-- ordered by last execution time descending.
--
-- Useful for:
--   - Seeing exactly what ran just before a performance incident
--   - Spotting unexpected ad-hoc queries or ETL activity
--   - Getting a baseline read/write profile for recent workload
--
-- Note: Only reflects queries still present in the plan cache.
-- Plans evicted under memory pressure will not appear here.
-- All times are in milliseconds.
-- ============================================================

SELECT TOP 50
    DB_NAME(dest.[dbid])                                                        AS [Database Name],
    OBJECT_NAME(dest.objectid, dest.[dbid])                                    AS [Object Name],
    SUBSTRING(
        dest.[text],
        (deqs.statement_start_offset / 2) + 1,
        (CASE deqs.statement_end_offset
            WHEN -1 THEN DATALENGTH(dest.[text])
            ELSE deqs.statement_end_offset
        END - deqs.statement_start_offset) / 2 + 1
    )                                                                           AS [Statement Text],
    dest.[text]                                                                 AS [Full Batch Text],
    deqs.last_execution_time                                                    AS [Last Executed],
    deqs.execution_count                                                        AS [Execution Count],
    deqs.creation_time                                                          AS [Plan Compiled On],
    deqs.max_elapsed_time / 1000                                               AS [Max Elapsed (ms)],
    (deqs.total_elapsed_time / 1000) / NULLIF(deqs.execution_count, 0)        AS [Avg Elapsed (ms)],
    deqs.max_worker_time / 1000                                                AS [Max CPU (ms)],
    (deqs.total_worker_time / 1000) / NULLIF(deqs.execution_count, 0)         AS [Avg CPU (ms)],
    deqs.max_logical_reads                                                      AS [Max Logical Reads],
    deqs.total_logical_reads / NULLIF(deqs.execution_count, 0)                AS [Avg Logical Reads],
    deqs.max_physical_reads                                                     AS [Max Physical Reads],
    deqs.total_physical_reads / NULLIF(deqs.execution_count, 0)               AS [Avg Physical Reads],
    deqs.max_logical_writes                                                     AS [Max Logical Writes],
    deqs.total_logical_writes / NULLIF(deqs.execution_count, 0)               AS [Avg Logical Writes],
    deqs.total_rows / NULLIF(deqs.execution_count, 0)                         AS [Avg Rows Returned],
    ISNULL(deqs.execution_count / NULLIF(DATEDIFF(SECOND, deqs.creation_time, GETDATE()), 0), 0) AS [Executions/Sec],
    deqs.query_hash                                                             AS [Query Hash],
    deqs.query_plan_hash                                                        AS [Query Plan Hash],
    deqp.query_plan                                                             AS [Query Plan]
FROM sys.dm_exec_query_stats AS deqs WITH (NOLOCK)
CROSS APPLY sys.dm_exec_sql_text(deqs.sql_handle) AS dest
CROSS APPLY sys.dm_exec_query_plan(deqs.plan_handle) AS deqp
ORDER BY deqs.last_execution_time DESC
OPTION (RECOMPILE);
