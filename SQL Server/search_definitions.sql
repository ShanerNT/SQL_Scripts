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
    -- clickable, whitespace-preserved query text (opens in its own SSMS tab)
    CASE WHEN definition IS NOT NULL
         THEN (SELECT definition AS [processing-instruction(q)] FOR XML PATH(''), TYPE)
    END AS query_text_xml
FROM (
    -- 1) Inside module definitions (procs, views, functions, triggers)
    SELECT 'DEFINITION' AS match_location, SCHEMA_NAME(o.schema_id) AS schema_name,
           o.name AS object_name, o.type_desc AS object_type, NULL AS column_name,
           o.create_date, o.modify_date, m.definition
    FROM sys.sql_modules m
    JOIN sys.objects o ON o.object_id = m.object_id
    WHERE m.definition LIKE N'%' + @SearchText + N'%'

    UNION ALL
    -- 2) Object names (tables, views, procs, functions, etc.)
    SELECT 'OBJECT NAME', SCHEMA_NAME(o.schema_id), o.name, o.type_desc, NULL,
           o.create_date, o.modify_date, OBJECT_DEFINITION(o.object_id)
    FROM sys.objects o
    WHERE o.name LIKE N'%' + @SearchText + N'%' AND o.is_ms_shipped = 0

    UNION ALL
    -- 3) Column names
    SELECT 'COLUMN NAME', SCHEMA_NAME(o.schema_id), o.name, o.type_desc, c.name,
           o.create_date, o.modify_date, OBJECT_DEFINITION(o.object_id)
    FROM sys.columns c
    JOIN sys.objects o ON o.object_id = c.object_id
    WHERE c.name LIKE N'%' + @SearchText + N'%' AND o.is_ms_shipped = 0

    UNION ALL
    -- 4) SQL Agent job steps
    SELECT 'AGENT JOB', N'(msdb)', j.name, N'JOB_STEP: ' + s.step_name, s.subsystem,
           NULL, NULL, s.command
    FROM msdb.dbo.sysjobsteps s
    JOIN msdb.dbo.sysjobs j ON j.job_id = s.job_id
    WHERE s.command LIKE N'%' + @SearchText + N'%'
) AS results
ORDER BY match_location, schema_name, object_name;
