-- ============================================================
-- Implicit Conversion Detection
-- Finds cached query plans containing CONVERT_IMPLICIT operators.
-- Implicit conversions occur when compared columns/parameters have
-- mismatched data types (e.g., VARCHAR vs NVARCHAR, INT vs BIGINT).
-- They prevent index seeks and force full scans, often silently
-- killing performance at scale.
--
-- Fix: match parameter data types to the column definition,
-- or alter the column/index to match the application type.
-- ============================================================

SELECT TOP 50
    DB_NAME(t.[dbid])                                                       AS [Database Name],
    OBJECT_NAME(t.objectid, t.[dbid])                                      AS [Object Name],
    SUBSTRING(
        t.[text],
        (qs.statement_start_offset / 2) + 1,
        (CASE qs.statement_end_offset
            WHEN -1 THEN DATALENGTH(t.[text])
            ELSE qs.statement_end_offset
        END - qs.statement_start_offset) / 2 + 1
    )                                                                       AS [Statement Text],
    t.[text]                                                                AS [Full Batch Text],
    qs.execution_count                                                      AS [Execution Count],
    qs.last_execution_time                                                  AS [Last Executed],
    qs.creation_time                                                        AS [Plan Compiled On],
    qs.total_worker_time                                                    AS [Total CPU (µs)],
    qs.total_worker_time / NULLIF(qs.execution_count, 0)                   AS [Avg CPU (µs)],
    qs.max_worker_time                                                      AS [Max CPU (µs)],
    qs.total_elapsed_time / NULLIF(qs.execution_count, 0)                  AS [Avg Elapsed (µs)],
    qs.max_elapsed_time                                                     AS [Max Elapsed (µs)],
    qs.total_logical_reads                                                  AS [Total Logical Reads],
    qs.total_logical_reads / NULLIF(qs.execution_count, 0)                 AS [Avg Logical Reads],
    qs.max_logical_reads                                                    AS [Max Logical Reads],
    qs.total_physical_reads                                                 AS [Total Physical Reads],
    qs.total_physical_reads / NULLIF(qs.execution_count, 0)                AS [Avg Physical Reads],
    qs.max_physical_reads                                                   AS [Max Physical Reads],
    qs.total_logical_writes                                                 AS [Total Logical Writes],
    qs.total_logical_writes / NULLIF(qs.execution_count, 0)                AS [Avg Logical Writes],
    qs.total_rows / NULLIF(qs.execution_count, 0)                          AS [Avg Rows Returned],
    qs.total_rows                                                           AS [Total Rows Returned],
    qs.query_hash                                                           AS [Query Hash],
    qs.query_plan_hash                                                      AS [Query Plan Hash],
    qp.query_plan                                                           AS [Query Plan]
FROM sys.dm_exec_query_stats AS qs WITH (NOLOCK)
CROSS APPLY sys.dm_exec_sql_text(qs.plan_handle) AS t
CROSS APPLY sys.dm_exec_query_plan(qs.plan_handle) AS qp
WHERE CAST(qp.query_plan AS NVARCHAR(MAX)) LIKE '%CONVERT_IMPLICIT%'
  AND t.[dbid] = DB_ID()
ORDER BY qs.total_worker_time DESC
OPTION (RECOMPILE);
