function Update-WingetApps {
    [CmdletBinding()]
    param([switch]$AtualizarUsuario)

    Write-Host ""

    try {

        # ============================================================
        # 1. LOCALIZAR O WINGET
        # ============================================================

        $wingetExe = $null

        $wingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue

        if ($wingetCommand) {
            $wingetExe = $wingetCommand.Source
        }

        # O atalho (alias) do winget em AppData\Local\Microsoft\WindowsApps pode nao abrir quando o
        # Guardian roda com outra conta (erro "Nao e possivel o acesso ao arquivo pelo sistema").
        # Preferir o executavel real em Program Files\WindowsApps; o atalho fica como ultimo recurso.
        $wingetAlias = $null
        if ($wingetExe -and $wingetExe -match '(?i)\\AppData\\Local\\Microsoft\\WindowsApps\\') {
            $wingetAlias = $wingetExe
            $wingetExe = $null
        }

        if (-not $wingetExe) {

            $wingetExe = Get-ChildItem `
                "C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_*\winget.exe" `
                -ErrorAction SilentlyContinue |
                Where-Object { $_.Length -gt 0 } |
                Sort-Object LastWriteTime -Descending |
                Select-Object -First 1 -ExpandProperty FullName
        }

        if (-not $wingetExe -and $wingetAlias) { $wingetExe = $wingetAlias }

        if (-not $wingetExe) {

            Show-Header `
                -Text "Winget não está disponível. Fase ignorada." `
                -Color $Yellow


            return [PSCustomObject]@{
                MensagemTecnica = "Winget não encontrado."
                ExitCode        = $null
            }
        }



        # ============================================================
        # 2. LOCALIZAR MICROSOFT.WINGET.SOURCE
        # ============================================================

        $sourceManifest = Get-ChildItem `
            "C:\Program Files\WindowsApps\Microsoft.Winget.Source_*\AppXManifest.xml" `
            -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 1 -ExpandProperty FullName


        # ============================================================
        # 3. TENTAR REGISTRAR MICROSOFT.WINGET.SOURCE
        # ============================================================

        if ($sourceManifest) {

            try {

                Write-Host "- Preparando origem do Winget..."

                $windowsPowerShell = `
                    "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"

                if (Test-Path $windowsPowerShell) {

                    $escapedManifest = $sourceManifest.Replace("'", "''")

                    $registerCommand = `
                        "Add-AppxPackage -DisableDevelopmentMode -Register '$escapedManifest' -ErrorAction Stop"

                    $registerProcess = Start-Process `
                        -FilePath $windowsPowerShell `
                        -ArgumentList @(
                            "-NoProfile",
                            "-NonInteractive",
                            "-ExecutionPolicy",
                            "Bypass",
                            "-Command",
                            $registerCommand
                        ) `
                        -NoNewWindow `
                        -Wait `
                        -PassThru

                }

            }
            catch {

            }
        }


        # ============================================================
        # 4. RECONSTRUIR FONTES (NÃO FATAL)
        # ============================================================

        try {

            Write-Host "- Verificando fontes do Winget..."

            $resetProcess = Start-Process `
                -FilePath $wingetExe `
                -ArgumentList @(
                    "source",
                    "reset",
                    "--force"
                ) `
                -NoNewWindow `
                -Wait `
                -PassThru


        }
        catch {

        }


        # ============================================================
        # 5. ATUALIZAR FONTES (NÃO FATAL)
        # ============================================================

        try {

            $sourceProcess = Start-Process `
                -FilePath $wingetExe `
                -ArgumentList @(
                    "source",
                    "update",
                    "--disable-interactivity"
                ) `
                -NoNewWindow `
                -Wait `
                -PassThru


            if ($sourceProcess.ExitCode -ne 0) {

            }
        }
        catch {

        }


        # ============================================================
        # 5A. PROTEGER POWERSHELL 7 CONTRA WINGET UPGRADE --ALL
        # Sem "pin list": tentar criar o pin no contexto efetivo do Winget.
        # Resultado aceito: criado agora ou ja existente.
        # Outros erros impedem o upgrade sem protecao.
        # ============================================================

        Write-Host "- Garantindo bloqueio do PowerShell 7 (contexto atual)..."

        $pinOutput = @(& $wingetExe pin add --id Microsoft.PowerShell --exact --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { [string]$_ })
        $pinExitCode = $LASTEXITCODE
        $pinText = $pinOutput -join "`n"
        $pinJaExiste = $pinText -match '(?i)(already\s+(?:has\s+)?(?:a\s+)?pin|already\s+pinned|pin\s+already\s+exists|pin\s+exists|marcador[^\r\n]{0,90}j[aá]\s+existe|j[aá]\s+existe[^\r\n]{0,90}marcador|pino[^\r\n]{0,90}j[aá]\s+existe)'
        $pinCriado = ($pinExitCode -eq 0)

        if (-not ($pinCriado -or $pinJaExiste)) {
            Write-Host "- FALHA no bloqueio do PowerShell 7; upgrade administrativo nao executado." -ForegroundColor Yellow
            return [PSCustomObject]@{
                MensagemTecnica = "Nao foi possivel estabelecer ou reconhecer o pin do PowerShell 7 (contexto administrativo). Codigo=$pinExitCode. $pinText"
                ExitCode        = 1
            }
        }

        Write-Host "- Bloqueio do PowerShell 7: $(if ($pinCriado) { 'criado' } else { 'ja existente' })."

        # ============================================================
        # 5B. PRESERVAR O IDIOMA PT-BR
        # No Winget, alguns programas tem um pacote por idioma (o pacote sem sufixo e o en-US) e
        # "upgrade --all" trocaria a versao em portugues pela em ingles. Para cada programa da lista
        # abaixo instalado em pt-BR ou en-US (clientes 100% brasileiros): bloquear o pacote en-US no
        # upgrade geral e atualizar/instalar pelo pacote pt-BR. Um en-US vira pt-BR. Programa ausente: nada muda.
        # ============================================================

        $idiomaProgramas = @(
            @{ Nome = 'Firefox';         Regex = '^Mozilla Firefox\s+(?!ESR)(?:[\d.]+\s+)?\((?:x64|x86) (?:pt-BR|en-US)\)$';       IdBloquear = 'Mozilla.Firefox';         IdPtBr = 'Mozilla.Firefox.pt-BR' },
            @{ Nome = 'Firefox ESR';     Regex = '^Mozilla Firefox ESR\s+(?:[\d.]+\s+)?\((?:x64|x86) (?:pt-BR|en-US)\)$';          IdBloquear = 'Mozilla.Firefox.ESR';     IdPtBr = 'Mozilla.Firefox.ESR.pt-BR' },
            @{ Nome = 'Thunderbird';     Regex = '^Mozilla Thunderbird\s+(?!ESR)(?:[\d.]+\s+)?\((?:x64|x86) (?:pt-BR|en-US)\)$';   IdBloquear = 'Mozilla.Thunderbird';     IdPtBr = 'Mozilla.Thunderbird.pt-BR' }
        )

        $instalados = New-Object 'System.Collections.Generic.List[string]'
        try {
            foreach ($uninstallRoot in @(
                'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
            )) {
                foreach ($uninstallEntry in @(Get-ItemProperty -Path $uninstallRoot -ErrorAction SilentlyContinue)) {
                    if ($uninstallEntry.PSObject.Properties['DisplayName']) { $instalados.Add([string]$uninstallEntry.DisplayName) }
                }
            }
        }
        catch { }

        foreach ($programa in $idiomaProgramas) {
            if (-not (@($instalados | Where-Object { $_ -match $programa.Regex }).Count -gt 0)) { continue }

            Write-Host "- $($programa.Nome) detectado; mantendo/definindo o idioma pt-BR..."
            $idiomaPinOutput = @(& $wingetExe pin add --id $programa.IdBloquear --exact --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { [string]$_ })
            $idiomaPinExitCode = $LASTEXITCODE
            $idiomaPinText = $idiomaPinOutput -join "`n"
            $idiomaPinJaExiste = $idiomaPinText -match '(?i)(already\s+(?:has\s+)?(?:a\s+)?pin|already\s+pinned|pin\s+already\s+exists|pin\s+exists|marcador[^\r\n]{0,90}j[aá]\s+existe|j[aá]\s+existe[^\r\n]{0,90}marcador|pino[^\r\n]{0,90}j[aá]\s+existe)'
            if (-not (($idiomaPinExitCode -eq 0) -or $idiomaPinJaExiste)) {
                Write-Host "- FALHA ao proteger o idioma ($($programa.Nome)); upgrade administrativo nao executado." -ForegroundColor Yellow
                return [PSCustomObject]@{
                    MensagemTecnica = "Nao foi possivel estabelecer ou reconhecer o pin de idioma ($($programa.IdBloquear)) no contexto administrativo. Codigo=$idiomaPinExitCode. $idiomaPinText"
                    ExitCode        = 1
                }
            }
            # Atualiza pelo pacote em portugues. Sem versao nova, o Winget apenas informa e segue.
            try {
                $idiomaProcess = Start-Process `
                    -FilePath $wingetExe `
                    -ArgumentList @(
                        "install",
                        "--id",
                        $programa.IdPtBr,
                        "--exact",
                        "--source",
                        "winget",
                        "--silent",
                        "--disable-interactivity",
                        "--accept-package-agreements",
                        "--accept-source-agreements"
                    ) `
                    -NoNewWindow `
                    -Wait `
                    -PassThru
            }
            catch { }
        }

        # ============================================================
        # 6. UPGRADE
        # ============================================================

        Write-Host ""
        Write-Host "- Atualizando aplicativos via Winget..."


        $process = Start-Process `
            -FilePath $wingetExe `
            -ArgumentList @(
                "upgrade",
                "--all",
                "--source",
                "winget",
                "--silent",
                "--disable-interactivity",
                "--accept-package-agreements",
                "--accept-source-agreements"
            ) `
            -NoNewWindow `
            -Wait `
            -PassThru

        Write-Host ""



        # ============================================================
        # 7. ATUALIZACOES NO CONTEXTO DO USUARIO INTERATIVO
        # ============================================================
        $userStatus = 'Pendente'
        $userExitCode = 1
        $taskName = $null
        $taskCreated = $false
        $resultFile = $null

        # Execucao SYSTEM: nao iniciar WinGet na sessao interativa do usuario.
        $executandoComoSystem = ([System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value -eq 'S-1-5-18')
        if ($AtualizarUsuario -and -not $executandoComoSystem) {
        try {
            $consoleUser = (Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).UserName
            if ([string]::IsNullOrWhiteSpace($consoleUser)) {
                $userStatus = 'Sem usuario interativo; atualizacao por usuario pendente'
            }
            else {
                $sid = ([System.Security.Principal.NTAccount]$consoleUser).Translate(
                    [System.Security.Principal.SecurityIdentifier]).Value
                $profileKey = Get-ItemProperty -Path "Registry::HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -ErrorAction Stop
                $profile = [Environment]::ExpandEnvironmentVariables($profileKey.ProfileImagePath)
                $userTemp = Join-Path $profile 'AppData\Local\Temp'
                if (-not (Test-Path -LiteralPath $userTemp -PathType Container)) {
                    throw 'Pasta temporaria do usuario indisponivel.'
                }

                $taskName = 'Guardian-WingetUser-' + [guid]::NewGuid().ToString('N')
                $resultFile = Join-Path $userTemp ($taskName + '.exitcode')
                $quotedResult = "'" + $resultFile.Replace("'", "''") + "'"
                # MS Store (inclui aplicativos MSIX/AppX por usuario) e pacotes
                # winget instalados no escopo do usuario. Sem elevacao de privilegios.
                $command = @'
$ErrorActionPreference = 'Stop'
$codes = @()
try {
    # Protecao independente na conta do usuario interativo.
    # Uma unica tentativa de "pin add"; nenhuma chamada a "pin list".
    $pinOutput = @(winget.exe pin add --id Microsoft.PowerShell --exact --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { [string]$_ })
    $pinExitCode = $LASTEXITCODE
    $pinText = $pinOutput -join "`n"
    $pinJaExiste = $pinText -match '(?i)(already\s+(?:has\s+)?(?:a\s+)?pin|already\s+pinned|pin\s+already\s+exists|pin\s+exists|marcador[^\r\n]{0,90}j[aá]\s+existe|j[aá]\s+existe[^\r\n]{0,90}marcador|pino[^\r\n]{0,90}j[aá]\s+existe)'
    $pinCriado = ($pinExitCode -eq 0)
    if (-not ($pinCriado -or $pinJaExiste)) {
        throw "Bloqueio do PowerShell 7 nao confirmado para o usuario interativo. Codigo=$pinExitCode. $pinText"
    }

    winget.exe upgrade --all --source msstore --silent --disable-interactivity --accept-package-agreements --accept-source-agreements
    $codes += [int]$LASTEXITCODE
    winget.exe upgrade --all --source winget --scope user --silent --disable-interactivity --accept-package-agreements --accept-source-agreements
    $codes += [int]$LASTEXITCODE
} catch { $codes += 1 }
$final = if (@($codes | Where-Object { $_ -ne 0 }).Count -gt 0) { 1 } else { 0 }
[System.IO.File]::WriteAllText(__RESULT__, [string]$final)
'@
                $command = $command.Replace('__RESULT__', $quotedResult)
                $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
                $pwsh = (Get-Process -Id $PID -ErrorAction Stop).Path
                $action = New-ScheduledTaskAction -Execute $pwsh -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand $encoded"
                $principal = New-ScheduledTaskPrincipal -UserId $consoleUser -LogonType Interactive -RunLevel Limited
                $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
                Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Settings $settings -ErrorAction Stop | Out-Null
                $taskCreated = $true
                Start-ScheduledTask -TaskName $taskName -ErrorAction Stop
                $deadline = (Get-Date).AddMinutes(5)
                while (-not (Test-Path -LiteralPath $resultFile) -and (Get-Date) -lt $deadline) {
                    Start-Sleep -Seconds 2
                    $state = (Get-ScheduledTask -TaskName $taskName -ErrorAction Stop).State
                    if ($state -notin @('Running', 'Queued', 'Ready')) { break }
                }
                if (Test-Path -LiteralPath $resultFile) {
                    $userExitCode = [int](Get-Content -LiteralPath $resultFile -Raw -ErrorAction Stop).Trim()
                    $userStatus = if ($userExitCode -eq 0) { 'OK' } else { 'Atualizacoes por usuario com falhas' }
                } else {
                    $userStatus = 'Sem resultado ou tempo limite atingido'
                }
            }
        }
        catch {
            $userStatus = "Falha: $_"
        }
        finally {
            if ($taskCreated) {
                Stop-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
                Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
            }
            if ($resultFile) { Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue }
        }

        } else {
            $userExitCode = 0
            $userStatus = 'Dispensado (RodaGuardian)'
        }

        # ============================================================
        # 7. RESULTADO
        # ============================================================

        if ($process.ExitCode -eq 0 -and $userExitCode -ne 0) {
            return [PSCustomObject]@{
                MensagemTecnica = "Winget administrativo OK; usuario: $userStatus"
                ExitCode        = 1
            }
        }

        switch ($process.ExitCode) {

            0 {


                return [PSCustomObject]@{
                    MensagemTecnica = "Winget administrativo e usuario finalizados com sucesso."
                    ExitCode        = 0
                }
            }

            default {


                return [PSCustomObject]@{
                    MensagemTecnica = "Winget administrativo terminou com erro. ExitCode=$($process.ExitCode). Usuario: $userStatus"
                    ExitCode        = $process.ExitCode
                }
            }
        }
    }
    catch {

        Show-Header `
            -Text "Falha ao executar atualização completa: $_" `
            -Color $Red


        throw
    }
}