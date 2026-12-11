<#
.SYNOPSIS
  Encontra fluxos do Power Automate que disparam refresh de modelos do Power BI.

.DESCRIPTION
  Percorre os fluxos ligados de todos os ambientes e lê a definição completa de cada um.
  Se a definição chamar a ação RefreshDataset ou a rota /refreshes da API do Power BI,
  o fluxo entra na planilha com gatilho, frequência, workspace, modelo e links.

  Por que a rota comum e não a de administrador
  A visão de administrador (scopes/admin e Get-AdminFlow -FlowName) devolve só um resumo das
  ações, sem os IDs de workspace e modelo, e esse resumo costuma vir vazio. A rota comum
  (providers/Microsoft.ProcessSimple) traz a definição inteira, com os IDs.

  Requisitos
  - Módulos Microsoft.PowerApps.Administration.PowerShell e ImportExcel.
  - Conta com acesso de administrador ao Power Platform.

.EXAMPLE
  .\refresh_ocultos.ps1
  .\refresh_ocultos.ps1 -Ambiente 'Default-00000000-0000-0000-0000-000000000000'
#>
param(
    [string]$Ambiente,
    [string]$Saida = (Join-Path $PSScriptRoot '..\saida')
)

$ErrorActionPreference = 'Stop'

foreach ($m in 'Microsoft.PowerApps.Administration.PowerShell', 'ImportExcel') {
    if (-not (Get-Module -ListAvailable -Name $m)) {
        Install-Module $m -Scope CurrentUser -Force -AllowClobber
    }
}
Import-Module Microsoft.PowerApps.Administration.PowerShell, ImportExcel
Add-PowerAppsAccount | Out-Null

Write-Host 'Listando fluxos ...'
$fluxos = if ($Ambiente) { Get-AdminFlow -EnvironmentName $Ambiente } else { Get-AdminFlow }
$alvo = @($fluxos | Where-Object { $_.Enabled })
Write-Host "Fluxos ligados a verificar: $($alvo.Count)"

$audiencia = 'https://service.flow.microsoft.com/'
$token = Get-JwtToken -Audience $audiencia
$achados = New-Object System.Collections.Generic.List[object]
$falhas  = New-Object System.Collections.Generic.List[object]
$i = 0; $ini = Get-Date

function Get-Ids([string]$texto, [string]$campo) {
    ([regex]::Matches($texto, "(?i)`"$campo`"\s*:\s*`"([^`"]+)`"") | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique) -join ', '
}

foreach ($fl in $alvo) {
    $i++
    # O token expira durante varreduras longas
    if ($i % 400 -eq 0) { $token = Get-JwtToken -Audience $audiencia }
    if ($i % 100 -eq 0) {
        Write-Host "$i / $($alvo.Count) | encontrados: $($achados.Count) | falhas: $($falhas.Count) | $([int]((Get-Date) - $ini).TotalMinutes) min"
    }
    try {
        $url = "https://api.flow.microsoft.com/providers/Microsoft.ProcessSimple/environments/$($fl.EnvironmentName)/flows/$($fl.FlowName)?api-version=2016-11-01"
        $raw = (Invoke-WebRequest -Uri $url -Headers @{ Authorization = "Bearer $token" } -UseBasicParsing).Content
        if ($raw -notmatch 'RefreshDataset|/refreshes') { continue }

        $ws = Get-Ids $raw 'groupid'
        $ds = Get-Ids $raw 'datasetid'
        if (-not $ds) {
            # Chamada HTTP direta para a API do Power BI
            $m = [regex]::Match($raw, '(?i)groups/([0-9a-f-]{36})/datasets/([0-9a-f-]{36})/refreshes')
            if ($m.Success) { $ws = $m.Groups[1].Value; $ds = $m.Groups[2].Value }
        }

        $gatilho = ''
        try {
            $def = ($raw | ConvertFrom-Json).properties.definition
            $gatilho = ($def.triggers.PSObject.Properties | ForEach-Object {
                $t = $_.Value
                if ($t.type -eq 'Recurrence') { "Agendado ($($t.recurrence.frequency) a cada $($t.recurrence.interval))" } else { "$($t.type)" }
            }) -join '; '
        } catch { }

        $w1 = ($ws -split ', ')[0]; $d1 = ($ds -split ', ')[0]
        $achados.Add([pscustomobject]@{
            Fluxo        = $fl.DisplayName
            Ambiente     = $fl.EnvironmentName
            CriadoPor_Id = $fl.CreatedBy.userId
            CriadoEm     = $fl.CreatedTime
            Gatilho      = $gatilho
            WorkspaceId  = $ws
            DatasetId    = $ds
            LinkFluxo    = "https://make.powerautomate.com/environments/$($fl.EnvironmentName)/flows/$($fl.FlowName)"
            LinkModelo   = if ($w1 -match '^[0-9a-f-]{36}$' -and $d1 -match '^[0-9a-f-]{36}$') { "https://app.powerbi.com/groups/$w1/datasets/$d1/details" } else { '' }
            FlowName     = $fl.FlowName
        })
    } catch {
        $falhas.Add([pscustomobject]@{
            Fluxo = $fl.DisplayName; Ambiente = $fl.EnvironmentName; FlowName = $fl.FlowName
            CriadoPor_Id = $fl.CreatedBy.userId; Erro = $_.Exception.Message
        })
    }
}

New-Item -ItemType Directory -Force -Path $Saida | Out-Null
$Saida = (Resolve-Path $Saida).Path
$carimbo = Get-Date -Format 'yyyyMMdd_HHmm'
$arquivo = Join-Path $Saida "Fluxos_refresh_$carimbo.xlsx"
$achados | Export-Excel -Path $arquivo -AutoSize -FreezeTopRow -TableName Fluxos -WorksheetName Fluxos
if ($falhas.Count) {
    $falhas | Export-Excel -Path $arquivo -AutoSize -FreezeTopRow -TableName Falhas -WorksheetName Falhas_leitura
}

$frequentes = @($achados | Where-Object { $_.Gatilho -match 'Minute' }).Count
Write-Host ''
Write-Host "Concluído. Fluxos que disparam refresh: $($achados.Count) | Rodando em minutos: $frequentes | Falhas de leitura: $($falhas.Count)"
Write-Host "Arquivo: $arquivo"
