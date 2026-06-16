DECLARE @SearchText NVARCHAR(200) = N'YourSearchTerm';

SELECT
    match_location,
    schema_name,
    object_name,
    object_type,
    column_name,
    create_date,
    modify_date,
    definition AS object_definition,
    CASE WHEN definition IS NOT NULL
         THEN (SELECT definition AS [processing-instruction(q)] FOR XML PATH(''), TYPE)
    END AS query_text_xml
FROM (
    -- 1) Inside module definitions (procs, views, functions, triggers)
    SELECT 'DEFINITION' COLLATE DATABASE_DEFAULT AS match_location,
           SCHEMA_NAME(o.schema_id) COLLATE DATABASE_DEFAULT AS schema_name,
           o.name COLLATE DATABASE_DEFAULT AS object_name,
           o.type_desc COLLATE DATABASE_DEFAULT AS object_type,
           NULL COLLATE DATABASE_DEFAULT AS column_name,
           o.create_date, o.modify_date,
           m.definition COLLATE DATABASE_DEFAULT AS definition
    FROM sys.sql_modules m
    JOIN sys.objects o ON o.object_id = m.object_id
    WHERE m.definition LIKE N'%' + @SearchText + N'%'

    UNION ALL
    -- 2) Object names (tables, views, procs, functions, etc.)
    SELECT 'OBJECT NAME' COLLATE DATABASE_DEFAULT,
           SCHEMA_NAME(o.schema_id) COLLATE DATABASE_DEFAULT,
           o.name COLLATE DATABASE_DEFAULT,
           o.type_desc COLLATE DATABASE_DEFAULT,
           NULL COLLATE DATABASE_DEFAULT,
           o.create_date, o.modify_date,
           OBJECT_DEFINITION(o.object_id) COLLATE DATABASE_DEFAULT
    FROM sys.objects o
    WHERE o.name LIKE N'%' + @SearchText + N'%' AND o.is_ms_shipped = 0

    UNION ALL
    -- 3) Column names
    SELECT 'COLUMN NAME' COLLATE DATABASE_DEFAULT,
           SCHEMA_NAME(o.schema_id) COLLATE DATABASE_DEFAULT,
           o.name COLLATE DATABASE_DEFAULT,
           o.type_desc COLLATE DATABASE_DEFAULT,
           c.name COLLATE DATABASE_DEFAULT,
           o.create_date, o.modify_date,
           OBJECT_DEFINITION(o.object_id) COLLATE DATABASE_DEFAULT
    FROM sys.columns c
    JOIN sys.objects o ON o.object_id = c.object_id
    WHERE c.name LIKE N'%' + @SearchText + N'%' AND o.is_ms_shipped = 0

    UNION ALL
    -- 4) SQL Agent job steps
    SELECT 'AGENT JOB' COLLATE DATABASE_DEFAULT,
           N'(msdb)' COLLATE DATABASE_DEFAULT,
           j.name COLLATE DATABASE_DEFAULT,
           (N'JOB_STEP: ' + s.step_name) COLLATE DATABASE_DEFAULT,
           s.subsystem COLLATE DATABASE_DEFAULT,
           NULL, NULL,
           s.command COLLATE DATABASE_DEFAULT
    FROM msdb.dbo.sysjobsteps s
    JOIN msdb.dbo.sysjobs j ON j.job_id = s.job_id
    WHERE s.command LIKE N'%' + @SearchText + N'%'
) AS results
ORDER BY match_location, schema_name, object_name;
