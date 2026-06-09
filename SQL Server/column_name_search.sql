/*======================================================================
  Column Search Across Databases
  ----------------------------------------------------------------------
  Finds every column whose name matches %@SearchTerm% across all online
  databases on the instance and returns metadata + row context.

  Toggles (set near the top):
    @SearchTerm       text to match; auto-wrapped in %...% wildcards
    @DatabaseFilter   NULL = all online DBs, or a single DB name to scope
    @IncludeSystemDBs 0 = skip master/tempdb/model/msdb, 1 = include them
    @ComputeNonNull   0 = metadata only (fast)
                      1 = also run COUNT_BIG(col) per matching base-table
                          column to get actual populated counts (SCANS
                          each table - can be slow on large schemas)

  Notes:
    - Table-level row counts come from sys.dm_db_partition_stats and are
      effectively free (no scan). They are NULL for views.
    - NonNullCount only populates for base tables, non-computed columns.
    - Requires VIEW DEFINITION / VIEW DATABASE STATE on the DBs you scan.
======================================================================*/
SET NOCOUNT ON;

DECLARE @SearchTerm       NVARCHAR(255) = N'id';   -- <<< change this
DECLARE @DatabaseFilter   SYSNAME       = NULL;    -- NULL = all DBs
DECLARE @IncludeSystemDBs BIT           = 0;
DECLARE @ComputeNonNull   BIT           = 0;

IF OBJECT_ID('tempdb..#Results') IS NOT NULL DROP TABLE #Results;
CREATE TABLE #Results (
    DatabaseName    SYSNAME,
    SchemaName      SYSNAME,
    ObjectName      SYSNAME,
    ObjectType      NVARCHAR(60),
    ColumnName      SYSNAME,
    OrdinalPosition INT,
    DataType        NVARCHAR(256),
    IsNullable      BIT,
    IsIdentity      BIT,
    IsComputed      BIT,
    IsPrimaryKey    BIT,
    TableRowCount   BIGINT NULL,
    NonNullCount    BIGINT NULL
);

DECLARE @db SYSNAME, @sql NVARCHAR(MAX);

DECLARE db_cur CURSOR LOCAL FAST_FORWARD FOR
    SELECT name
    FROM sys.databases
    WHERE state = 0                                   -- ONLINE only
      AND (@DatabaseFilter IS NULL OR name = @DatabaseFilter)
      AND (@IncludeSystemDBs = 1 OR database_id > 4); -- >4 skips system DBs

OPEN db_cur;
FETCH NEXT FROM db_cur INTO @db;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @sql = N'
    USE ' + QUOTENAME(@db) + N';
    INSERT INTO #Results
        (DatabaseName, SchemaName, ObjectName, ObjectType, ColumnName,
         OrdinalPosition, DataType, IsNullable, IsIdentity, IsComputed,
         IsPrimaryKey, TableRowCount)
    SELECT
        DB_NAME(),
        s.name,
        o.name,
        o.type_desc,
        c.name,
        c.column_id,
        ty.name +
          CASE
            WHEN ty.name IN (''varchar'',''char'',''varbinary'',''binary'')
              THEN ''('' + CASE WHEN c.max_length = -1 THEN ''MAX''
                                ELSE CAST(c.max_length AS VARCHAR(10)) END + '')''
            WHEN ty.name IN (''nvarchar'',''nchar'')
              THEN ''('' + CASE WHEN c.max_length = -1 THEN ''MAX''
                                ELSE CAST(c.max_length/2 AS VARCHAR(10)) END + '')''
            WHEN ty.name IN (''decimal'',''numeric'')
              THEN ''('' + CAST(c.precision AS VARCHAR(10)) + '','' + CAST(c.scale AS VARCHAR(10)) + '')''
            WHEN ty.name IN (''datetime2'',''datetimeoffset'',''time'')
              THEN ''('' + CAST(c.scale AS VARCHAR(10)) + '')''
            ELSE ''''
          END,
        c.is_nullable,
        c.is_identity,
        c.is_computed,
        CASE WHEN pk.column_id IS NOT NULL THEN 1 ELSE 0 END,
        ps.row_count
    FROM sys.columns c
    JOIN sys.objects o  ON c.object_id   = o.object_id
    JOIN sys.schemas s  ON o.schema_id   = s.schema_id
    JOIN sys.types  ty  ON c.user_type_id = ty.user_type_id
    OUTER APPLY (
        SELECT SUM(p.row_count) AS row_count
        FROM sys.dm_db_partition_stats p
        WHERE p.object_id = o.object_id AND p.index_id IN (0,1)
    ) ps
    OUTER APPLY (
        SELECT TOP 1 ic.column_id
        FROM sys.indexes i
        JOIN sys.index_columns ic
          ON i.object_id = ic.object_id AND i.index_id = ic.index_id
        WHERE i.is_primary_key = 1
          AND ic.object_id = c.object_id
          AND ic.column_id = c.column_id
    ) pk
    WHERE o.type IN (''U'',''V'')                 -- user tables + views
      AND c.name LIKE ''%'' + @term + ''%'';';

    BEGIN TRY
        EXEC sp_executesql @sql, N'@term NVARCHAR(255)', @term = @SearchTerm;
    END TRY
    BEGIN CATCH
        PRINT 'Skipped DB ' + QUOTENAME(@db) + ': ' + ERROR_MESSAGE();
    END CATCH

    FETCH NEXT FROM db_cur INTO @db;
END

CLOSE db_cur;
DEALLOCATE db_cur;

/*----------------------------------------------------------------------
  Optional: actual non-null counts (scans each matching base table)
----------------------------------------------------------------------*/
IF @ComputeNonNull = 1
BEGIN
    DECLARE @d SYSNAME, @s SYSNAME, @o SYSNAME, @col SYSNAME,
            @qry NVARCHAR(MAX), @cnt BIGINT;

    DECLARE cnt_cur CURSOR LOCAL FAST_FORWARD FOR
        SELECT DatabaseName, SchemaName, ObjectName, ColumnName
        FROM #Results
        WHERE ObjectType = 'USER_TABLE' AND IsComputed = 0;

    OPEN cnt_cur;
    FETCH NEXT FROM cnt_cur INTO @d, @s, @o, @col;

    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @qry = N'SELECT @c = COUNT_BIG(' + QUOTENAME(@col) + N') FROM '
                 + QUOTENAME(@d) + N'.' + QUOTENAME(@s) + N'.' + QUOTENAME(@o) + N';';
        BEGIN TRY
            EXEC sp_executesql @qry, N'@c BIGINT OUTPUT', @c = @cnt OUTPUT;
            UPDATE #Results
               SET NonNullCount = @cnt
             WHERE DatabaseName = @d AND SchemaName = @s
               AND ObjectName   = @o AND ColumnName = @col;
        END TRY
        BEGIN CATCH
            PRINT 'Count failed for ' + @d + '.' + @s + '.' + @o + '.' + @col
                + ': ' + ERROR_MESSAGE();
        END CATCH

        FETCH NEXT FROM cnt_cur INTO @d, @s, @o, @col;
    END

    CLOSE cnt_cur;
    DEALLOCATE cnt_cur;
END

/*----------------------------------------------------------------------
  Results
----------------------------------------------------------------------*/
SELECT
    DatabaseName,
    SchemaName,
    ObjectName,
    ObjectType,
    ColumnName,
    OrdinalPosition,
    DataType,
    IsNullable,
    IsIdentity,
    IsPrimaryKey,
    IsComputed,
    TableRowCount,
    NonNullCount,
    CASE WHEN NonNullCount IS NOT NULL AND TableRowCount > 0
         THEN CAST(100.0 * NonNullCount / TableRowCount AS DECIMAL(5,2))
    END AS PctPopulated
FROM #Results
ORDER BY DatabaseName, SchemaName, ObjectName, OrdinalPosition;