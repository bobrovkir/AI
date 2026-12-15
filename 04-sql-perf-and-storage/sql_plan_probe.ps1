<#
.SYNOPSIS
    Read-only MS SQL query-plan and parameter extractor for heavy ERP/OLTP queries.

.DESCRIPTION
    Strictly READ-ONLY (SELECT + session-level SET STATISTICS IO/TIME).
    1. Locates the query in sys.dm_exec_query_stats by query_hash.
    2. Extracts SQL text and compiled parameters from the XML execution plan
       (ParameterList -> @P1..@Pn with data types and compiled values).
    3. Optionally replays the exact statement to capture logical reads and elapsed ms.

.EXAMPLE
    .\sql_plan_probe.ps1 -Db erp_prod -Hash 0x0123456789ABCDEF -SkipRun 1
#>
param(
    [string]$Server = '.',
    [string]$Db = 'erp_prod',
    [string]$Hash = '0x0123456789ABCDEF',
    [string]$SkipRun = '1'
)

$ErrorActionPreference = 'Stop'
if ($Db -notmatch '^[A-Za-z0-9_]+$') { throw 'Invalid -Db identifier' }
if ($Hash -notmatch '^0x[0-9A-Fa-f]{16}$') { throw 'Invalid -Hash format (expected 0x + 16 hex chars)' }

$connStr = "Server=$Server;Database=$Db;Integrated Security=SSPI;Application Name=ops-sql-probe;Connect Timeout=15"

function Invoke-ReadOnlySql([string]$Sql, [int]$TimeoutSec = 120) {
    $cn = New-Object System.Data.SqlClient.SqlConnection $connStr
    $cn.Open()
    try {
        $msgs = New-Object System.Collections.ArrayList
        $handler = [System.Data.SqlClient.SqlInfoMessageEventHandler]{
            param($sender, $e)
            foreach ($err in $e.Errors) { [void]$msgs.Add($err.Message) }
        }
        $cn.add_InfoMessage($handler)

        $cmd = $cn.CreateCommand()
        $cmd.CommandText = $Sql
        $cmd.CommandTimeout = $TimeoutSec

        $sw = [Diagnostics.Stopwatch]::StartNew()
        $table = New-Object System.Data.DataTable
        [void](New-Object System.Data.SqlClient.SqlDataAdapter $cmd).Fill($table)
        $sw.Stop()

        [pscustomobject]@{
            Table = $table
            Ms    = [math]::Round($sw.Elapsed.TotalMilliseconds, 2)
            Msgs  = @($msgs)
        }
    } finally {
        $cn.Close()
    }
}

$findPlanSql = @"
SELECT TOP 5
    qs.query_hash,
    qs.execution_count AS execs,
    CONVERT(bigint, qs.total_elapsed_time / 1000) AS total_ms,
    CONVERT(bigint, qs.total_logical_reads) AS total_lr,
    CONVERT(varchar(19), qs.creation_time, 120) AS created_at,
    DB_NAME(st.dbid) AS dbname,
    SUBSTRING(
        st.text,
        qs.statement_start_offset / 2 + 1,
        CASE WHEN qs.statement_end_offset = -1 THEN 4000
             ELSE (qs.statement_end_offset - qs.statement_start_offset) / 2 + 1 END
    ) AS stmt,
    qp.query_plan
FROM sys.dm_exec_query_stats qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
CROSS APPLY sys.dm_exec_query_plan(qs.plan_handle) qp
WHERE qs.query_hash = CONVERT(binary(8), $Hash)
ORDER BY qs.total_elapsed_time DESC;
"@

$res = Invoke-ReadOnlySql -Sql $findPlanSql -TimeoutSec 120
if (-not $res.Table -or $res.Table.Rows.Count -eq 0) {
    Write-Output "No cached plan found for query_hash $Hash in database $Db"
    return
}

$row = $res.Table.Rows[0]
Write-Output "=== Cached Plan Summary ==="
Write-Output ("query_hash={0} db={1} execs={2} total_ms={3} total_logical_reads={4} created={5}" -f `
    $Hash, $row.dbname, $row.execs, $row.total_ms, $row.total_lr, $row.created_at)

$stmtText = [string]$row.stmt
Write-Output ("statement_length={0} chars" -f $stmtText.Length)

[xml]$planXml = [string]$row.query_plan
$params = @()
# Namespace-agnostic XPath handles both QueryPlan and ShowPlanXML roots
foreach ($node in @($planXml.SelectNodes("//*[local-name()='ParameterList']/*[local-name()='ColumnReference']"))) {
    $params += [pscustomobject]@{
        Name  = [string]$node.GetAttribute('Column')
        Type  = [string]$node.GetAttribute('ParameterDataType')
        Value = [string]$node.GetAttribute('ParameterCompiledValue')
    }
}

Write-Output ("compiled_parameters={0}" -f $params.Count)
foreach ($p in $params) {
    Write-Output ("  {0} ({1}) = {2}" -f $p.Name, $p.Type, $p.Value)
}

if ($SkipRun -ne '1') {
    Write-Output "=== Replay with SET STATISTICS IO, TIME ON ==="
    $decls = ($params | ForEach-Object { "$($_.Name) $($_.Type) = $($_.Value)" }) -join ", "
    $replaySql = "SET STATISTICS IO ON; SET STATISTICS TIME ON; "
    if ($decls) { $replaySql += "DECLARE $decls; " }
    $replaySql += $stmtText
    $replay = Invoke-ReadOnlySql -Sql $replaySql -TimeoutSec 300
    Write-Output ("rows={0} elapsed_ms={1}" -f $replay.Table.Rows.Count, $replay.Ms)
    $replay.Msgs | Where-Object { $_ -match 'logical reads|CPU time|elapsed time' } | ForEach-Object { Write-Output "  $_" }
}
