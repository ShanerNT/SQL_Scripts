-- ============================================================
-- Top Wait Statistics
-- Shows the most significant wait types since the last server
-- restart or manual stats reset.
-- To reset: DBCC SQLPERF('sys.dm_os_wait_stats', CLEAR)
--
-- Key columns:
--   Total Wait (s)      = total cumulative time spent waiting
--   Resource Wait (s)   = time actually blocked on the resource
--   Signal Wait (s)     = time on the runnable queue AFTER the resource
--                         became available (high = CPU pressure)
--   Avg Wait (s)        = average wait per waiting task
--   % of Total Waits    = this wait type's share of all wait time
--   Cumulative %        = running total (query stops at 99% threshold)
--
-- Common high-impact wait types to investigate:
--   PAGEIOLATCH_*       = reading data pages from disk (I/O bottleneck)
--   LCK_M_*            = lock waits (blocking / contention)
--   CXPACKET           = parallelism; may indicate DOP issues
--   WRITELOG            = log flush waits (slow storage or large transactions)
--   RESOURCE_SEMAPHORE  = memory grants (queries waiting for sort/hash memory)
--   SOS_SCHEDULER_YIELD = CPU pressure / long-running queries
-- ============================================================

WITH Waits AS (
    SELECT
        wait_type,
        waiting_tasks_count,
        wait_time_ms / 1000.0                                               AS wait_time_s,
        signal_wait_time_ms / 1000.0                                       AS signal_wait_time_s,
        (wait_time_ms - signal_wait_time_ms) / 1000.0                     AS resource_wait_time_s,
        max_wait_time_ms / 1000.0                                          AS max_wait_time_s,
        100.0 * wait_time_ms / SUM(wait_time_ms) OVER ()                  AS pct,
        ROW_NUMBER() OVER (ORDER BY wait_time_ms DESC)                     AS rn
    FROM sys.dm_os_wait_stats
    WHERE wait_type NOT IN (
        -- Benign background and idle waits filtered to reduce noise
        'SLEEP_TASK', 'SLEEP_SYSTEMTASK', 'SLEEP_DBSTARTUP',
        'SLEEP_DCOMSTARTUP', 'SLEEP_MASTERDBREADY', 'SLEEP_MASTERMDREADY',
        'SLEEP_MASTERUPGRADED', 'SLEEP_MSDBSTARTUP', 'SLEEP_TEMPDBSTARTUP',
        'SLEEP_TDESMGR', 'SLEEP_TRAN_DELETED',
        'CLR_AUTO_EVENT', 'CLR_MANUAL_EVENT', 'CLR_SEMAPHORE',
        'DISPATCHER_QUEUE_SEMAPHORE', 'DBMIRROR_EVENTS_QUEUE',
        'SQLTRACE_BUFFER_FLUSH', 'SQLTRACE_INCREMENTAL_FLUSH_SLEEP',
        'WAITFOR', 'LAZYWRITER_SLEEP', 'LOGMGR_QUEUE', 'CHECKPOINT_QUEUE',
        'REQUEST_FOR_DEADLOCK_SEARCH', 'RESOURCE_QUEUE',
        'SERVER_IDLE_CHECK', 'HADR_WORK_QUEUE',
        'HADR_FILESTREAM_IOMGR_IOCOMPLETION',
        'HADR_DATABASE_WAIT_FOR_TRANSITION_TO_VERSIONING',
        'BROKER_TO_FLUSH', 'BROKER_TASK_STOP', 'BROKER_EVENTHANDLER',
        'BROKER_TRANSMITTER', 'BROKER_SERVICE_GROUP_FLUSH',
        'FT_IFTS_SCHEDULER_IDLE_WAIT',
        'XE_TIMER_EVENT', 'XE_DISPATCHER_WAIT', 'XE_DISPATCHER_JOIN',
        'WAIT_XTP_OFFLINE_CKPT_NEW_LOG'
    )
)
SELECT
    W1.wait_type                                                            AS [Wait Type],
    W1.waiting_tasks_count                                                  AS [Waiting Tasks],
    CAST(W1.wait_time_s              AS DECIMAL(14, 2))                    AS [Total Wait (s)],
    CAST(W1.resource_wait_time_s     AS DECIMAL(14, 2))                    AS [Resource Wait (s)],
    CAST(W1.signal_wait_time_s       AS DECIMAL(14, 2))                    AS [Signal Wait (s)],
    CAST(W1.max_wait_time_s          AS DECIMAL(14, 2))                    AS [Max Single Wait (s)],
    CAST(
        W1.wait_time_s / NULLIF(W1.waiting_tasks_count, 0)
    AS DECIMAL(14, 4))                                                      AS [Avg Wait (s)],
    CAST(
        100.0 * W1.signal_wait_time_s / NULLIF(W1.wait_time_s, 0)
    AS DECIMAL(6, 2))                                                       AS [Signal Wait %],
    CAST(W1.pct                      AS DECIMAL(6, 2))                     AS [% of Total Waits],
    CAST(SUM(W2.pct)                 AS DECIMAL(6, 2))                     AS [Cumulative %]
FROM Waits AS W1
INNER JOIN Waits AS W2 ON W2.rn <= W1.rn
GROUP BY
    W1.rn, W1.wait_type, W1.waiting_tasks_count,
    W1.wait_time_s, W1.resource_wait_time_s,
    W1.signal_wait_time_s, W1.max_wait_time_s, W1.pct
HAVING SUM(W2.pct) - W1.pct < 99  -- stop at 99% cumulative threshold
ORDER BY W1.rn
OPTION (RECOMPILE);
