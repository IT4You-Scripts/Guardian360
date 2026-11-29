function Remove-OldUpdateFiles {
    [CmdletBinding()]
    param()

    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        Write-Host "Iniciando limpeza profunda da pasta de componentes WinSxS..." -ForegroundColor Cyan
        Write-Host ""

        if (Get-Command "Dism" -ErrorAction SilentlyContinue) {
            # Reinicio pendente (servicing / Windows Update / pending.xml) impede o StartComponentCleanup.
            # Nao e erro: adia, sem alterar nada, e a proxima execucao apos o reinicio conclui.
            $motivosPendencia = @()
            try {
                if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $motivosPendencia += 'reinicialização pendente (servicing)' }
                if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $motivosPendencia += 'reinicialização pendente (Windows Update)' }
                if (Test-Path -LiteralPath (Join-Path $env:windir 'WinSxS\pending.xml')) { $motivosPendencia += 'pending.xml presente' }
            } catch { }
            if ($motivosPendencia.Count -gt 0) {
                return ("Limpeza de componentes adiada (nada foi alterado): " + ($motivosPendencia -join '; ') + ".")
            }

            Write-Host "Isso pode levar alguns minutos. Por favor, aguarde..." -ForegroundColor Yellow
            Write-Host ""

            Dism /Online /Cleanup-Image /StartComponentCleanup /ResetBase /NoRestart
            $dismExit = $LASTEXITCODE

            # 0 = sucesso; 3010 = sucesso com reinicializacao necessaria.
            if ($dismExit -ne 0 -and $dismExit -ne 3010) {
                throw "DISM terminou com código $dismExit."
            }

            Write-Host "Limpeza de componentes do Windows concluída com Sucesso!" -ForegroundColor Green
            Write-Host ""

            return "StartComponentCleanup executado com sucesso via DISM."
        }
        else {
            $msg = "DISM não está disponível no sistema."
            Write-Host "ERRO: $msg" -ForegroundColor Red
            throw $msg
        }
    }
    catch {
        Write-Host "ERRO: Falha crítica na limpeza de componentes: $_" -ForegroundColor Red
        throw $_
    }
}
