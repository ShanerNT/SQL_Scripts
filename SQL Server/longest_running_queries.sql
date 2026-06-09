-- ============================================================
-- Longest Running Queries
-- Identifies the top queries by maximum single elapsed time
-- since the last server restart or plan cache clear.
-- Useful for finding queries that occasionally spike and cause
-- timeouts, even if their average runtime looks acceptable.
--
-- All times are in milliseconds.
-- Sort by [Avg Elapsed (ms)] instead to find consistently slow queries.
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
    s.execution_count                                                       AS [Execution Count],
    s.last_execution_time                                                   AS [Last Executed],
    s.creation_time                                                         AS [Plan Compiled On],
    s.max_elapsed_time / 1000                                              AS [Max Elapsed (ms)],
    s.min_elapsed_time / 1000                                              AS [Min Elapsed (ms)],
    (s.total_elapsed_time / 1000) / NULLIF(s.execution_count, 0)          AS [Avg Elapsed (ms)],
    s.max_worker_time / 1000                                               AS [Max CPU (ms)],
    s.min_worker_time / 1000                                               AS [Min CPU (ms)],
    (s.total_worker_time / 1000) / NULLIF(s.execution_count, 0)           AS [Avg CPU (ms)],
    s.max_logical_reads                                                     AS [Max Logical Reads],
    s.total_logical_reads / NULLIF(s.execution_count, 0)                  AS [Avg Logical Reads],
    s.max_physical_reads                                                    AS [Max Physical Reads],
    s.total_physical_reads / NULLIF(s.execution_count, 0)                 AS [Avg Physical Reads],
    s.max_logical_writes                                                    AS [Max Logical Writes],
    s.total_logical_writes / NULLIF(s.execution_count, 0)                 AS [Avg Logical Writes],
    s.total_rows / NULLIF(s.execution_count, 0)                           AS [Avg Rows Returned],
    ISNULL(s.execution_count / NULLIF(DATEDIFF(SECOND, s.creation_time, GETDATE()), 0), 0) AS [Executions/Sec],
    s.query_hash                                                            AS [Query Hash],
    u.query_plan                                                            AS [Query Plan]
FROM sys.dm_exec_query_stats AS s WITH (NOLOCK)
CROSS APPLY sys.dm_exec_query_plan(s.plan_handle) AS u
CROSS APPLY sys.dm_exec_sql_text(s.plan_handle) AS t
ORDER BY s.max_elapsed_time DESC
OPTION (RECOMPILE);
