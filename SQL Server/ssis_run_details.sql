/*======================================================================
  SSIS package run analysis  (SQL Server 2022 / SSISDB)
  ----------------------------------------------------------------------
  Per-task duration breakdown for a single package run, with a historical
  baseline (average per-task duration over the prior N days) so you can
  see which task is slower than its norm.

  PARAMETERS
    @PackageName  required. e.g. N'MyPackage.dtsx'
    @FolderName   optional. NULL = match any folder.
    @ProjectName  optional. NULL = match any project.
    @RunDate      optional. NULL = latest run. Otherwise the latest run
                  that STARTED on that calendar date.
    @PriorDays    optional. NULL = 7. Baseline window = [target_start - N days,
                  target_start), excluding the target run itself.

  WHAT YOU GET
    Result set 1: run-level summary (this run vs avg run over the window)
    Result set 2: one row per task, ordered by duration desc, with:
        duration, baseline avg duration, delta, % vs baseline,
        exec count (loop iterations), fail count,
        rows moved (Verbose logging only), error/warning counts, last error.

  LOGGING-LEVEL NOTES
    - Durations + errors/warnings: Basic logging and up (almost always present).
    - rows_sent (data volume): Verbose only. Column is NULL otherwise.
    - Component phase timing (bottom, commented out): Performance/Verbose only.
    - History depends on SSISDB retention (catalog property RETENTION_WINDOW,
      default 365 days). No retained runs in the window = empty baseline.
======================================================================*/

DECLARE @PackageName sysname        = N'MyPackage.dtsx';   -- <<< set this
DECLARE @FolderName  sysname        = NULL;
DECLARE @ProjectName sysname        = NULL;
DECLARE @RunDate     date           = NULL;
DECLARE @PriorDays   int            = NULL;

SET @PriorDays = ISNULL(@PriorDays, 7);

/*--------------------------------------------------------------------
  1) Resolve the target execution and capture its folder/project/package
     so the baseline compares the exact same package.
--------------------------------------------------------------------*/
DECLARE @ExecutionId bigint,
        @TgtFolder   sysname,
        @TgtProject  sysname,
        @TgtPackage  sysname,
        @TgtStatus   int,
        @TgtStart    datetimeoffset(7),
        @TgtEnd      datetimeoffset(7);

SELECT TOP (1)
       @ExecutionId = e.execution_id,
       @TgtFolder   = e.folder_name,
       @TgtProject  = e.project_name,
       @TgtPackage  = e.package_name,
       @TgtStatus   = e.[status],
       @TgtStart    = e.start_time,
       @TgtEnd      = e.end_time
FROM   SSISDB.[catalog].executions AS e
WHERE  e.package_name = @PackageName
  AND (@FolderName  IS NULL OR e.folder_name  = @FolderName)
  AND (@ProjectName IS NULL OR e.project_name = @ProjectName)
  AND (@RunDate     IS NULL OR CAST(e.start_time AS date) = @RunDate)
ORDER BY e.start_time DESC;

IF @ExecutionId IS NULL
    THROW 50000, 'No matching SSIS execution found for the given parameters.', 1;

/*--------------------------------------------------------------------
  2) Run-level summary: this run vs the average run over the window.
--------------------------------------------------------------------*/
DECLARE @BaseRunCount  int,
        @BaseAvgRunSec  decimal(18,1);

SELECT @BaseRunCount = COUNT(*),
       @BaseAvgRunSec = AVG(CAST(DATEDIFF(SECOND, b.start_time, b.end_time) AS decimal(18,1)))
FROM   SSISDB.[catalog].executions AS b
WHERE  b.folder_name  = @TgtFolder
  AND  b.project_name = @TgtProject
  AND  b.package_name = @TgtPackage
  AND  b.execution_id <> @ExecutionId
  AND  b.start_time  >= DATEADD(DAY, -@PriorDays, @TgtStart)
  AND  b.start_time  <  @TgtStart
  AND  b.[status]     = 7;          -- succeeded only. Remove this line to include all runs.

SELECT
    @ExecutionId                                              AS execution_id,
    @TgtFolder                                                AS folder_name,
    @TgtProject                                               AS project_name,
    @TgtPackage                                               AS package_name,
    CASE @TgtStatus WHEN 1 THEN 'created' WHEN 2 THEN 'running'
                    WHEN 3 THEN 'canceled' WHEN 4 THEN 'failed'
                    WHEN 5 THEN 'pending'  WHEN 6 THEN 'ended unexpectedly'
                    WHEN 7 THEN 'succeeded' WHEN 8 THEN 'stopping'
                    WHEN 9 THEN 'completed' ELSE CONVERT(varchar,@TgtStatus) END AS run_status,
    @TgtStart                                                 AS run_start,
    @TgtEnd                                                   AS run_end,
    DATEDIFF(SECOND, @TgtStart, @TgtEnd)                      AS run_duration_sec,
    @PriorDays                                                AS baseline_window_days,
    @BaseRunCount                                             AS baseline_run_count,
    @BaseAvgRunSec                                            AS baseline_avg_run_sec,
    DATEDIFF(SECOND, @TgtStart, @TgtEnd) - @BaseAvgRunSec     AS run_delta_sec_vs_baseline;

/*--------------------------------------------------------------------
  3) Per-task breakdown for the target run, with per-task baseline.
--------------------------------------------------------------------*/
;WITH baseline_execs AS (
    -- runs that fall inside the window (excluding the target run)
    SELECT e.execution_id
    FROM   SSISDB.[catalog].executions AS e
    WHERE  e.folder_name  = @TgtFolder
      AND  e.project_name = @TgtProject
      AND  e.package_name = @TgtPackage
      AND  e.execution_id <> @ExecutionId
      AND  e.start_time  >= DATEADD(DAY, -@PriorDays, @TgtStart)
      AND  e.start_time  <  @TgtStart
      AND  e.[status]     = 7          -- succeeded only; remove to include all
),
baseline_per_run AS (
    -- collapse loop iterations within each historical run first
    SELECT es.execution_path,
           es.execution_id,
           SUM(CAST(es.execution_duration AS bigint)) AS run_path_ms
    FROM   SSISDB.[catalog].executable_statistics AS es
    WHERE  es.execution_id IN (SELECT execution_id FROM baseline_execs)
    GROUP BY es.execution_path, es.execution_id
),
baseline_avg AS (
    -- then average across runs => "typical" total time for this task
    SELECT execution_path,
           AVG(CAST(run_path_ms AS float)) AS avg_duration_ms,
           COUNT(*)                        AS runs_counted
    FROM   baseline_per_run
    GROUP BY execution_path
),
cur AS (
    -- the target run, one row per task (path), loop iterations summed
    SELECT es.execution_path,
           ex.executable_name,
           MIN(es.start_time)                          AS task_start,
           MAX(es.end_time)                            AS task_end,
           SUM(CAST(es.execution_duration AS bigint))  AS duration_ms,
           COUNT(*)                                    AS exec_count,
           SUM(CASE WHEN es.execution_result = 1 THEN 1 ELSE 0 END) AS fail_count
    FROM   SSISDB.[catalog].executable_statistics AS es
    LEFT JOIN SSISDB.[catalog].executables AS ex
           ON ex.execution_id = es.execution_id
          AND ex.executable_id = es.executable_id
    WHERE  es.execution_id = @ExecutionId
    GROUP BY es.execution_path, ex.executable_name
),
rows_cte AS (
    -- data volume per data flow task. Verbose logging only; NULL otherwise.
    -- rows_sent is per pipeline path, so this sums every arrow in the DFT.
    SELECT ds.task_name,
           SUM(CAST(ds.rows_sent AS bigint)) AS rows_sent_total
    FROM   SSISDB.[catalog].execution_data_statistics AS ds
    WHERE  ds.execution_id = @ExecutionId
    GROUP BY ds.task_name
),
msgs AS (
    -- error / warning counts per task
    SELECT em.execution_path,
           SUM(CASE WHEN em.event_name = 'OnError'   THEN 1 ELSE 0 END) AS error_count,
           SUM(CASE WHEN em.event_name = 'OnWarning' THEN 1 ELSE 0 END) AS warning_count
    FROM   SSISDB.[catalog].event_messages AS em
    WHERE  em.operation_id = @ExecutionId
      AND  em.event_name IN ('OnError','OnWarning')
    GROUP BY em.execution_path
)
SELECT
    cur.execution_path,
    cur.executable_name                                      AS task_name,
    cur.exec_count,                                          -- >1 means inside a loop
    cur.task_start,
    cur.task_end,
    cur.duration_ms,
    CAST(cur.duration_ms / 1000.0 AS decimal(18,2))          AS duration_sec,
    CAST(ba.avg_duration_ms AS decimal(18,0))                AS baseline_avg_ms,
    CAST(ba.avg_duration_ms / 1000.0 AS decimal(18,2))       AS baseline_avg_sec,
    ba.runs_counted                                          AS baseline_runs,
    CAST(cur.duration_ms - ba.avg_duration_ms AS decimal(18,0)) AS delta_ms,
    CAST( (cur.duration_ms - ba.avg_duration_ms)
          / NULLIF(ba.avg_duration_ms,0) * 100.0 AS decimal(18,1)) AS pct_vs_baseline,
    rc.rows_sent_total,                                      -- NULL unless Verbose
    cur.fail_count,
    ISNULL(m.error_count,0)                                  AS error_count,
    ISNULL(m.warning_count,0)                                AS warning_count,
    le.last_error_message,
    le.last_error_time
FROM       cur
LEFT JOIN  baseline_avg AS ba ON ba.execution_path = cur.execution_path
LEFT JOIN  rows_cte     AS rc ON rc.task_name      = cur.executable_name
LEFT JOIN  msgs         AS m  ON m.execution_path   = cur.execution_path
OUTER APPLY (
    SELECT TOP (1) em.message AS last_error_message, em.message_time AS last_error_time
    FROM   SSISDB.[catalog].event_messages AS em
    WHERE  em.operation_id   = @ExecutionId
      AND  em.event_name     = 'OnError'
      AND  em.execution_path = cur.execution_path
    ORDER BY em.message_time DESC
) AS le
ORDER BY cur.duration_ms DESC;     -- biggest time sinks first

/*======================================================================
  OPTIONAL DEEP DIVE: component phase timing inside data flows.
  Requires Performance or Verbose logging. Run separately once you've
  found a slow Data Flow Task above. Phases like ProcessInput /
  PrimeOutput tell you whether time is in a source, transform, or
  destination component.
------------------------------------------------------------------------
;WITH cp AS (
    SELECT task_name, subcomponent_name, phase,
           SUM(DATEDIFF(MILLISECOND, start_time, end_time)) AS phase_ms,
           COUNT(*) AS phase_rows
    FROM   SSISDB.[catalog].execution_component_phases
    WHERE  execution_id = <PUT_EXECUTION_ID_HERE>
    GROUP BY task_name, subcomponent_name, phase
)
SELECT task_name, subcomponent_name, phase, phase_ms,
       CAST(phase_ms/1000.0 AS decimal(18,2)) AS phase_sec, phase_rows
FROM   cp
ORDER BY phase_ms DESC;
======================================================================*/