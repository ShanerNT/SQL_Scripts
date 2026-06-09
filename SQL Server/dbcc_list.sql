-- ============================================================
-- DBCC Command Reference
-- Common DBCC commands for SQL Server administration,
-- performance troubleshooting, and maintenance.
-- Commands that require parameters or are destructive are
-- commented out by default — uncomment and edit as needed.
-- ============================================================


-- ============================================================
-- CACHE MANAGEMENT
-- ============================================================

-- Clear the buffer pool (data page cache).
-- Forces the next execution of every query to read from disk.
-- WARNING: Never run in production — causes a massive I/O spike
-- and severe performance degradation for all concurrent workloads.
-- DBCC DROPCLEANBUFFERS;

-- Clear the procedure cache (all compiled execution plans).
-- Every query must recompile on next execution.
-- WARNING: Dev/test only. Hits all queries simultaneously,
-- causing plan recompilation storms on busy instances.
-- DBCC FREEPROCCACHE;

-- Remove a single plan from cache by its plan_handle.
-- Safer than FREEPROCCACHE — only affects one query.
-- Find plan_handle in sys.dm_exec_query_stats or sys.dm_exec_cached_plans.
-- DBCC FREEPROCCACHE (<plan_handle>);


-- ============================================================
-- DATABASE / FILE MAINTENANCE
-- ============================================================

-- Shrink a database to reclaim unused allocated space.
-- Second arg = target % of free space to leave in each file.
-- WARNING: Causes severe index fragmentation. Only use after
-- large bulk deletes and only if you will immediately rebuild indexes.
-- File will not shrink below its actual used data size.
-- Check current files first: EXEC sp_helpfile
-- DBCC SHRINKDATABASE (DatabaseName, 10);  -- leave 10% free

-- Shrink a specific file to a target size (MB).
-- DBCC SHRINKFILE (LogicalFileName, TargetSizeMB);

-- Check transaction log space usage across all databases.
-- Useful when log backups are failing, log file is growing,
-- or you suspect log truncation is not occurring.
DBCC SQLPERF(LOGSPACE);


-- ============================================================
-- INTEGRITY CHECKS
-- ============================================================

-- Full database consistency check — validates all objects.
-- Detects corruption caused by bad hardware, memory errors, or I/O failures.
-- Repair options (use only if no other recourse):
--   REPAIR_REBUILD       = fixes non-data-loss errors (index rebuilds, etc.)
--   REPAIR_ALLOW_DATA_LOSS = last resort; may drop corrupted data
-- Run during low-traffic windows. Can take hours on large databases.
-- DBCC CHECKDB (DatabaseName) WITH NO_INFOMSGS, ALL_ERRORMSGS;

-- Check a single table for consistency errors (faster scope).
-- DBCC CHECKTABLE ('SchemaName.TableName') WITH NO_INFOMSGS;

-- Check allocation structures only (faster than full CHECKDB).
-- Does not validate row-level data integrity.
-- DBCC CHECKALLOC (DatabaseName) WITH NO_INFOMSGS;

-- Check catalog metadata consistency (system tables).
-- DBCC CHECKCATALOG (DatabaseName);


-- ============================================================
-- SESSION / QUERY DIAGNOSTICS
-- ============================================================

-- Show the most recent query submitted by a session (SPID).
-- Useful for identifying what a blocking or long-running session is doing.
-- Find active SPIDs:
--   SELECT spid, loginame, status, cmd, blocked, waittype, lastwaittype
--   FROM sys.sysprocesses WHERE spid > 50 ORDER BY cpu DESC
-- DBCC INPUTBUFFER (SPID);

-- Show all open transactions and which session holds them.
-- Useful for diagnosing long-running transactions blocking others.
DBCC OPENTRAN;

-- Dump detailed memory usage by memory clerk type.
-- Useful for diagnosing memory pressure or unexpected allocations.
-- DBCC MEMORYSTATUS;


-- ============================================================
-- STATISTICS / USAGE
-- ============================================================

-- Correct internal row count and page count metadata for all tables.
-- Run when sp_spaceused returns obviously wrong values.
-- 0 = current database. WITH NO_INFOMSGS suppresses "rows updated" noise.
-- DBCC UPDATEUSAGE (0) WITH NO_INFOMSGS;

-- Show index fragmentation for a table (legacy syntax).
-- Prefer sys.dm_db_index_physical_stats for modern queries.
-- DBCC SHOWCONTIG (TableName);


-- ============================================================
-- TRACE FLAGS
-- ============================================================

-- Show all currently enabled trace flags (instance-wide and session).
DBCC TRACESTATUS (-1);

-- Enable a trace flag globally across all sessions.
-- -1 = apply globally; omit for session-only.
-- DBCC TRACEON (TraceFlag, -1);

-- Disable a trace flag.
-- DBCC TRACEOFF (TraceFlag, -1);
