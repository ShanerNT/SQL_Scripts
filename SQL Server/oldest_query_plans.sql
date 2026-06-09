-- ============================================================
-- Oldest Query Plans in Cache
-- Shows execution plans that have been cached the longest,
-- sorted by plan compilation time ascending (oldest first).
--
-- Useful for:
--   - Finding plans that may be stale or based on outdated statistics
--   - Identifying infrequently executed queries that persist in cache
--   - Auditing plan stability before/after statistics updates
--
-- A plan with a very old compilation time and low execution count
-- may indicate a rarely-run batch or an orphaned plan.
-- All times are in milliseconds.
-- ============================================================

SELECT TOP 25
    DB_NAME(t.[dbid])                                                       AS [Database Name],
    OBJECT_NAME(t.objectid, t.[dbid])                                      AS [Object Name],
    SUBSTRING(
        t.[text],
        (s.statement_start_offset / 2) + 1,
        (CASE s.statement_end_offset
            WHEN -1 THEN DATALENGTH(t.[text])
            ELSE s.statement_end_offset
        END - s.statement_start_offset) / 2 + 1
    )                                                                       AS [Statement Text],
    t.[text]                                                                AS [Full Batch Text],
    s.creation_time                                                         AS [Plan Compiled On],
    DATEDIFF(HOUR, s.creation_time, GETDATE())                             AS [Hours in Cache],
    s.last_execution_time                                                   AS [Last Executed],
    DATEDIFF(HOUR, s.last_execution_time, GETDATE())                       AS [Hours Since Last Execution],
    s.execution_count                                                       AS [Execution Count],
    ISNULL(s.execution_count / NULLIF(DATEDIFF(SECOND, s.creation_time, GETDATE()), 0), 0) AS [Executions/Sec],
    s.max_elapsed_time / 1000                                              AS [Max Elapsed (ms)],
    s.min_elapsed_time / 1000                                              AS [Min Elapsed (ms)],
    (s.total_elapsed_time / 1000) / NULLIF(s.execution_count, 0)          AS [Avg Elapsed (ms)],
    s.max_worker_time / 1000                                               AS [Max CPU (ms)],
    (s.total_worker_time / 1000) / NULLIF(s.execution_count, 0)           AS [Avg CPU (ms)],
    s.max_logical_reads                                                     AS [Max Logical Reads],
    s.total_logical_reads / NULLIF(s.execution_count, 0)                  AS [Avg Logical Reads],
    s.max_physical_reads                                                    AS [Max Physical Reads],
    s.total_physical_reads / NULLIF(s.execution_count, 0)                 AS [Avg Physical Reads],
    s.total_rows / NULLIF(s.execution_count, 0)                           AS [Avg Rows Returned],
    s.query_hash                                                            AS [Query Hash],
    s.query_plan_hash                                                       AS [Query Plan Hash],
    u.query_plan                                                            AS [Query Plan]
FROM sys.dm_exec_query_stats AS s WITH (NOLOCK)
CROSS APPLY sys.dm_exec_query_plan(s.plan_handle) AS u
CROSS APPLY sys.dm_exec_sql_text(s.plan_handle) AS t
ORDER BY s.creation_time ASC
OPTION (RECOMPILE);
