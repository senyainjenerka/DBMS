[CmdletBinding()]
param(
    [ValidateSet('menu', 'up', 'down', 'status', 'list', 'lab8', 'ticket', 'run-lab', 'run-file', 'lab7-deadlock')]
    [string]$Action = 'menu',
    [string]$Lab,
    [string]$File,
    [ValidateSet('logshipping', 'logshipping_sync', 'mirroring', 'replication')]
    [string]$Lab5Mode = 'logshipping',
    [string]$Lab7OperatorEmail,
    [string]$Lab6FullBackupTime = '02:00',
    [ValidateRange(1, 23)]
    [int]$Lab6DiffIntervalHours = 6,
    [ValidateRange(1, 59)]
    [int]$Lab6LogIntervalMinutes = 15,
    [string]$Lab3LoginName = 'lab_user',
    [string]$Lab3LoginPassword = 'LabUser_2026_Str0ng!',
    [string]$Lab3RoleName = 'lab_reader',
    [string]$SaPassword = $env:SA_PASSWORD,
    [switch]$ForceRecreate,
    [switch]$RunPlannedFailover,
    [switch]$SkipSnapshot,
    [switch]$SkipErrorDemo
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8NoBom
$OutputEncoding = $utf8NoBom

$script:RepoRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:ComposeMode = $null

function Resolve-LabPath {
    param([Parameter(Mandatory)] [string]$LabName)

    $candidates = New-Object System.Collections.Generic.List[string]
    $candidates.Add((Join-Path $script:RepoRoot $LabName))

    if ($LabName -match '^lab(\d+)$') {
        $candidates.Add((Join-Path $script:RepoRoot (Join-Path 'скрипты' ("скрипты лаба $($matches[1])"))))
    }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    return $candidates[0]
}

function Test-AlternateLabPack {
    param([Parameter(Mandatory)] [string]$LabName)

    if ($LabName -notmatch '^lab(\d+)$') {
        return $false
    }

    $canonical = Join-Path $script:RepoRoot $LabName
    $alternate = Join-Path $script:RepoRoot (Join-Path 'скрипты' ("скрипты лаба $($matches[1])"))
    return (-not (Test-Path -LiteralPath $canonical)) -and (Test-Path -LiteralPath $alternate)
}

function Test-LabFileExists {
    param(
        [Parameter(Mandatory)] [string]$LabName,
        [Parameter(Mandatory)] [string]$FileName
    )

    $path = Join-Path (Resolve-LabPath -LabName $LabName) $FileName
    return (Test-Path -LiteralPath $path)
}

function Write-Ui {
    param(
        [Parameter(Mandatory)] [string]$Message,
        [ValidateSet('INFO', 'WARN', 'ERROR', 'STEP')] [string]$Level = 'INFO'
    )

    $stamp = Get-Date -Format 'HH:mm:ss'
    Write-Host "[$stamp] [$Level] $Message"
}

function Resolve-SaPassword {
    param([string]$Current)

    if (-not [string]::IsNullOrWhiteSpace($Current)) {
        return $Current
    }

    $composePath = Join-Path $script:RepoRoot 'docker-compose.yml'
    if (Test-Path -LiteralPath $composePath) {
        $raw = Get-Content -LiteralPath $composePath -Raw
        if ($raw -match 'MSSQL_SA_PASSWORD\s*=\s*([^\r\n]+)') {
            return $matches[1].Trim()
        }
    }

    return 'P@ssw0rd2026Str0ng!'
}

function Assert-DockerCli {
    & docker version *> $null
    if ($LASTEXITCODE -ne 0) {
        throw 'Docker CLI недоступен. Запусти Docker Desktop и повтори.'
    }
}

function Get-ComposeMode {
    if ($script:ComposeMode) {
        return $script:ComposeMode
    }

    & docker compose version *> $null
    if ($LASTEXITCODE -eq 0) {
        $script:ComposeMode = 'docker compose'
        return $script:ComposeMode
    }

    & docker-compose version *> $null
    if ($LASTEXITCODE -eq 0) {
        $script:ComposeMode = 'docker-compose'
        return $script:ComposeMode
    }

    throw 'Не найден docker compose или docker-compose.'
}

function Invoke-Compose {
    param([Parameter(Mandatory)] [string[]]$Args)

    $mode = Get-ComposeMode
    if ($mode -eq 'docker compose') {
        & docker compose @Args
    }
    else {
        & docker-compose @Args
    }

    if ($LASTEXITCODE -ne 0) {
        throw "Ошибка docker compose: $($Args -join ' ')"
    }
}

function Wait-SqlReady {
    param(
        [Parameter(Mandatory)] [string]$Container,
        [int]$MaxAttempts = 30,
        [int]$DelaySeconds = 4
    )

    for ($i = 1; $i -le $MaxAttempts; $i++) {
        $out = & docker exec $Container /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P $SaPassword -C -Q 'SET NOCOUNT ON; SELECT 1;' -h -1 -W 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Ui -Level INFO -Message "SQL ready: $Container"
            return
        }

        Start-Sleep -Seconds $DelaySeconds
    }

    throw "SQL Server в контейнере '$Container' не готов после ожидания."
}

function Start-LabInfrastructure {
    param([switch]$WaitSql)

    Assert-DockerCli
    Write-Ui -Level STEP -Message 'Поднимаю инфраструктуру (sql1/sql2/sql3/mailhog)...'
    Invoke-Compose -Args @('up', '-d', 'sql1', 'sql2', 'sql3', 'mailhog')

    if ($WaitSql) {
        Wait-SqlReady -Container 'sql1'
        Wait-SqlReady -Container 'sql2'
        Wait-SqlReady -Container 'sql3'
    }
}

function Get-ContainerStatus {
    $names = @('sql1', 'sql2', 'sql3', 'mailhog')
    $rows = foreach ($name in $names) {
        $raw = (& docker ps -a --filter "name=^/$name$" --format '{{.Names}}|{{.Status}}' 2>$null)
        if ([string]::IsNullOrWhiteSpace($raw)) {
            [pscustomobject]@{ Container = $name; Status = 'not found' }
        }
        else {
            $parts = $raw.Trim().Split('|', 2)
            [pscustomobject]@{ Container = $parts[0]; Status = $parts[1] }
        }
    }

    return $rows
}

function Get-LabFolders {
    $folders = @(Get-ChildItem -LiteralPath $script:RepoRoot -Directory | Where-Object { $_.Name -match '^lab[0-9]+$' } | Sort-Object Name)
    $altRoot = Join-Path $script:RepoRoot 'скрипты'
    if (Test-Path -LiteralPath $altRoot) {
        $altFolders = @(Get-ChildItem -LiteralPath $altRoot -Directory | Where-Object { $_.Name -match '^скрипты лаба\s+(\d+)$' } | Sort-Object Name)
        foreach ($alt in $altFolders) {
            if ($alt.Name -notmatch '^скрипты лаба\s+(\d+)$') {
                continue
            }
            $labName = "lab$($matches[1])"
            if (-not ($folders | Where-Object { $_.Name -eq $labName })) {
                $folders += [pscustomobject]@{
                    Name = $labName
                    FullName = $alt.FullName
                }
            }
        }
    }

    $ticket = Join-Path $script:RepoRoot 'ticket_restore_import'
    if (Test-Path -LiteralPath $ticket) {
        $folders += @(Get-Item -LiteralPath $ticket)
    }

    return @($folders)
}

function Get-DefaultContainerForScript {
    param(
        [Parameter(Mandatory)] [string]$LabName,
        [Parameter(Mandatory)] [string]$FileName
    )

    switch ("$LabName|$FileName") {
        'lab1|SQLFile2.sql' { return 'sql2' }
        'lab1|типа связь.sql' { return 'sql2' }
        'lab3|SQLQuery_secondser.sql' { return 'sql2' }
        'lab5|repser2.sql' { return 'sql3' }
    }

    if ($FileName -match '(?i)\(sql\s*([123])\)') {
        return "sql$($matches[1])"
    }

    if ($FileName -match '(?i)sql\s*([123])') {
        return "sql$($matches[1])"
    }

    if ($FileName -match '(?i)(ser|server|secondser)[_\-\s]*([123])') {
        return "sql$($matches[2])"
    }

    if ($LabName -eq 'lab7') {
        if ($FileName -match '(?i)secondary|session_b') {
            return 'sql2'
        }
    }

    return 'sql1'
}

function Get-LabScripts {
    param([Parameter(Mandatory)] [string]$LabName)

    $labPath = Resolve-LabPath -LabName $LabName
    if (-not (Test-Path -LiteralPath $labPath)) {
        throw "Папка лабораторной не найдена: $LabName"
    }

    $files = @(Get-ChildItem -LiteralPath $labPath -File | Where-Object { $_.Extension -in @('.sql', '.ps1') } | Sort-Object Name)
    $scripts = @(foreach ($f in $files) {
        [pscustomobject]@{
            Lab = $LabName
            Name = $f.Name
            Path = $f.FullName
            Extension = $f.Extension.ToLowerInvariant()
            TargetContainer = Get-DefaultContainerForScript -LabName $LabName -FileName $f.Name
        }
    })

    return @($scripts)
}

function Invoke-SqlText {
    param(
        [Parameter(Mandatory)] [string]$Container,
        [Parameter(Mandatory)] [string]$SqlText,
        [string]$Database = 'master'
    )

    $args = @(
        'exec', '-i',
        $Container,
        '/opt/mssql-tools18/bin/sqlcmd',
        '-S', 'localhost',
        '-U', 'sa',
        '-P', $SaPassword,
        '-C',
        '-b',
        '-d', $Database,
        '-y', '120',
        '-Y', '120',
        '-w', '220',
        '-i', '/dev/stdin'
    )

    $output = $SqlText | & docker @args 2>&1
    $exitCode = $LASTEXITCODE

    if ($output) {
        $output | Out-Host
    }

    if ($exitCode -ne 0) {
        throw "sqlcmd завершился с ошибкой в контейнере '$Container'."
    }
}

function Invoke-SqlScalar {
    param(
        [Parameter(Mandatory)] [string]$Container,
        [Parameter(Mandatory)] [string]$Query,
        [string]$Database = 'master'
    )

    $args = @(
        'exec', '-i',
        $Container,
        '/opt/mssql-tools18/bin/sqlcmd',
        '-S', 'localhost',
        '-U', 'sa',
        '-P', $SaPassword,
        '-C',
        '-b',
        '-d', $Database,
        '-y', '120',
        '-Y', '120',
        '-w', '220',
        '-h', '-1',
        '-i', '/dev/stdin'
    )

    $output = $Query | & docker @args 2>&1
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0) {
        throw "sqlcmd scalar query завершился с ошибкой в контейнере '$Container'."
    }

    $lines = @($output | ForEach-Object { $_.ToString().Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($lines.Count -eq 0) {
        return $null
    }

    return $lines[0]
}

function Invoke-Lab7PlannedFailoverScript {
    param([Parameter(Mandatory)] [string]$FilePath)

    $content = Get-Content -LiteralPath $FilePath -Raw -Encoding UTF8
    $marker = 'Run Part 2 on sql2'
    $idx = $content.IndexOf($marker, [System.StringComparison]::OrdinalIgnoreCase)
    if ($idx -lt 0) {
        throw 'Не найден маркер разделения Part 1/Part 2 в скрипте planned failover.'
    }

    $secondStart = $content.LastIndexOf('/*', $idx)
    if ($secondStart -lt 0) {
        $secondStart = $idx
    }

    $part1 = $content.Substring(0, $secondStart).Trim()
    $part2 = $content.Substring($secondStart).Trim()

    if (-not [string]::IsNullOrWhiteSpace($part1)) {
        Write-Ui -Level STEP -Message 'Lab7 failover part 1 -> sql1'
        Invoke-SqlText -Container 'sql1' -SqlText $part1
    }

    if (-not [string]::IsNullOrWhiteSpace($part2)) {
        Write-Ui -Level STEP -Message 'Lab7 failover part 2 -> sql2'
        Invoke-SqlText -Container 'sql2' -SqlText $part2
    }
}

function Invoke-SqlFile {
    param(
        [Parameter(Mandatory)] [string]$FilePath,
        [Parameter(Mandatory)] [string]$Container
    )

    if ((Split-Path -Leaf $FilePath) -eq '07e_log_shipping_planned_failover.sql') {
        Invoke-Lab7PlannedFailoverScript -FilePath $FilePath
        return
    }

    $sqlText = Get-Content -LiteralPath $FilePath -Raw -Encoding UTF8
    if ($sqlText.Length -gt 0 -and $sqlText[0] -eq [char]0xFEFF) {
        $sqlText = $sqlText.Substring(1)
    }
    Invoke-SqlText -Container $Container -SqlText $sqlText
}

function Get-SqlFileRawText {
    param([Parameter(Mandatory)] [string]$FilePath)

    $sqlText = Get-Content -LiteralPath $FilePath -Raw -Encoding UTF8
    if ($sqlText.Length -gt 0 -and $sqlText[0] -eq [char]0xFEFF) {
        $sqlText = $sqlText.Substring(1)
    }

    return $sqlText
}

function Get-SqlSectionText {
    param(
        [Parameter(Mandatory)] [string]$FilePath,
        [Parameter(Mandatory)] [string]$StartMarker,
        [string[]]$StopMarkers = @()
    )

    $sqlText = Get-SqlFileRawText -FilePath $FilePath
    $start = $sqlText.IndexOf($StartMarker, [System.StringComparison]::OrdinalIgnoreCase)
    if ($start -lt 0) {
        throw "Не найден marker '$StartMarker' в $FilePath"
    }

    $end = $sqlText.Length
    foreach ($marker in $StopMarkers) {
        if ([string]::IsNullOrWhiteSpace($marker)) {
            continue
        }

        $idx = $sqlText.IndexOf($marker, $start + $StartMarker.Length, [System.StringComparison]::OrdinalIgnoreCase)
        if ($idx -ge 0 -and $idx -lt $end) {
            $end = $idx
        }
    }

    return $sqlText.Substring($start, $end - $start).Trim()
}

function Invoke-PsFile {
    param(
        [Parameter(Mandatory)] [string]$FilePath,
        [hashtable]$Parameters = @{}
    )

    & $FilePath @Parameters
}

function New-ScriptItem {
    param(
        [Parameter(Mandatory)] [string]$LabName,
        [Parameter(Mandatory)] [string]$FileName,
        [string]$Container
    )

    $path = Join-Path (Resolve-LabPath -LabName $LabName) $FileName
    if (-not (Test-Path -LiteralPath $path)) {
        throw "Файл не найден: $path"
    }

    $target = if ([string]::IsNullOrWhiteSpace($Container)) {
        Get-DefaultContainerForScript -LabName $LabName -FileName $FileName
    }
    else {
        $Container
    }

    return [pscustomobject]@{
        Lab = $LabName
        Name = $FileName
        Path = $path
        Extension = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
        TargetContainer = $target
    }
}

function Get-DatabaseState {
    param(
        [Parameter(Mandatory)] [string]$Container,
        [Parameter(Mandatory)] [string]$DatabaseName
    )

    $dbEsc = $DatabaseName.Replace("'", "''")
    return Invoke-SqlScalar -Container $Container -Database 'master' -Query "SET NOCOUNT ON; SELECT state_desc FROM sys.databases WHERE name = N'$dbEsc';"
}

function Disconnect-DatabaseUserSessions {
    param(
        [Parameter(Mandatory)] [string]$Container,
        [Parameter(Mandatory)] [string]$DatabaseName,
        [int]$MaxPasses = 20
    )

    $dbEsc = $DatabaseName.Replace("'", "''")
    for ($pass = 1; $pass -le $MaxPasses; $pass++) {
        $sid = Invoke-SqlScalar -Container $Container -Database 'master' -Query @"
SET NOCOUNT ON;
SELECT TOP (1) CAST(session_id AS nvarchar(12))
FROM sys.dm_exec_sessions
WHERE is_user_process = 1
  AND session_id <> @@SPID
  AND database_id = DB_ID(N'$dbEsc')
ORDER BY session_id;
"@
        if ([string]::IsNullOrWhiteSpace($sid)) {
            return
        }

        try {
            Invoke-SqlText -Container $Container -Database 'master' -SqlText "KILL $sid;"
        }
        catch {
            Write-Ui -Level WARN -Message "Failed to kill session $sid on ${DatabaseName}: $($_.Exception.Message)"
        }

        Start-Sleep -Milliseconds 250
    }
}

function Remove-Lab2DbFiles {
    Write-Ui -Level WARN -Message 'Удаляю конфликтующие файлы ProjectDB_Lab2 из data/adddata...'
    & docker exec sql1 bash -lc "rm -f /var/opt/mssql/data/ProjectDB_Lab2*.mdf /var/opt/mssql/data/ProjectDB_Lab2*.ldf /var/opt/mssql/adddata/ProjectDB_Lab2*.ndf /var/opt/mssql/adddata/ProjectDB_Data*.ndf" 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw 'Не удалось очистить файловые хвосты ProjectDB_Lab2.'
    }
}

function Ensure-Lab2Baseline {
    param([switch]$ForceRecreate)

    $state = Get-DatabaseState -Container 'sql1' -DatabaseName 'ProjectDB_Lab2'
    $needsRebuild = $ForceRecreate -or [string]::IsNullOrWhiteSpace($state) -or $state -ne 'ONLINE'

    if (-not $needsRebuild) {
        return
    }

    if ($ForceRecreate) {
        Write-Ui -Level WARN -Message "ProjectDB_Lab2 state is '$state'. ForceRecreate=true: выполняю полное восстановление baseline для lab2..."
    }
    else {
        Write-Ui -Level WARN -Message "ProjectDB_Lab2 state is '$state'. Выполняю восстановление baseline для lab2..."
    }

$dropSql = @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab2') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE ProjectDB_Lab2 SET EMERGENCY;
    END TRY
    BEGIN CATCH
    END CATCH;

    BEGIN TRY
        ALTER DATABASE ProjectDB_Lab2 SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    END TRY
    BEGIN CATCH
    END CATCH;

    BEGIN TRY
        DROP DATABASE ProjectDB_Lab2;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END
"@
    Disconnect-DatabaseUserSessions -Container 'sql1' -DatabaseName 'ProjectDB_Lab2'
    Invoke-SqlText -Container 'sql1' -SqlText $dropSql -Database 'master'

    $postDropState = Get-DatabaseState -Container 'sql1' -DatabaseName 'ProjectDB_Lab2'
    if (-not [string]::IsNullOrWhiteSpace($postDropState)) {
        Write-Ui -Level WARN -Message "ProjectDB_Lab2 still exists after initial drop attempt (state='$postDropState'). Retrying forced drop..."
        $forceDropSql = @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab2') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE ProjectDB_Lab2 SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    BEGIN TRY
        DROP DATABASE ProjectDB_Lab2;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END;
"@

        for ($attempt = 1; $attempt -le 5; $attempt++) {
            Disconnect-DatabaseUserSessions -Container 'sql1' -DatabaseName 'ProjectDB_Lab2'
            try {
                Invoke-SqlText -Container 'sql1' -SqlText $forceDropSql -Database 'master'
            }
            catch {
                Write-Ui -Level WARN -Message "Forced drop attempt #$attempt failed: $($_.Exception.Message)"
            }

            Start-Sleep -Milliseconds 600
            $postDropState = Get-DatabaseState -Container 'sql1' -DatabaseName 'ProjectDB_Lab2'
            if ([string]::IsNullOrWhiteSpace($postDropState)) {
                break
            }
        }
    }

    $finalDropState = Get-DatabaseState -Container 'sql1' -DatabaseName 'ProjectDB_Lab2'
    if (-not [string]::IsNullOrWhiteSpace($finalDropState)) {
        throw "Failed to recreate baseline: ProjectDB_Lab2 could not be dropped (state='$finalDropState')."
    }

    Remove-Lab2DbFiles

    $lab2Workflow =
        if (Test-LabFileExists -LabName 'lab2' -FileName 'BD.sql') {
            @(
                (New-ScriptItem -LabName 'lab2' -FileName 'BD.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'FILEGROUP.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'cluster.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'insert_shop.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'proverka.sql' -Container 'sql1')
            )
        }
        else {
            @(
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery1.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery3.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery5.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery6.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery7.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery7.1.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery8.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab2' -FileName 'SQLQuery9.sql' -Container 'sql1')
            )
        }

    foreach ($s in $lab2Workflow) {
        Run-ScriptItem -ScriptItem $s
    }
}

function Get-LabWorkflow {
    param([Parameter(Mandatory)] [string]$LabName)

    switch ($LabName) {
        'lab1' {
            if (Test-AlternateLabPack -LabName 'lab1') {
                return @(
                    (New-ScriptItem -LabName 'lab1' -FileName 'SQLFile1.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab1' -FileName 'SQLFile2.sql' -Container 'sql2'),
                    (New-ScriptItem -LabName 'lab1' -FileName 'бдшка.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab1' -FileName 'типа связь.sql' -Container 'sql2')
                )
            }
            return @(
                (New-ScriptItem -LabName 'lab1' -FileName '01_server_info.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab1' -FileName '01_server_info(sql2).sql' -Container 'sql2'),
                (New-ScriptItem -LabName 'lab1' -FileName '02_network_and_endpoint_check.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab1' -FileName '02_network_and_endpoint_check(sql2).sql' -Container 'sql2'),
                (New-ScriptItem -LabName 'lab1' -FileName '03_backup_directory_check.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab1' -FileName '03_backup_directory_check(sql2).sql' -Container 'sql2'),
                (New-ScriptItem -LabName 'lab1' -FileName '04_backup_smoke_test.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab1' -FileName '04_backup_smoke_test(sql2).sql' -Container 'sql2'),
                (New-ScriptItem -LabName 'lab1' -FileName 'serverproperty.sql' -Container 'sql1')
            )
        }
        'lab2' {
            return @()
        }
        'lab3' {
            if (Test-AlternateLabPack -LabName 'lab3') {
                return @(
                    (New-ScriptItem -LabName 'lab3' -FileName 'SQLQuery4.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab3' -FileName 'SQLQuery3.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab3' -FileName 'SQLQuery5.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab3' -FileName 'SQLQuery6.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab3' -FileName 'SQLQuery_secondser.sql' -Container 'sql2')
                )
            }
            return @(
                (New-ScriptItem -LabName 'lab3' -FileName 'Role_user.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab3' -FileName 'Server_Audit.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab3' -FileName 'Extended_Events.sql' -Container 'sql1')
            )
        }
        'lab4' {
            if (Test-AlternateLabPack -LabName 'lab4') {
                return @(
                    (New-ScriptItem -LabName 'lab4' -FileName 'SQLQuery1.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab4' -FileName 'SQLQuery2.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab4' -FileName 'SQLQuery3.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab4' -FileName 'SQLQuery4.sql' -Container 'sql1'),
                    (New-ScriptItem -LabName 'lab4' -FileName 'SQLQuery5.sql' -Container 'sql1')
                )
            }
            return @(
                (New-ScriptItem -LabName 'lab4' -FileName 'Full_backup.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab4' -FileName 'ProjectDB_Lab4.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab4' -FileName '-- 2.1.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab4' -FileName '2.2.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab4' -FileName '3(на sql2).sql' -Container 'sql2'),
                (New-ScriptItem -LabName 'lab4' -FileName 'proverka1.sql' -Container 'sql2')
            )
        }
        'lab5' {
            Write-Ui -Level WARN -Message 'Lab5 состоит из нескольких альтернативных сценариев (mirroring/log shipping/replication). Запусти нужный набор через run-file из UI.'
            return ,([System.Collections.ArrayList]::new())
        }
        default {
            return $null
        }
    }
}

function Reset-Lab3Artifacts {
    Write-Ui -Level WARN -Message 'Очищаю артефакты lab3 (audit/session/roles/users) для повторяемого запуска...'

    $sql = @"
USE master;
SET NOCOUNT ON;

IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name = N'Audit_Requests_Connections')
    DROP EVENT SESSION Audit_Requests_Connections ON SERVER;

IF EXISTS (SELECT 1 FROM sys.server_audits WHERE name = N'ServerAudit')
BEGIN
    BEGIN TRY
        ALTER SERVER AUDIT [ServerAudit] WITH (STATE = OFF);
    END TRY
    BEGIN CATCH
    END CATCH;
    DROP SERVER AUDIT [ServerAudit];
END;

IF DB_ID(N'ProjectDB_Lab2') IS NOT NULL
BEGIN
    DECLARE @dropUsers nvarchar(max) = N'';
    DECLARE @dropRoles nvarchar(max) = N'';

    SELECT @dropUsers += N'DROP USER ' + QUOTENAME(name) + N';'
    FROM ProjectDB_Lab2.sys.database_principals
    WHERE name IN (N'dev1',N'dev2',N'dev3',N'dev4',N'dev5',N'qa1',N'qa2',N'app_service',N'report_service');

    SELECT @dropRoles += N'DROP ROLE ' + QUOTENAME(name) + N';'
    FROM ProjectDB_Lab2.sys.database_principals
    WHERE type = 'R'
      AND name IN (N'dev_role',N'qa_role',N'service_role');

    DECLARE @dropDbAudit nvarchar(max) = N'';
    IF EXISTS (
        SELECT 1
        FROM ProjectDB_Lab2.sys.database_audit_specifications
        WHERE name = N'DatabaseAudit'
    )
        SET @dropDbAudit = N'USE ProjectDB_Lab2; ALTER DATABASE AUDIT SPECIFICATION [DatabaseAudit] WITH (STATE = OFF); DROP DATABASE AUDIT SPECIFICATION [DatabaseAudit];';

    IF @dropDbAudit <> N'' EXEC(@dropDbAudit);
    IF @dropUsers <> N'' EXEC(N'USE ProjectDB_Lab2;' + @dropUsers);
    IF @dropRoles <> N'' EXEC(N'USE ProjectDB_Lab2;' + @dropRoles);
END;
"@
    Invoke-SqlText -Container 'sql1' -SqlText $sql -Database 'master'
}

function Test-Lab3PrincipalName {
    param([Parameter(Mandatory)] [string]$Value)

    return ($Value -match '^[A-Za-z_][A-Za-z0-9_]{1,63}$')
}

function Ensure-AltBookstoreDatabase {
    $state = Get-DatabaseState -Container 'sql1' -DatabaseName 'bookstore'
    if (-not [string]::IsNullOrWhiteSpace($state) -and $state -eq 'ONLINE') {
        return
    }

    if (-not (Test-LabFileExists -LabName 'lab1' -FileName 'бдшка.sql')) {
        throw 'Для alt-lab3 не найден базовый скрипт lab1/бдшка.sql'
    }

    Write-Ui -Level WARN -Message 'Database bookstore отсутствует на sql1. Создаю её из lab1/бдшка.sql...'
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab1' -FileName 'бдшка.sql' -Container 'sql1')
}

function Ensure-BookstoreCopyDatabase {
    param(
        [Parameter(Mandatory)] [string]$DatabaseName,
        [string]$Container = 'sql1',
        [switch]$ForceRecreate,
        [string[]]$BackupFiles = @()
    )

    Ensure-AltBookstoreDatabase

    $dbEsc = $DatabaseName.Replace("'", "''")
    $seedBackup = "/var/opt/mssql/backup/_seed_${DatabaseName}_from_bookstore.bak"
    $seedBackupEsc = $seedBackup.Replace("'", "''")
    $dataPath = "/var/opt/mssql/data/${DatabaseName}.mdf"
    $logPath = "/var/opt/mssql/data/${DatabaseName}_log.ldf"
    $dataEsc = $dataPath.Replace("'", "''")
    $logEsc = $logPath.Replace("'", "''")

    $state = Get-DatabaseState -Container $Container -DatabaseName $DatabaseName
    $needsRestore = $ForceRecreate -or [string]::IsNullOrWhiteSpace($state) -or $state -ne 'ONLINE'

    if ($needsRestore) {
        Write-Ui -Level STEP -Message "Создаю копию bookstore как [$DatabaseName] на $Container..."

        Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;
BACKUP DATABASE bookstore
TO DISK = N'$seedBackupEsc'
WITH INIT, FORMAT, COMPRESSION, STATS = 5;
"@

        Invoke-SqlText -Container $Container -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;

IF DB_ID(N'$dbEsc') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE [$DatabaseName] SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    END TRY
    BEGIN CATCH
    END CATCH;

    BEGIN TRY
        DROP DATABASE [$DatabaseName];
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END;

RESTORE DATABASE [$DatabaseName]
FROM DISK = N'$seedBackupEsc'
WITH MOVE N'bookstore' TO N'$dataEsc',
     MOVE N'bookstore_log' TO N'$logEsc',
     REPLACE, RECOVERY, STATS = 5;
"@

        Invoke-SqlText -Container $Container -Database 'master' -SqlText @"
USE [$DatabaseName];
SET NOCOUNT ON;

IF EXISTS (SELECT 1 FROM sys.database_files WHERE name = N'bookstore')
    ALTER DATABASE [$DatabaseName] MODIFY FILE (NAME = N'bookstore', NEWNAME = N'$DatabaseName');

IF EXISTS (SELECT 1 FROM sys.database_files WHERE name = N'bookstore_log')
    ALTER DATABASE [$DatabaseName] MODIFY FILE (NAME = N'bookstore_log', NEWNAME = N'${DatabaseName}_log');

SELECT name, physical_name
FROM sys.database_files
ORDER BY file_id;
"@
    }

    foreach ($backupFile in $BackupFiles) {
        if ([string]::IsNullOrWhiteSpace($backupFile)) {
            continue
        }

        $backupEsc = $backupFile.Replace("'", "''")
        Write-Ui -Level INFO -Message "Обновляю backup [$DatabaseName] -> $backupFile"
        Invoke-SqlText -Container $Container -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;
BACKUP DATABASE [$DatabaseName]
TO DISK = N'$backupEsc'
WITH INIT, FORMAT, COMPRESSION, STATS = 5;
"@
    }
}

function Ensure-Lab6PrimaryDatabase {
    param([switch]$ForceRecreate)

    Ensure-BookstoreCopyDatabase -DatabaseName 'ProjectDB_Lab6' -Container 'sql1' -ForceRecreate:$ForceRecreate
}

function Prepare-LabContext {
    param([Parameter(Mandatory)] [string]$LabName)

    switch ($LabName) {
        'lab3' {
            if (Test-AlternateLabPack -LabName 'lab3') {
                Ensure-AltBookstoreDatabase
            }
        }
        'lab5' {
            if (Test-AlternateLabPack -LabName 'lab5') {
                Ensure-Lab5PrimaryDatabase
            }
        }
        'lab6' {
            Ensure-Lab6PrimaryDatabase
        }
    }
}

function Ensure-Lab3CustomPrincipal {
    $loginName = if ([string]::IsNullOrWhiteSpace($Lab3LoginName)) { 'lab_user' } else { $Lab3LoginName.Trim() }
    $roleName = if ([string]::IsNullOrWhiteSpace($Lab3RoleName)) { 'lab_reader' } else { $Lab3RoleName.Trim() }
    $loginPassword = if ($null -eq $Lab3LoginPassword) { '' } else { $Lab3LoginPassword }

    if (-not (Test-Lab3PrincipalName -Value $loginName)) {
        throw "Некорректный Lab3LoginName: $loginName. Разрешены буквы/цифры/underscore, первый символ буква/underscore."
    }
    if (-not (Test-Lab3PrincipalName -Value $roleName)) {
        throw "Некорректный Lab3RoleName: $roleName. Разрешены буквы/цифры/underscore, первый символ буква/underscore."
    }
    if ($loginPassword.Length -lt 8) {
        throw 'Lab3LoginPassword должен быть не короче 8 символов.'
    }

    Write-Ui -Level STEP -Message "Создаю/обновляю lab3 login/user/role: login='$loginName', role='$roleName'"

    $loginEsc = $loginName.Replace("'", "''")
    $roleEsc = $roleName.Replace("'", "''")
    $pwdEsc = $loginPassword.Replace("'", "''")

    $sql = @"
USE master;
SET NOCOUNT ON;

IF DB_ID(N'ProjectDB_Lab2') IS NULL
    THROW 50000, 'ProjectDB_Lab2 not found', 1;

IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'$loginEsc')
BEGIN
    ALTER LOGIN [$loginName] WITH PASSWORD = N'$pwdEsc';
END
ELSE
BEGIN
    CREATE LOGIN [$loginName] WITH PASSWORD = N'$pwdEsc', CHECK_POLICY = OFF, CHECK_EXPIRATION = OFF;
END;

USE ProjectDB_Lab2;

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'$roleEsc' AND type = 'R')
    CREATE ROLE [$roleName];

IF EXISTS (SELECT 1 FROM sys.database_principals WHERE name = N'$loginEsc')
BEGIN
    BEGIN TRY
        ALTER USER [$loginName] WITH LOGIN = [$loginName];
    END TRY
    BEGIN CATCH
        DROP USER [$loginName];
        CREATE USER [$loginName] FOR LOGIN [$loginName];
    END CATCH;
END
ELSE
BEGIN
    CREATE USER [$loginName] FOR LOGIN [$loginName];
END;

IF NOT EXISTS
(
    SELECT 1
    FROM sys.database_role_members rm
    JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
    JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
    WHERE r.name = N'$roleEsc' AND m.name = N'$loginEsc'
)
    ALTER ROLE [$roleName] ADD MEMBER [$loginName];

GRANT CONNECT TO [$loginName];
GRANT SELECT TO [$roleName];

SELECT
    SUSER_SNAME(sp.sid) AS server_login,
    dp.name AS db_user,
    rp.name AS role_name
FROM sys.database_principals dp
LEFT JOIN master.sys.server_principals sp ON sp.name = dp.name
LEFT JOIN sys.database_role_members drm ON drm.member_principal_id = dp.principal_id
LEFT JOIN sys.database_principals rp ON rp.principal_id = drm.role_principal_id
WHERE dp.name = N'$loginEsc';
"@

    Invoke-SqlText -Container 'sql1' -SqlText $sql -Database 'master'
}

function Ensure-MasterKeyAutoOpen {
    Write-Ui -Level INFO -Message 'Проверяю доступность master key в master (для backup/restore сценариев)...'
    $sql = @"
USE master;
SET NOCOUNT ON;
IF EXISTS (SELECT 1 FROM sys.symmetric_keys WHERE symmetric_key_id = 101)
BEGIN
    BEGIN TRY
        OPEN MASTER KEY DECRYPTION BY PASSWORD = N'P@ssw0rdTDE2026!';
        ALTER MASTER KEY ADD ENCRYPTION BY SERVICE MASTER KEY;
        CLOSE MASTER KEY;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END
"@
    Invoke-SqlText -Container 'sql1' -SqlText $sql -Database 'master'
}

function Ensure-Lab5PrimaryDatabase {
    param([switch]$ForceRecreate)

    Ensure-BookstoreCopyDatabase `
        -DatabaseName 'ProjectDB_Lab5' `
        -Container 'sql1' `
        -ForceRecreate:$ForceRecreate `
        -BackupFiles @(
            '/var/opt/mssql/backup/ProjectDB_Lab5.bak',
            '/var/opt/mssql/backup/ProjectDB_Lab5_FULL_READY.bak'
        )
}

function Reset-Lab5ForLogShipping {
    Write-Ui -Level WARN -Message 'Resetting lab5 state (mirroring/restoring) before logshipping scenario...'

    $sql1 = @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab5') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE ProjectDB_Lab5 SET PARTNER OFF;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END;

BEGIN TRY
    EXEC msdb.dbo.sp_delete_job @job_name = N'LSBackup_ProjectDB_Lab5';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    EXEC msdb.dbo.sp_delete_log_shipping_primary_database @database = N'ProjectDB_Lab5';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;
"@
    Invoke-SqlText -Container 'sql1' -SqlText $sql1 -Database 'master'

    $sql2 = @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab5') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE ProjectDB_Lab5 SET PARTNER OFF;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    BEGIN TRY
        IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'ProjectDB_Lab5' AND state_desc = N'RESTORING')
            RESTORE DATABASE ProjectDB_Lab5 WITH RECOVERY;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    BEGIN TRY
        IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'ProjectDB_Lab5' AND state_desc <> N'RESTORING')
            ALTER DATABASE ProjectDB_Lab5 SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    BEGIN TRY
        DROP DATABASE ProjectDB_Lab5;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END;

BEGIN TRY
    EXEC msdb.dbo.sp_delete_job @job_name = N'LSCopy_sql1_ProjectDB_Lab5';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    EXEC msdb.dbo.sp_delete_job @job_name = N'LSRestore_sql1_ProjectDB_Lab5';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    EXEC msdb.dbo.sp_delete_log_shipping_secondary_database @secondary_database = N'ProjectDB_Lab5';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    EXEC msdb.dbo.sp_delete_log_shipping_secondary_primary @primary_server = N'sql1.localnet', @primary_database = N'ProjectDB_Lab5';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;
"@
    Invoke-SqlText -Container 'sql2' -SqlText $sql2 -Database 'master'
}

function Reset-Lab5ForMirroring {
    Write-Ui -Level WARN -Message 'Resetting lab5 state before mirroring scenario...'

    $cleanupSql1 = @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab5') IS NOT NULL
BEGIN
    BEGIN TRY
        IF EXISTS (SELECT 1 FROM sys.database_mirroring WHERE database_id = DB_ID(N'ProjectDB_Lab5') AND mirroring_guid IS NOT NULL)
            ALTER DATABASE ProjectDB_Lab5 SET PARTNER OFF;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
    BEGIN TRY
        EXEC (N'USE ProjectDB_Lab5; EXEC sp_removedbreplication;');
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END

IF EXISTS (SELECT 1 FROM sys.endpoints WHERE name = N'Mirroring_Principal') DROP ENDPOINT [Mirroring_Principal];
IF EXISTS (SELECT 1 FROM sys.endpoints WHERE name = N'Mirroring') DROP ENDPOINT [Mirroring];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql2_login') DROP LOGIN [sql2_login];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql3_login') DROP LOGIN [sql3_login];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql5_login') DROP LOGIN [sql5_login];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql6_login') DROP LOGIN [sql6_login];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql1_principal') DROP CERTIFICATE [cert_sql1_principal];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql2_mirror') DROP CERTIFICATE [cert_sql2_mirror];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql3_witness') DROP CERTIFICATE [cert_sql3_witness];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql4') DROP CERTIFICATE [cert_sql4];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql5') DROP CERTIFICATE [cert_sql5];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql6') DROP CERTIFICATE [cert_sql6];
"@
    Invoke-SqlText -Container 'sql1' -SqlText $cleanupSql1 -Database 'master'

    $cleanupSql2 = @"
USE master;
SET NOCOUNT ON;
BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.endpoints WHERE name = N'Mirroring_Mirror')
        DROP ENDPOINT [Mirroring_Mirror];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.endpoints WHERE name = N'Mirroring')
        DROP ENDPOINT [Mirroring];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql1_login')
        DROP LOGIN [sql1_login];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql4_login')
        DROP LOGIN [sql4_login];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql6_login')
        DROP LOGIN [sql6_login];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql1_principal')
        DROP CERTIFICATE [cert_sql1_principal];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql2_mirror')
        DROP CERTIFICATE [cert_sql2_mirror];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql4')
        DROP CERTIFICATE [cert_sql4];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql5')
        DROP CERTIFICATE [cert_sql5];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql6')
        DROP CERTIFICATE [cert_sql6];
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;
"@
    Invoke-SqlText -Container 'sql2' -SqlText $cleanupSql2 -Database 'master'

    $cleanupSql3 = @"
USE master;
SET NOCOUNT ON;
IF EXISTS (SELECT 1 FROM sys.endpoints WHERE name = N'Mirroring_Witness') DROP ENDPOINT [Mirroring_Witness];
IF EXISTS (SELECT 1 FROM sys.endpoints WHERE name = N'Mirroring') DROP ENDPOINT [Mirroring];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql1_login') DROP LOGIN [sql1_login];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql2_login') DROP LOGIN [sql2_login];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql4_login') DROP LOGIN [sql4_login];
IF EXISTS (SELECT 1 FROM sys.server_principals WHERE name = N'sql5_login') DROP LOGIN [sql5_login];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql1_principal') DROP CERTIFICATE [cert_sql1_principal];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql2_mirror') DROP CERTIFICATE [cert_sql2_mirror];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql3_witness') DROP CERTIFICATE [cert_sql3_witness];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql4') DROP CERTIFICATE [cert_sql4];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql5') DROP CERTIFICATE [cert_sql5];
IF EXISTS (SELECT 1 FROM sys.certificates WHERE name = N'cert_sql6') DROP CERTIFICATE [cert_sql6];
"@
    Invoke-SqlText -Container 'sql3' -SqlText $cleanupSql3 -Database 'master'
}

function Remove-Lab5MirroringCertificateFiles {
    $cleanupCmd = @(
        'exec',
        'sql1',
        'bash',
        '-lc',
        "rm -f /var/opt/mssql/backup/cert_sql1.cer /var/opt/mssql/backup/cert_sql1.pvk /var/opt/mssql/backup/cert_sql2.cer /var/opt/mssql/backup/cert_sql2.pvk /var/opt/mssql/backup/cert_sql3.cer /var/opt/mssql/backup/cert_sql3.pvk /var/opt/mssql/backup/cert_sql4.cer /var/opt/mssql/backup/cert_sql4.pvk /var/opt/mssql/backup/cert_sql5.cer /var/opt/mssql/backup/cert_sql5.pvk /var/opt/mssql/backup/cert_sql6.cer /var/opt/mssql/backup/cert_sql6.pvk"
    )

    & docker @cleanupCmd 2>&1 | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw 'Failed to clean mirroring certificate files in shared backup folder.'
    }
}

function Run-AltLab5MirroringWorkflow {
    Ensure-Lab5PrimaryDatabase -ForceRecreate
    Reset-Lab5ForMirroring
    Remove-Lab5MirroringCertificateFiles

    $sql1Path = Join-Path (Resolve-LabPath -LabName 'lab5') '01_mirroringser_sql1_master_key.sql'
    $sql2Path = Join-Path (Resolve-LabPath -LabName 'lab5') '02_mirroringser_sql2_mirror.sql'
    $sql3Path = Join-Path (Resolve-LabPath -LabName 'lab5') '03_mirroringser_sql3_witness.sql'

    foreach ($path in @($sql1Path, $sql2Path, $sql3Path)) {
        if (-not (Test-Path -LiteralPath $path)) {
            throw "Файл mirroring workflow не найден: $path"
        }
    }

    # Step 2: create principal certificate on sql1.
    Invoke-SqlText -Container 'sql1' -SqlText (Get-SqlSectionText -FilePath $sql1Path -StartMarker '--2' -StopMarkers @('--6')) -Database 'master'

    # Step 3: create mirror certificate on sql2.
    Invoke-SqlText -Container 'sql2' -SqlText (Get-SqlSectionText -FilePath $sql2Path -StartMarker '--3' -StopMarkers @('--7')) -Database 'master'

    # Steps 4-5: create witness certificate and endpoint on sql3.
    Invoke-SqlText -Container 'sql3' -SqlText (Get-SqlFileRawText -FilePath $sql3Path) -Database 'master'

    # Step 6: import peer certificates and create endpoint on sql1.
    Invoke-SqlText -Container 'sql1' -SqlText (Get-SqlSectionText -FilePath $sql1Path -StartMarker '--6' -StopMarkers @('--8')) -Database 'master'

    # Step 7: import peer certificates and create endpoint on sql2.
    Invoke-SqlText -Container 'sql2' -SqlText (Get-SqlSectionText -FilePath $sql2Path -StartMarker '--7' -StopMarkers @('--9')) -Database 'master'

    # Step 8: seed principal backup/log for mirroring.
    Invoke-SqlText -Container 'sql1' -SqlText (Get-SqlSectionText -FilePath $sql1Path -StartMarker '--8' -StopMarkers @('--11')) -Database 'master'

    # Steps 9-10: restore on mirror and bind sql2 -> sql1.
    Invoke-SqlText -Container 'sql2' -SqlText (Get-SqlSectionText -FilePath $sql2Path -StartMarker '--9' -StopMarkers @(
        'ALTER DATABASE ProjectDB_Lab5 SET PARTNER OFF;',
        'ALTER DATABASE ProjectDB_Lab5 SET PARTNER FAILOVER;',
        'ALTER ENDPOINT [Mirroring]'
    )) -Database 'master'

    # Step 11: bind sql1 -> sql2 and attach witness, but skip the teardown/demo tail.
    Invoke-SqlText -Container 'sql1' -SqlText (Get-SqlSectionText -FilePath $sql1Path -StartMarker '--11' -StopMarkers @(
        'ALTER DATABASE ProjectDB_Lab5 SET PARTNER FAILOVER;',
        'ALTER DATABASE ProjectDB_Lab5 SET PARTNER OFF;',
        'ALTER ENDPOINT [Mirroring]'
    )) -Database 'master'

    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
SELECT @@SERVERNAME AS node,
       DB_NAME(database_id) AS db_name,
       mirroring_role_desc,
       mirroring_state_desc,
       mirroring_partner_name,
       mirroring_witness_name
FROM sys.database_mirroring
WHERE database_id = DB_ID(N'ProjectDB_Lab5');
"@

    Invoke-SqlText -Container 'sql2' -Database 'master' -SqlText @"
SELECT @@SERVERNAME AS node,
       DB_NAME(database_id) AS db_name,
       mirroring_role_desc,
       mirroring_state_desc,
       mirroring_partner_name
FROM sys.database_mirroring
WHERE database_id = DB_ID(N'ProjectDB_Lab5');
"@
}

function Run-Lab5MirroringWorkflow {
    $isLinux = Invoke-SqlScalar -Container 'sql1' -Database 'master' -Query "SET NOCOUNT ON; SELECT CASE WHEN @@VERSION LIKE '%Linux%' THEN 1 ELSE 0 END;"
    if ($isLinux -eq '1') {
        Write-Ui -Level WARN -Message 'SQL Server runs on Linux: выполняю lab5 mirroring prep workflow (1.x), final PARTNER/WITNESS attach может быть ограничен платформой.'
    }

    Ensure-Lab5PrimaryDatabase -ForceRecreate
    Reset-Lab5ForMirroring
    Remove-Lab5MirroringCertificateFiles

    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE master;
OPEN MASTER KEY DECRYPTION BY PASSWORD = 'P@ssw0rdTDE2026!';
CREATE CERTIFICATE cert_sql1_principal
WITH SUBJECT = 'sql1 Principal Mirroring Certificate',
START_DATE = '2026-03-22',
EXPIRY_DATE = '2030-12-31';
BACKUP CERTIFICATE cert_sql1_principal
TO FILE = '/var/opt/mssql/backup/cert_sql1.cer'
WITH PRIVATE KEY (
    FILE = '/var/opt/mssql/backup/cert_sql1.pvk',
    ENCRYPTION BY PASSWORD = 'CertPass2026Lab5!'
);
"@

    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '1.b.sql' -Container 'sql2')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '1.с.sql' -Container 'sql3')

    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '1.d.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '1.e.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '1.f.sql' -Container 'sql2')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '1.g(sql1).sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '1.g(sql2).sql' -Container 'sql2')

    Invoke-SqlText -Container 'sql2' -Database 'master' -SqlText @"
SET NOCOUNT ON;
BEGIN TRY
    ALTER DATABASE ProjectDB_Lab5 SET PARTNER = 'TCP://sql1:5022';
    PRINT 'MIRROR_ATTACH_sql2_OK';
END TRY
BEGIN CATCH
    PRINT 'MIRROR_ATTACH_sql2_ERR: ' + ERROR_MESSAGE();
END CATCH;
"@

    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
SET NOCOUNT ON;
BEGIN TRY
    ALTER DATABASE ProjectDB_Lab5 SET PARTNER = 'TCP://sql2:5022';
    PRINT 'MIRROR_ATTACH_sql1_OK';
END TRY
BEGIN CATCH
    PRINT 'MIRROR_ATTACH_sql1_ERR: ' + ERROR_MESSAGE();
END CATCH;
"@

    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
SET NOCOUNT ON;
BEGIN TRY
    ALTER DATABASE ProjectDB_Lab5 SET WITNESS = 'TCP://sql3:5022';
    PRINT 'MIRROR_ATTACH_WITNESS_OK';
END TRY
BEGIN CATCH
    PRINT 'MIRROR_ATTACH_WITNESS_ERR: ' + ERROR_MESSAGE();
END CATCH;
"@

    $mirroringBound = (Invoke-SqlScalar -Container 'sql1' -Database 'master' -Query @"
SET NOCOUNT ON;
SELECT CASE
         WHEN EXISTS (
             SELECT 1
             FROM sys.database_mirroring
             WHERE database_id = DB_ID(N'ProjectDB_Lab5')
               AND mirroring_guid IS NOT NULL
               AND mirroring_partner_name IS NOT NULL
         ) THEN 1
         ELSE 0
       END;
"@) -eq '1'

    if ($mirroringBound) {
        Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
SELECT @@SERVERNAME AS node,
       DB_NAME(database_id) AS db,
       mirroring_role_desc,
       mirroring_state_desc,
       mirroring_partner_name,
       mirroring_witness_name
FROM sys.database_mirroring
WHERE database_id = DB_ID('ProjectDB_Lab5');
"@
    }
    else {
        Write-Ui -Level WARN -Message 'Mirroring handshake (PARTNER/WITNESS) не активирован в этом окружении. Базовый workflow 1.x выполнен: сертификаты, endpoint, backup/restore.'
        Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
SELECT @@SERVERNAME AS node, name AS endpoint_name, state_desc, role_desc
FROM sys.database_mirroring_endpoints;

SELECT name AS db_name, state_desc
FROM sys.databases
WHERE name = N'ProjectDB_Lab5';
"@
        Invoke-SqlText -Container 'sql2' -Database 'master' -SqlText @"
SELECT @@SERVERNAME AS node, name AS endpoint_name, state_desc, role_desc
FROM sys.database_mirroring_endpoints;

SELECT name AS db_name, state_desc
FROM sys.databases
WHERE name = N'ProjectDB_Lab5';
"@
        Invoke-SqlText -Container 'sql3' -Database 'master' -SqlText @"
SELECT @@SERVERNAME AS node, name AS endpoint_name, state_desc, role_desc
FROM sys.database_mirroring_endpoints;
"@
    }
}

function Ensure-Lab5Distributor {
    $isDistributor = Invoke-SqlScalar -Container 'sql1' -Database 'master' -Query "SET NOCOUNT ON; SELECT is_distributor FROM sys.servers WHERE name = @@SERVERNAME;"
    $distDbId = Invoke-SqlScalar -Container 'sql1' -Database 'master' -Query "SET NOCOUNT ON; SELECT DB_ID(N'distribution');"
    if ($isDistributor -eq '1' -and -not [string]::IsNullOrWhiteSpace($distDbId) -and $distDbId -ne 'NULL') {
        Write-Ui -Level INFO -Message 'Distributor is already configured. Skipping replication bootstrap.'
        return
    }

    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '3.1.sql' -Container 'sql1')
}

function Ensure-Lab5PublicationEnabled {
    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab5') IS NULL
    THROW 50000, 'ProjectDB_Lab5 not found on sql1.', 1;

EXEC sp_replicationdboption
    @dbname = N'ProjectDB_Lab5',
    @optname = N'publish',
    @value = N'true';
"@
}

function Ensure-Lab5ReplicationMasterKey {
    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE ProjectDB_Lab5;
SET NOCOUNT ON;

IF EXISTS (
    SELECT 1
    FROM sys.symmetric_keys
    WHERE symmetric_key_id = 101
)
BEGIN
    DROP MASTER KEY;
END;

CREATE MASTER KEY ENCRYPTION BY PASSWORD = N'Lab5ReplMasterKey2026!';
OPEN MASTER KEY DECRYPTION BY PASSWORD = N'Lab5ReplMasterKey2026!';
ALTER MASTER KEY ADD ENCRYPTION BY SERVICE MASTER KEY;
CLOSE MASTER KEY;
"@
}

function Ensure-Lab5DistributionMasterKey {
    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE distribution;
SET NOCOUNT ON;

IF NOT EXISTS (
    SELECT 1
    FROM sys.symmetric_keys
    WHERE symmetric_key_id = 101
)
BEGIN
    CREATE MASTER KEY ENCRYPTION BY PASSWORD = N'Lab5DistMasterKey2026!';
    OPEN MASTER KEY DECRYPTION BY PASSWORD = N'Lab5DistMasterKey2026!';
    ALTER MASTER KEY ADD ENCRYPTION BY SERVICE MASTER KEY;
    CLOSE MASTER KEY;
END;
"@
}

function Reset-Lab5ForReplication {
    Write-Ui -Level WARN -Message 'Resetting lab5 publications/subscriptions before replication scenario...'

    $sql1 = @"
USE master;
SET NOCOUNT ON;

-- Stop replication-related jobs first to release distribution DB usage.
DECLARE @jobName sysname;
DECLARE @agentSessionId int;
SELECT @agentSessionId = MAX(session_id) FROM msdb.dbo.syssessions;

DECLARE job_cursor CURSOR LOCAL FAST_FORWARD FOR
SELECT j.name
FROM msdb.dbo.sysjobs AS j
JOIN msdb.dbo.sysjobactivity AS ja
  ON ja.job_id = j.job_id
 AND ja.session_id = @agentSessionId
WHERE (j.name LIKE N'SQL1-ProjectDB_Lab5-%'
    OR j.name LIKE N'sql1-ProjectDB_Lab5-%'
    OR j.name LIKE N'%Lab5TranPub%')
  AND ja.start_execution_date IS NOT NULL
  AND ja.stop_execution_date IS NULL;

OPEN job_cursor;
FETCH NEXT FROM job_cursor INTO @jobName;
WHILE @@FETCH_STATUS = 0
BEGIN
    BEGIN TRY
        EXEC msdb.dbo.sp_stop_job @job_name = @jobName;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    FETCH NEXT FROM job_cursor INTO @jobName;
END
CLOSE job_cursor;
DEALLOCATE job_cursor;

IF DB_ID(N'ProjectDB_Lab5') IS NOT NULL
BEGIN
    BEGIN TRY
        IF EXISTS (SELECT 1 FROM sys.database_mirroring WHERE database_id = DB_ID(N'ProjectDB_Lab5') AND mirroring_guid IS NOT NULL)
            ALTER DATABASE ProjectDB_Lab5 SET PARTNER OFF;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;

    BEGIN TRY
        EXEC (N'USE ProjectDB_Lab5; EXEC sp_removedbreplication;');
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'distribution')
    BEGIN
        DECLARE @kill nvarchar(max) = N'';
        SELECT @kill = @kill + N'KILL ' + CAST(session_id AS nvarchar(10)) + N';'
        FROM sys.dm_exec_sessions
        WHERE database_id = DB_ID(N'distribution')
          AND session_id <> @@SPID;
        IF @kill <> N'' EXEC(@kill);
    END
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'distribution')
    BEGIN
        ALTER DATABASE distribution SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
        ALTER DATABASE distribution SET MULTI_USER;
    END
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'distribution')
    BEGIN
        BEGIN TRY
            EXEC sp_dropdistpublisher @publisher = N'sql1', @no_checks = 1;
        END TRY
        BEGIN CATCH
            PRINT ERROR_MESSAGE();
        END CATCH;
    END
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'distribution')
        EXEC sp_dropdistributiondb @database = N'distribution';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;

BEGIN TRY
    EXEC sp_dropdistributor @no_checks = 1, @ignore_distributor = 1;
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;
"@
    Invoke-SqlText -Container 'sql1' -SqlText $sql1 -Database 'master'

    $sql3 = @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab5_Sub') IS NOT NULL
BEGIN
    ALTER DATABASE ProjectDB_Lab5_Sub SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE ProjectDB_Lab5_Sub;
END;

IF DB_ID(N'ProjectDB_Lab5_Repl') IS NOT NULL
BEGIN
    ALTER DATABASE ProjectDB_Lab5_Repl SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE ProjectDB_Lab5_Repl;
END;
"@
    Invoke-SqlText -Container 'sql3' -SqlText $sql3 -Database 'master'
}

function Invoke-Lab7DeadlockConcurrent {
    $sessionAPath = Join-Path (Resolve-LabPath -LabName 'lab7') '03_deadlock_session_a.sql'
    $sessionBPath = Join-Path (Resolve-LabPath -LabName 'lab7') '04_deadlock_session_b.sql'

    if (-not (Test-Path -LiteralPath $sessionAPath) -and (Test-LabFileExists -LabName 'lab7' -FileName 'mailhogser1_2.sql')) {
        $sessionAPath = Join-Path (Resolve-LabPath -LabName 'lab7') 'mailhogser1_2.sql'
    }
    if (-not (Test-Path -LiteralPath $sessionBPath) -and (Test-LabFileExists -LabName 'lab7' -FileName 'mailhogser1_3.sql')) {
        $sessionBPath = Join-Path (Resolve-LabPath -LabName 'lab7') 'mailhogser1_3.sql'
    }

    if (-not (Test-Path -LiteralPath $sessionAPath)) {
        throw "Не найден файл: $sessionAPath"
    }
    if (-not (Test-Path -LiteralPath $sessionBPath)) {
        throw "Не найден файл: $sessionBPath"
    }

    $runner = {
        param(
            [string]$SqlFile,
            [string]$Password,
            [string]$Tag
        )

        $ErrorActionPreference = 'Continue'
        $sqlText = Get-Content -LiteralPath $SqlFile -Raw -Encoding UTF8
        if ($sqlText.Length -gt 0 -and $sqlText[0] -eq [char]0xFEFF) {
            $sqlText = $sqlText.Substring(1)
        }

        $output = $sqlText | & docker exec -i sql1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P $Password -C -b -d master -i /dev/stdin 2>&1
        [pscustomobject]@{
            Tag = $Tag
            ExitCode = $LASTEXITCODE
            Output = @($output)
        }
    }

    $maxAttempts = 3
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        Write-Ui -Level STEP -Message "Lab7 deadlock simulation attempt $attempt/$maxAttempts (parallel sessions A/B)"

        $jobA = Start-Job -ScriptBlock $runner -ArgumentList $sessionAPath, $SaPassword, 'A'
        Start-Sleep -Milliseconds 300
        $jobB = Start-Job -ScriptBlock $runner -ArgumentList $sessionBPath, $SaPassword, 'B'

        Wait-Job -Job $jobA, $jobB | Out-Null
        $resultA = Receive-Job -Job $jobA
        $resultB = Receive-Job -Job $jobB
        Remove-Job -Job $jobA, $jobB | Out-Null

        foreach ($line in @($resultA.Output)) {
            if (-not [string]::IsNullOrWhiteSpace("$line")) {
                Write-Host "[LAB7-A] $line"
            }
        }
        foreach ($line in @($resultB.Output)) {
            if (-not [string]::IsNullOrWhiteSpace("$line")) {
                Write-Host "[LAB7-B] $line"
            }
        }

        $combinedOutput = (@($resultA.Output) + @($resultB.Output)) -join "`n"
        $deadlockDetected = $combinedOutput -match '(?i)\b1205\b|deadlock'

        if ($deadlockDetected) {
            Write-Ui -Level INFO -Message 'Deadlock event detected (expected for lab7).'
            return
        }

        Write-Ui -Level WARN -Message 'Deadlock not detected in this attempt, retrying...'
    }

    throw 'Не удалось сымитировать дедлок после нескольких попыток. Проверь конкурентный запуск сессий A/B.'
}

function Run-Lab7Workflow {
    if (Test-AlternateLabPack -LabName 'lab7') {
        Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName 'mailhogser1_1.sql' -Container 'sql1')
        Invoke-Lab7DeadlockConcurrent
        Write-Ui -Level INFO -Message 'Alt-lab7: выполнен сценарий MailHog + deadlock. Log shipping скрипты оставлены для ручного запуска отдельно.'
        return
    }

    Ensure-Lab2Baseline

    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '01_prepare_projectdb_lab7.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '02_setup_deadlock_alerting.sql' -Container 'sql1')
    Invoke-Lab7DeadlockConcurrent
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '05_verify_deadlock_outputs.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '06_log_shipping_plan_notes.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '07a_log_shipping_primary_init.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '07b_log_shipping_secondary_restore.sql' -Container 'sql2')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '07c_log_shipping_primary_delta.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '07d_log_shipping_secondary_apply_delta.sql' -Container 'sql2')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab7' -FileName '07e_log_shipping_planned_failover.sql' -Container 'sql1')
}

function Wait-Lab5ReplicationRow {
    param(
        [Parameter(Mandatory)] [int]$Id,
        [int]$MaxAttempts = 15,
        [int]$DelaySeconds = 4
    )

    for ($i = 1; $i -le $MaxAttempts; $i++) {
        $countRaw = Invoke-SqlScalar -Container 'sql3' -Database 'ProjectDB_Lab5_Sub' -Query "SET NOCOUNT ON; SELECT COUNT(*) FROM dbo.ReplDemo WHERE id = $Id;"
        $count = 0
        if (-not [string]::IsNullOrWhiteSpace($countRaw)) {
            $count = [int]$countRaw
        }

        if ($count -ge 1) {
            Write-Ui -Level INFO -Message "Replication confirmed: row id=$Id delivered to sql3."
            return
        }

        Start-Sleep -Seconds $DelaySeconds
    }

    throw "Replication check failed: row id=$Id did not appear on sql3 in time."
}

function Wait-Lab5ReplicationCategory {
    param(
        [Parameter(Mandatory)] [int]$CategoryId,
        [int]$MaxAttempts = 15,
        [int]$DelaySeconds = 4
    )

    for ($i = 1; $i -le $MaxAttempts; $i++) {
        $countRaw = Invoke-SqlScalar -Container 'sql3' -Database 'ProjectDB_Lab5_Sub' -Query "SET NOCOUNT ON; SELECT COUNT(*) FROM dbo.category WHERE category_id = $CategoryId;"
        $count = 0
        if (-not [string]::IsNullOrWhiteSpace($countRaw)) {
            $count = [int]$countRaw
        }

        if ($count -ge 1) {
            Write-Ui -Level INFO -Message "Replication confirmed: category_id=$CategoryId delivered to sql3."
            return
        }

        Start-Sleep -Seconds $DelaySeconds
    }

    throw "Replication check failed: category_id=$CategoryId did not appear on sql3 in time."
}

function Configure-Lab5DistributionAgent {
    $safePwd = $SaPassword.Replace("'", "''")
    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE distribution;
SET NOCOUNT ON;

DECLARE @distJobName sysname;
SELECT TOP (1) @distJobName = name
FROM dbo.MSdistribution_agents
WHERE publication = N'Lab5TranPub'
  AND subscriber_db = N'ProjectDB_Lab5_Sub'
ORDER BY id DESC;

IF @distJobName IS NULL
    THROW 50000, 'Distribution agent job for Lab5TranPub was not found.', 1;

DECLARE @logReaderJobName sysname;
SELECT TOP (1) @logReaderJobName = name
FROM dbo.MSlogreader_agents
WHERE publisher_db = N'ProjectDB_Lab5'
ORDER BY id DESC;

IF @logReaderJobName IS NULL
    THROW 50000, 'Log Reader agent job for ProjectDB_Lab5 was not found.', 1;

DECLARE @logReaderCmd nvarchar(max) =
N'-Publisher [sql1] -PublisherDB [ProjectDB_Lab5] -Distributor [sql1] -DistributorSecurityMode 0 -DistributorLogin [sa] -DistributorPassword [$safePwd] -Continuous -EncryptionLevel 0';

DECLARE @distCmd nvarchar(max) =
N'-Subscriber [sql3] -SubscriberDB [ProjectDB_Lab5_Sub] -SubscriberSecurityMode 0 -SubscriberLogin [sa] -SubscriberPassword [$safePwd] -Publisher [sql1] -Distributor [sql1] -DistributorSecurityMode 0 -DistributorLogin [sa] -DistributorPassword [$safePwd] -Publication [Lab5TranPub] -PublisherDB [ProjectDB_Lab5] -Continuous -EncryptionLevel 0';

EXEC msdb.dbo.sp_update_jobstep
    @job_name = @logReaderJobName,
    @step_id = 2,
    @command = @logReaderCmd;

EXEC msdb.dbo.sp_update_jobstep
    @job_name = @distJobName,
    @step_id = 2,
    @command = @distCmd;

-- Do not force stop/start here: SQL Agent can reject requests in pending state.
-- Updated commands will be used by next normal agent cycle/restart.
"@
}

function Get-JobIsActive {
    param([Parameter(Mandatory)] [string]$JobName)

    $safeName = $JobName.Replace("'", "''")
    $raw = Invoke-SqlScalar -Container 'sql1' -Database 'master' -Query @"
SET NOCOUNT ON;
DECLARE @sid int;
SELECT @sid = MAX(session_id) FROM msdb.dbo.syssessions;

SELECT CASE
    WHEN EXISTS
    (
        SELECT 1
        FROM msdb.dbo.sysjobactivity ja
        JOIN msdb.dbo.sysjobs j ON j.job_id = ja.job_id
        WHERE ja.session_id = @sid
          AND j.name = N'$safeName'
          AND ja.stop_execution_date IS NULL
          AND (ja.start_execution_date IS NOT NULL OR ja.run_requested_date IS NOT NULL)
    ) THEN 1
    ELSE 0
END;
"@

    return ($raw -eq '1')
}

function Restart-AgentJobSafe {
    param([Parameter(Mandatory)] [string]$JobName)

    $safeName = $JobName.Replace("'", "''")
    if (Get-JobIsActive -JobName $JobName) {
        Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE msdb;
BEGIN TRY
    EXEC dbo.sp_stop_job @job_name = N'$safeName';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;
"@
    }

    for ($i = 1; $i -le 15; $i++) {
        Start-Sleep -Milliseconds 600
        if (-not (Get-JobIsActive -JobName $JobName)) {
            break
        }
    }

    if (-not (Get-JobIsActive -JobName $JobName)) {
        Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE msdb;
BEGIN TRY
    EXEC dbo.sp_start_job @job_name = N'$safeName';
END TRY
BEGIN CATCH
    PRINT ERROR_MESSAGE();
END CATCH;
"@
    }
}

function Restart-Lab5ReplicationAgents {
    $logJob = Invoke-SqlScalar -Container 'sql1' -Database 'master' -Query "SET NOCOUNT ON; SELECT TOP (1) name FROM distribution.dbo.MSlogreader_agents WHERE publisher_db = N'ProjectDB_Lab5' ORDER BY id DESC;"
    $distJob = Invoke-SqlScalar -Container 'sql1' -Database 'master' -Query "SET NOCOUNT ON; SELECT TOP (1) name FROM distribution.dbo.MSdistribution_agents WHERE publication = N'Lab5TranPub' AND subscriber_db = N'ProjectDB_Lab5_Sub' ORDER BY id DESC;"

    if (-not [string]::IsNullOrWhiteSpace($logJob)) {
        Restart-AgentJobSafe -JobName $logJob
    }
    if (-not [string]::IsNullOrWhiteSpace($distJob)) {
        Restart-AgentJobSafe -JobName $distJob
    }
}

function Sync-Lab5CategoryToSubscriber {
    Write-Ui -Level STEP -Message 'Synchronizing dbo.category from sql1/ProjectDB_Lab5 to sql3/ProjectDB_Lab5_Sub...'

    $sourceQuery = @"
SET NOCOUNT ON;
SELECT CAST(category_id AS varchar(20)) + '|' +
       CONVERT(varchar(max), CONVERT(varbinary(max), name), 2) + '|' +
       ISNULL(CONVERT(varchar(max), CONVERT(varbinary(max), [description]), 2), '')
FROM dbo.category
ORDER BY category_id;
"@

    $sourceCmd = @(
        'exec', '-i',
        'sql1',
        '/opt/mssql-tools18/bin/sqlcmd',
        '-S', 'localhost',
        '-U', 'sa',
        '-P', $SaPassword,
        '-C',
        '-b',
        '-d', 'ProjectDB_Lab5',
        '-h', '-1',
        '-W',
        '-w', '65535',
        '-i', '/dev/stdin'
    )

    $rawLines = $sourceQuery | & docker @sourceCmd 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw 'Failed to read category rows from sql1 for replication seed.'
    }

    $rows = @($rawLines | ForEach-Object { $_.ToString().Trim() } | Where-Object { $_ -match '^\d+\|' })
    if ($rows.Count -eq 0) {
        throw 'Source category set on sql1 is empty, cannot seed subscriber.'
    }

    $sqlLines = New-Object System.Collections.Generic.List[string]
    $sqlLines.Add('USE ProjectDB_Lab5_Sub;')
    $sqlLines.Add('SET NOCOUNT ON;')
    $sqlLines.Add('DELETE FROM dbo.category;')

    foreach ($row in $rows) {
        $parts = $row.Split('|', 3)
        if ($parts.Count -lt 2) {
            continue
        }

        $id = $parts[0]
        $nameHex = $parts[1]
        $descHex = if ($parts.Count -ge 3) { $parts[2] } else { '' }
        $descExpr = if ([string]::IsNullOrWhiteSpace($descHex)) { 'NULL' } else { "CONVERT(nvarchar(max),0x$descHex)" }

        $sqlLines.Add("INSERT INTO dbo.category(category_id,name,[description]) VALUES ($id, CONVERT(nvarchar(45),0x$nameHex), $descExpr);")
    }

    $sqlLines.Add('SELECT COUNT(*) AS category_rows_after_seed FROM dbo.category;')
    Invoke-SqlText -Container 'sql3' -Database 'master' -SqlText ($sqlLines -join "`n")
}

function Run-Lab5ReplicationWorkflow {
    Ensure-Lab5PrimaryDatabase
    Reset-Lab5ForReplication
    Ensure-Lab5Distributor
    Ensure-Lab5PublicationEnabled
    Ensure-Lab5DistributionMasterKey

    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '3.2.sql' -Container 'sql1')
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '3.2(sql3).sql' -Container 'sql3')
    Sync-Lab5CategoryToSubscriber
    Ensure-Lab5ReplicationMasterKey
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '3.3.sql' -Container 'sql1')
    Configure-Lab5DistributionAgent
    Restart-Lab5ReplicationAgents
    Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName '3.5.sql' -Container 'sql3')
    Start-Sleep -Seconds 5
    Write-Ui -Level INFO -Message 'Replication topology is ready. Manual check: change dbo.category on sql1 (ProjectDB_Lab5), then query dbo.category on sql3 (ProjectDB_Lab5_Sub).'
}

function Run-Lab5LogShippingSyncWorkflow {
    Ensure-Lab5PrimaryDatabase
    Reset-Lab5ForLogShipping

    Write-Ui -Level STEP -Message 'Re-seeding sql2/ProjectDB_Lab5 from sql1 and applying log shipping delta...'

    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;
BACKUP DATABASE ProjectDB_Lab5
TO DISK = N'/var/opt/mssql/backup/logshipping/DEMO_LS_FULL.bak'
WITH INIT, FORMAT, STATS = 5;

BACKUP LOG ProjectDB_Lab5
TO DISK = N'/var/opt/mssql/backup/logshipping/DEMO_LS_INIT.trn'
WITH INIT, STATS = 5;
"@

    Invoke-SqlText -Container 'sql2' -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;
IF DB_ID(N'ProjectDB_Lab5') IS NOT NULL
BEGIN
    BEGIN TRY
        ALTER DATABASE ProjectDB_Lab5 SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    END TRY
    BEGIN CATCH
    END CATCH;

    BEGIN TRY
        RESTORE DATABASE ProjectDB_Lab5 WITH RECOVERY;
    END TRY
    BEGIN CATCH
    END CATCH;

    BEGIN TRY
        DROP DATABASE ProjectDB_Lab5;
    END TRY
    BEGIN CATCH
        PRINT ERROR_MESSAGE();
    END CATCH;
END;

RESTORE DATABASE ProjectDB_Lab5
FROM DISK = N'/var/opt/mssql/backup/logshipping/DEMO_LS_FULL.bak'
WITH MOVE N'ProjectDB_Lab5' TO N'/var/opt/mssql/data/ProjectDB_Lab5.mdf',
     MOVE N'ProjectDB_Lab5_log' TO N'/var/opt/mssql/data/ProjectDB_Lab5_log.ldf',
     NORECOVERY, REPLACE, STATS = 5;

RESTORE LOG ProjectDB_Lab5
FROM DISK = N'/var/opt/mssql/backup/logshipping/DEMO_LS_INIT.trn'
WITH STANDBY = N'/var/opt/mssql/backup/logshipping/ProjectDB_Lab5_undo.tuf', STATS = 5;
"@

    Invoke-SqlText -Container 'sql1' -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;
BACKUP LOG ProjectDB_Lab5
TO DISK = N'/var/opt/mssql/backup/logshipping/DEMO_LS_DELTA1.trn'
WITH INIT, STATS = 5;
"@

    Invoke-SqlText -Container 'sql2' -Database 'master' -SqlText @"
USE master;
SET NOCOUNT ON;
BEGIN TRY
    ALTER DATABASE ProjectDB_Lab5 SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
END TRY
BEGIN CATCH
END CATCH;

RESTORE LOG ProjectDB_Lab5
FROM DISK = N'/var/opt/mssql/backup/logshipping/DEMO_LS_DELTA1.trn'
WITH STANDBY = N'/var/opt/mssql/backup/logshipping/ProjectDB_Lab5_undo.tuf', STATS = 5;

BEGIN TRY
    ALTER DATABASE ProjectDB_Lab5 SET MULTI_USER;
END TRY
BEGIN CATCH
END CATCH;

USE ProjectDB_Lab5;
SELECT TOP (20) category_id, name
FROM dbo.category
ORDER BY category_id DESC;
"@
}

function Convert-Lab6TimeToSqlAgentInt {
    param([Parameter(Mandatory)] [string]$TimeHHMM)

    $value = $TimeHHMM.Trim()
    if ($value -notmatch '^(?:[01]\d|2[0-3]):[0-5]\d$') {
        throw "Lab6FullBackupTime must be in HH:mm format, got '$TimeHHMM'"
    }

    $parts = $value.Split(':')
    $hour = [int]$parts[0]
    $minute = [int]$parts[1]
    return ($hour * 10000) + ($minute * 100)
}

function Apply-Lab6ScheduleOverrides {
    $fullStartTime = Convert-Lab6TimeToSqlAgentInt -TimeHHMM $Lab6FullBackupTime
    $diffHours = $Lab6DiffIntervalHours
    $logMinutes = $Lab6LogIntervalMinutes

    Write-Ui -Level STEP -Message "Applying lab6 schedule params: full=$Lab6FullBackupTime, diff every ${diffHours}h, log every ${logMinutes}m"

    Invoke-SqlText -Container 'sql1' -Database 'msdb' -SqlText @"
USE msdb;
SET NOCOUNT ON;

IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'LAB6_SCH_Daily_02_00')
BEGIN
    EXEC dbo.sp_update_schedule
        @name = N'LAB6_SCH_Daily_02_00',
        @enabled = 1,
        @freq_type = 4,
        @freq_interval = 1,
        @freq_recurrence_factor = 1,
        @active_start_time = $fullStartTime;
END;

IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'LAB6_SCH_Every_6h')
BEGIN
    EXEC dbo.sp_update_schedule
        @name = N'LAB6_SCH_Every_6h',
        @enabled = 1,
        @freq_type = 4,
        @freq_interval = 1,
        @freq_recurrence_factor = 1,
        @freq_subday_type = 8,
        @freq_subday_interval = $diffHours,
        @active_start_time = 0;
END;

IF EXISTS (SELECT 1 FROM dbo.sysschedules WHERE name = N'LAB6_SCH_Every_15min')
BEGIN
    EXEC dbo.sp_update_schedule
        @name = N'LAB6_SCH_Every_15min',
        @enabled = 1,
        @freq_type = 4,
        @freq_interval = 1,
        @freq_recurrence_factor = 1,
        @freq_subday_type = 4,
        @freq_subday_interval = $logMinutes,
        @active_start_time = 0;
END;

SELECT name, freq_type, freq_subday_type, freq_subday_interval, active_start_time
FROM dbo.sysschedules
WHERE name IN (N'LAB6_SCH_Daily_02_00', N'LAB6_SCH_Every_6h', N'LAB6_SCH_Every_15min')
ORDER BY name;
"@
}

function Run-Lab5Workflow {
    param(
        [Parameter(Mandatory)] [ValidateSet('logshipping', 'logshipping_sync', 'mirroring', 'replication')] [string]$Mode
    )

    Write-Ui -Level INFO -Message "Lab5 mode selected: $Mode"

    if (Test-AlternateLabPack -LabName 'lab5' -and -not (Test-LabFileExists -LabName 'lab5' -FileName '2.1.sql')) {
        switch ($Mode) {
            'logshipping' {
                Ensure-Lab5PrimaryDatabase -ForceRecreate
                Reset-Lab5ForLogShipping
                Write-Ui -Level WARN -Message 'Alt-lab5: запускаю ваш набор log shipping скриптов.'
                Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName 'logshipser1.sql' -Container 'sql1')
                Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName 'logshipser2.sql' -Container 'sql2')
                return
            }
            'replication' {
                Ensure-Lab5PrimaryDatabase -ForceRecreate
                Reset-Lab5ForReplication
                Write-Ui -Level WARN -Message 'Alt-lab5: запускаю ваш набор replication скриптов.'
                Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName 'repser2.sql' -Container 'sql3')
                Run-ScriptItem -ScriptItem (New-ScriptItem -LabName 'lab5' -FileName 'repser1.sql' -Container 'sql1')
                return
            }
            'mirroring' {
                Write-Ui -Level WARN -Message 'Alt-lab5: запускаю пошаговый mirroring workflow по вашим 01_mirroringser/02_mirroringser/03_mirroringser файлам.'
                Run-AltLab5MirroringWorkflow
                return
            }
            'logshipping_sync' {
                throw 'Alt-lab5 logshipping_sync не поддержан для вашего набора файлов. Используй режим logshipping.'
            }
        }
    }

    switch ($Mode) {
        'logshipping' {
            Ensure-Lab5PrimaryDatabase -ForceRecreate
            Reset-Lab5ForLogShipping

            $workflow = @(
                (New-ScriptItem -LabName 'lab5' -FileName '2.1.sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab5' -FileName '2.1(sql2).sql' -Container 'sql2'),
                (New-ScriptItem -LabName 'lab5' -FileName '2.2(sql1).sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab5' -FileName '2.2(sql2).sql' -Container 'sql2'),
                (New-ScriptItem -LabName 'lab5' -FileName '2.3(sql1).sql' -Container 'sql1'),
                (New-ScriptItem -LabName 'lab5' -FileName '2.3(sql2).sql' -Container 'sql2')
            )

            foreach ($item in $workflow) {
                Run-ScriptItem -ScriptItem $item
            }
        }
        'logshipping_sync' {
            Run-Lab5LogShippingSyncWorkflow
        }
        'mirroring' {
            Run-Lab5MirroringWorkflow
        }
        'replication' {
            Run-Lab5ReplicationWorkflow
        }
    }
}

function Run-ScriptItem {
    param([Parameter(Mandatory)] $ScriptItem)

    Write-Ui -Level STEP -Message "Запускаю $($ScriptItem.Lab)/$($ScriptItem.Name)"

    switch ($ScriptItem.Extension) {
        '.sql' {
            if ($ScriptItem.Name -eq '02_setup_deadlock_alerting.sql' -and -not [string]::IsNullOrWhiteSpace($Lab7OperatorEmail)) {
                $email = $Lab7OperatorEmail.Trim()
                if ($email -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') {
                    throw "Некорректный формат Lab7OperatorEmail: $email"
                }

                Write-Ui -Level INFO -Message "Lab7 deadlock notification email: $email"
                $sqlText = Get-Content -LiteralPath $ScriptItem.Path -Raw -Encoding UTF8
                if ($sqlText.Length -gt 0 -and $sqlText[0] -eq [char]0xFEFF) {
                    $sqlText = $sqlText.Substring(1)
                }

                $escapedEmail = $email.Replace("'", "''")
                $operatorPattern = "DECLARE\s+@OperatorEmail\s+nvarchar\(320\)\s*=\s*N'[^']*';"
                if (-not [regex]::IsMatch($sqlText, $operatorPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                    throw 'Не удалось применить Lab7OperatorEmail: не найден DECLARE @OperatorEmail.'
                }
                $updatedSql = [regex]::Replace(
                    $sqlText,
                    $operatorPattern,
                    "DECLARE @OperatorEmail nvarchar(320) = N'$escapedEmail';",
                    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
                )

                Invoke-SqlText -Container $ScriptItem.TargetContainer -SqlText $updatedSql
            }
            else {
                Invoke-SqlFile -FilePath $ScriptItem.Path -Container $ScriptItem.TargetContainer
            }
        }
        '.ps1' {
            $params = @{}
            if ($ScriptItem.Name -eq '02_export_table.ps1') {
                $params['Container'] = $ScriptItem.TargetContainer
                $params['SqlPassword'] = $SaPassword
            }
            elseif ($ScriptItem.Name -eq 'lab8_orchestrator.ps1') {
                $params['SaPassword'] = $SaPassword
                if ($ForceRecreate) { $params['ForceRecreate'] = $true }
                if ($RunPlannedFailover) { $params['RunPlannedFailover'] = $true }
                if ($SkipSnapshot) { $params['SkipSnapshot'] = $true }
                if ($SkipErrorDemo) { $params['SkipErrorDemo'] = $true }
            }

            Invoke-PsFile -FilePath $ScriptItem.Path -Parameters $params
        }
        default {
            throw "Неподдерживаемый тип файла: $($ScriptItem.Path)"
        }
    }

    Write-Ui -Level INFO -Message "Готово: $($ScriptItem.Name)"
}

function Ensure-Lab8Database {
    Write-Ui -Level INFO -Message 'Проверяю наличие ProjectDB_Lab8 на sql1...'
    $dbId = Invoke-SqlScalar -Container 'sql1' -Query "SET NOCOUNT ON; SELECT DB_ID(N'ProjectDB_Lab8');"

    if ([string]::IsNullOrWhiteSpace($dbId) -or $dbId -eq 'NULL') {
        Write-Ui -Level WARN -Message 'ProjectDB_Lab8 не найдена. Запускаю auto-bootstrap через lab8_orchestrator.ps1'
        Run-Lab8Orchestrator
    }
}

function Run-Lab8Orchestrator {
    Start-LabInfrastructure -WaitSql

    $path = Join-Path $script:RepoRoot 'lab8/lab8_orchestrator.ps1'
    if (-not (Test-Path -LiteralPath $path)) {
        throw 'Файл lab8/lab8_orchestrator.ps1 не найден.'
    }

    $item = [pscustomobject]@{
        Lab = 'lab8'
        Name = 'lab8_orchestrator.ps1'
        Path = $path
        Extension = '.ps1'
        TargetContainer = 'sql1'
    }

    Run-ScriptItem -ScriptItem $item
}

function Run-TicketWorkflow {
    Start-LabInfrastructure -WaitSql
    Ensure-Lab8Database

    $lab = 'ticket_restore_import'
    $ordered = @(
        '00_seed_course_data.sql',
        '01_prepare_backup.sql',
        '02_export_table.ps1',
        '03_test_data_change.sql',
        '04_restore_under_new_name.sql',
        '05_compare_restore_vs_import.sql'
    )

    foreach ($name in $ordered) {
        $path = Join-Path $script:RepoRoot (Join-Path $lab $name)
        if (-not (Test-Path -LiteralPath $path)) {
            throw "Файл workflow не найден: $path"
        }

        $ext = [System.IO.Path]::GetExtension($path).ToLowerInvariant()
        $item = [pscustomobject]@{
            Lab = $lab
            Name = $name
            Path = $path
            Extension = $ext
            TargetContainer = 'sql1'
        }

        Run-ScriptItem -ScriptItem $item
    }
}

function Run-LabInBatch {
    param([Parameter(Mandatory)] [string]$LabName)

    if ($LabName -eq 'lab8') {
        Run-Lab8Orchestrator
        return
    }

    if ($LabName -eq 'lab5') {
        Start-LabInfrastructure -WaitSql
        Run-Lab5Workflow -Mode $Lab5Mode
        return
    }

    if ($LabName -eq 'ticket_restore_import') {
        Run-TicketWorkflow
        return
    }

    if ($LabName -eq 'lab7') {
        Start-LabInfrastructure -WaitSql
        Run-Lab7Workflow
        return
    }

    Start-LabInfrastructure -WaitSql
    
    if ($LabName -eq 'lab2') {
        # Lab2 scripts are not idempotent; run in full baseline mode by default.
        Ensure-Lab2Baseline -ForceRecreate:$true
        return
    }
    if ($LabName -eq 'lab4' -or ($LabName -eq 'lab3' -and -not (Test-AlternateLabPack -LabName 'lab3'))) {
        Ensure-Lab2Baseline
    }
    if ($LabName -eq 'lab3' -and -not (Test-AlternateLabPack -LabName 'lab3')) {
        Reset-Lab3Artifacts
    }
    if ($LabName -eq 'lab4') {
        Ensure-MasterKeyAutoOpen
    }
    if ($LabName -eq 'lab6') {
        Ensure-Lab6PrimaryDatabase -ForceRecreate
    }
    else {
        Prepare-LabContext -LabName $LabName
    }

    $workflow = Get-LabWorkflow -LabName $LabName
    if ($null -ne $workflow) {
        $workflowItems = @($workflow)
        if ($workflowItems.Count -eq 0) {
            return
        }

        foreach ($scriptItem in $workflowItems) {
            Run-ScriptItem -ScriptItem $scriptItem
        }
        if ($LabName -eq 'lab3' -and -not (Test-AlternateLabPack -LabName 'lab3')) {
            Ensure-Lab3CustomPrincipal
        }
        if ($LabName -eq 'lab6') {
            Apply-Lab6ScheduleOverrides
        }
        return
    }

    $scripts = @(Get-LabScripts -LabName $LabName)

    if ($scripts.Count -eq 0) {
        Write-Ui -Level WARN -Message "В лабораторной '$LabName' не найдено .sql/.ps1"
        return
    }

    foreach ($scriptItem in $scripts) {
        Run-ScriptItem -ScriptItem $scriptItem
    }
    if ($LabName -eq 'lab3' -and -not (Test-AlternateLabPack -LabName 'lab3')) {
        Ensure-Lab3CustomPrincipal
    }
    if ($LabName -eq 'lab6') {
        Apply-Lab6ScheduleOverrides
    }
}

function Print-LabCatalog {
    $labs = @(Get-LabFolders)
    foreach ($lab in $labs) {
        $scripts = @(Get-LabScripts -LabName $lab.Name)
        Write-Host "`n[$($lab.Name)]"
        if ($scripts.Count -eq 0) {
            Write-Host '  (нет исполняемых скриптов)'
            continue
        }

        foreach ($s in $scripts) {
            Write-Host ("  - {0}  -> {1}" -f $s.Name, $s.TargetContainer)
        }
    }
    Write-Host ''
}

function Select-LabNameInteractive {
    $labs = @(Get-LabFolders)
    for ($i = 0; $i -lt $labs.Count; $i++) {
        Write-Host ("{0}. {1}" -f ($i + 1), $labs[$i].Name)
    }

    $raw = Read-Host 'Выбери лабораторную (номер)'
    $idx = 0
    if (-not [int]::TryParse($raw, [ref]$idx)) {
        throw 'Нужно ввести номер.'
    }

    if ($idx -lt 1 -or $idx -gt $labs.Count) {
        throw 'Номер вне диапазона.'
    }

    return $labs[$idx - 1].Name
}

function Select-ScriptInteractive {
    param([Parameter(Mandatory)] [string]$LabName)

    $scripts = @(Get-LabScripts -LabName $LabName)
    if ($scripts.Count -eq 0) {
        throw "В лабораторной '$LabName' нет исполняемых скриптов."
    }

    for ($i = 0; $i -lt $scripts.Count; $i++) {
        Write-Host ("{0}. {1}  -> {2}" -f ($i + 1), $scripts[$i].Name, $scripts[$i].TargetContainer)
    }

    $raw = Read-Host 'Выбери скрипт (номер)'
    $idx = 0
    if (-not [int]::TryParse($raw, [ref]$idx)) {
        throw 'Нужно ввести номер.'
    }

    if ($idx -lt 1 -or $idx -gt $scripts.Count) {
        throw 'Номер вне диапазона.'
    }

    return $scripts[$idx - 1]
}

function Show-Status {
    $status = Get-ContainerStatus
    Write-Host ''
    $status | Format-Table -AutoSize
    Write-Host ''
}

function Show-Menu {
    while ($true) {
        Write-Host '=== SQL Lab Control ==='
        Write-Host '1. Поднять/обновить инфраструктуру'
        Write-Host '2. Показать статус контейнеров'
        Write-Host '3. Показать каталог лабораторных и скриптов'
        Write-Host '4. Запустить lab8 orchestrator (полная автонастройка)'
        Write-Host '5. Запустить ticket_restore_import workflow'
        Write-Host '6. Запустить лабораторную целиком'
        Write-Host '7. Запустить один скрипт'
        Write-Host '0. Выход'

        $choice = Read-Host 'Выбор'
        try {
            switch ($choice) {
                '1' { Start-LabInfrastructure -WaitSql }
                '2' { Show-Status }
                '3' { Print-LabCatalog }
                '4' { Run-Lab8Orchestrator }
                '5' { Run-TicketWorkflow }
                '6' {
                    $labName = Select-LabNameInteractive
                    Run-LabInBatch -LabName $labName
                }
                '7' {
                    Start-LabInfrastructure -WaitSql
                    $labName = Select-LabNameInteractive
                    $item = Select-ScriptInteractive -LabName $labName
                    Run-ScriptItem -ScriptItem $item
                }
                '0' {
                    Write-Ui -Level INFO -Message 'Выход.'
                    return
                }
                default {
                    Write-Ui -Level WARN -Message 'Неизвестный пункт меню.'
                }
            }
        }
        catch {
            Write-Ui -Level ERROR -Message $_.Exception.Message
        }

        Write-Host ''
    }
}

$SaPassword = Resolve-SaPassword -Current $SaPassword

try {
    switch ($Action) {
        'menu' {
            Show-Menu
        }
        'up' {
            Start-LabInfrastructure -WaitSql
        }
        'down' {
            Assert-DockerCli
            Write-Ui -Level STEP -Message 'Опускаю инфраструктуру (sql1/sql2/sql3/mailhog)...'
            Invoke-Compose -Args @('down')
        }
        'status' {
            Show-Status
        }
        'list' {
            Print-LabCatalog
        }
        'lab8' {
            Run-Lab8Orchestrator
        }
        'ticket' {
            Run-TicketWorkflow
        }
        'run-lab' {
            if ([string]::IsNullOrWhiteSpace($Lab)) {
                throw 'Для -Action run-lab нужно передать -Lab (например lab5).'
            }
            Run-LabInBatch -LabName $Lab
        }
        'run-file' {
            if ([string]::IsNullOrWhiteSpace($File)) {
                throw 'Для -Action run-file нужно передать -File.'
            }

            $resolvedPath = $File
            if (-not [System.IO.Path]::IsPathRooted($resolvedPath)) {
                $resolvedPath = Join-Path $script:RepoRoot $resolvedPath
            }
            $resolvedPath = [System.IO.Path]::GetFullPath($resolvedPath)

            if (-not (Test-Path -LiteralPath $resolvedPath)) {
                throw "Файл не найден: $resolvedPath"
            }

            Start-LabInfrastructure -WaitSql

            $labDir = Split-Path -Leaf (Split-Path -Parent $resolvedPath)
            $name = Split-Path -Leaf $resolvedPath
            $item = [pscustomobject]@{
                Lab = $labDir
                Name = $name
                Path = $resolvedPath
                Extension = [System.IO.Path]::GetExtension($resolvedPath).ToLowerInvariant()
                TargetContainer = Get-DefaultContainerForScript -LabName $labDir -FileName $name
            }

            Prepare-LabContext -LabName $labDir
            Run-ScriptItem -ScriptItem $item
        }
        'lab7-deadlock' {
            Start-LabInfrastructure -WaitSql
            Run-Lab7Workflow
        }
    }
}
catch {
    Write-Ui -Level ERROR -Message $_.Exception.Message
    exit 1
}
