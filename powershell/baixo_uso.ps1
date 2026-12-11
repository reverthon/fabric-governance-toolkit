<#
.SYNOPSIS
  Relatórios de uma capacidade com poucos acessos, e o modelo que continua atualizando por trás deles.

.DESCRIPTION
  Percorre todos os workspaces ativos da capacidade e traz só os relatórios com até -MaxAcessos
  acessos (padrão 3) nos últimos -Dias dias (padrão 30). Para cada um, mostra a agenda de refresh
  do modelo semântico e se ele é atualizado via API (Power Automate, por exemplo).

  Fontes
  - Workspaces: admin/groups, filtrados pela capacidade e pelo estado Active.
  - Relatórios: admin/reports, que traz relatórios Power BI e paginados.
  - Acessos: log de atividades (ViewReport), lido um dia por vez. Ele guarda cerca de 30 dias.
  - Agendas: admin/capacities/{id}/refreshables e, quando faltar, as rotas de cada modelo.

  Requisitos
  - Módulos MicrosoftPowerBIMgmt e ImportExcel (instalados automaticamente se faltarem).
  - Conta com papel de administrador do Fabric.

.EXAMPLE
  .\baixo_uso.ps1
  .\baixo_uso.ps1 -MaxAcessos 5 -Dias 30
  .\baixo_uso.ps1 -CapacityId '00000000-0000-0000-0000-000000000000'
#>
param(
    [string]$CapacityId,
    [int]$Dias,
    [int]$MaxAcessos,
    [string]$Saida = (Join-Path $PSScriptRoot '..\saida')
)

$ErrorActionPreference = 'Stop'
$inicio = Get-Date

# ---------- Configuração ----------
$arqConfig = Join-Path $PSScriptRoot '..\config.json'
$config = if (Test-Path $arqConfig) { Get-Content $arqConfig -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
if (-not $CapacityId) { $CapacityId = $config.capacityId }
if (-not $Dias)       { $Dias       = if ($config.diasLogAtividades)  { $config.diasLogAtividades }  else { 30 } }
if (-not $MaxAcessos) { $MaxAcessos = if ($config.maxAcessosBaixoUso) { $config.maxAcessosBaixoUso } else { 3 } }
if (-not $CapacityId -or $CapacityId -match '^0{8}-') {
    throw 'Informe o ID da capacidade em config.json ou no parâmetro -CapacityId.'
}

# ---------- Módulos e login ----------
foreach ($m in 'MicrosoftPowerBIMgmt', 'ImportExcel') {
    if (-not (Get-Module -ListAvailable -Name $m)) {
        Install-Module $m -Scope CurrentUser -Force -AllowClobber
    }
}
Import-Module MicrosoftPowerBIMgmt, ImportExcel
try { Get-PowerBIAccessToken | Out-Null } catch { Connect-PowerBIServiceAccount | Out-Null }

function Invoke-PBI([string]$Url) {
    (Invoke-PowerBIRestMethod -Url $Url -Method Get) | ConvertFrom-Json
}

function ConvertTo-Local($valor) {
    if (-not $valor) { return $null }
    ([datetimeoffset]$valor).ToLocalTime().DateTime
}

# Paginação por $top e $skip das APIs admin
function Get-Paginado([string]$UrlBase, [int]$Top = 5000) {
    $lista = New-Object System.Collections.Generic.List[object]
    $skip = 0
    do {
        $sep  = if ($UrlBase -match '\?') { '&' } else { '?' }
        $lote = @((Invoke-PBI "$UrlBase$sep`$top=$Top&`$skip=$skip").value)
        foreach ($x in $lote) { if ($x) { $lista.Add($x) } }
        $skip += $Top
    } while ($lote.Count -eq $Top)
    return $lista
}

# ---------- 1. Workspaces da capacidade ----------
Write-Host 'Lendo workspaces ...'
$grupos = Get-Paginado "admin/groups?`$expand=datasets&`$filter=type eq 'Workspace'"

$wsCapacidade = @{}   # workspaceId -> nome
$dsWorkspace  = @{}   # datasetId -> workspaceId (o modelo pode estar em outro workspace)
$dsNome       = @{}   # datasetId -> nome do modelo
foreach ($g in $grupos) {
    $gid = $g.id.ToLower()
    foreach ($ds in $g.datasets) {
        $dsWorkspace[$ds.id.ToLower()] = $gid
        $dsNome[$ds.id.ToLower()] = $ds.name
    }
    if ($g.capacityId -and $g.capacityId -eq $CapacityId -and $g.state -eq 'Active') {
        $wsCapacidade[$gid] = $g.name
    }
}
if ($wsCapacidade.Count -eq 0) { throw "Nenhum workspace ativo na capacidade $CapacityId." }
Write-Host "Workspaces na capacidade: $($wsCapacidade.Count)"

# ---------- 2. Relatórios (Power BI e paginados) ----------
Write-Host 'Lendo relatórios ...'
$relatorios = @(Get-Paginado 'admin/reports' | Where-Object { $_.workspaceId -and $wsCapacidade.ContainsKey($_.workspaceId.ToLower()) })
if ($relatorios.Count -eq 0) { throw 'Nenhum relatório encontrado na capacidade. A API admin/reports pode ter falhado.' }
Write-Host "Relatórios na capacidade: $($relatorios.Count)"

# ---------- 3. Acessos no log de atividades ----------
# A API aceita no máximo um dia por chamada.
Write-Host "Lendo o log de atividades dos últimos $Dias dias. Pode levar alguns minutos ..."
$acessos = @{}
$hojeUtc = (Get-Date).ToUniversalTime().Date
$diasSemDados = @()

for ($d = 0; $d -lt $Dias; $d++) {
    $dia = $hojeUtc.AddDays(-$d)
    Write-Progress -Activity 'Log de atividades' -Status $dia.ToString('dd/MM/yyyy') -PercentComplete (($d + 1) / $Dias * 100)
    try {
        $json = Get-PowerBIActivityEvent -ActivityType ViewReport -ResultType JsonString `
            -StartDateTime $dia.ToString('yyyy-MM-ddT00:00:00.000') `
            -EndDateTime   $dia.ToString('yyyy-MM-ddT23:59:59.999')
        if (-not $json) { continue }
        foreach ($e in ($json | ConvertFrom-Json)) {
            if (-not $e.WorkspaceId -or -not $e.ReportId) { continue }
            if (-not $wsCapacidade.ContainsKey($e.WorkspaceId.ToLower())) { continue }
            $rid = $e.ReportId.ToLower()
            if (-not $acessos.ContainsKey($rid)) {
                $acessos[$rid] = @{ Qtd = 0; Usuarios = New-Object 'System.Collections.Generic.HashSet[string]'; Ultimo = $null }
            }
            $acessos[$rid].Qtd++
            [void]$acessos[$rid].Usuarios.Add([string]$e.UserId)
            $dt = ConvertTo-Local $e.CreationTime
            if (-not $acessos[$rid].Ultimo -or $dt -gt $acessos[$rid].Ultimo) { $acessos[$rid].Ultimo = $dt }
        }
    } catch {
        $diasSemDados += $dia.ToString('dd/MM/yyyy')
    }
}
Write-Progress -Activity 'Log de atividades' -Completed

# Trava: sem log, todos os relatórios apareceriam com zero acessos.
if ($diasSemDados.Count -ge ($Dias - 1)) { throw 'O log de atividades não respondeu. Confira se a conta é administradora do Fabric.' }
if ($diasSemDados) { Write-Warning "Dias sem dados no log (fora da retenção ou erro): $($diasSemDados -join ', ')" }

# ---------- 4. Filtra os de baixo uso ----------
$baixoUso = @($relatorios | Where-Object {
    $ac = $acessos[$_.id.ToLower()]
    $qtd = if ($ac) { $ac.Qtd } else { 0 }
    $qtd -le $MaxAcessos
})
Write-Host "Relatórios com até $MaxAcessos acessos: $($baixoUso.Count) de $($relatorios.Count)"

# ---------- 5. Atualização dos modelos ----------
Write-Host 'Lendo agendas de refresh ...'
$refreshables = @{}
try {
    foreach ($rf in (Get-Paginado "admin/capacities/$CapacityId/refreshables" 1000)) { $refreshables[$rf.id.ToLower()] = $rf }
} catch {
    Write-Warning 'Falha ao ler refreshables da capacidade. Vou consultar modelo a modelo onde a conta tiver acesso.'
}

function Format-Agenda($ag) {
    if (-not $ag -or -not ($ag.days -or $ag.times)) { return '' }
    "$($ag.days -join ', ') | $($ag.times -join ', ') ($($ag.localTimeZoneId))"
}

$cacheModelo = @{}
function Get-InfoAtualizacao([string]$wsId, [string]$dsId) {
    $chave = "$wsId/$dsId".ToLower()
    if ($cacheModelo.ContainsKey($chave)) { return $cacheModelo[$chave] }

    $info = [ordered]@{
        Modelo = $dsNome[$dsId.ToLower()]; AtualizacaoAutomatica = ''; Agenda = ''
        UltimaAtualizacao = $null; StatusUltima = ''; TipoUltima = ''; AtualizadoViaApi = ''; Obs = ''
    }

    $rf = $refreshables[$dsId.ToLower()]
    if ($rf) {
        if ($rf.name) { $info.Modelo = $rf.name }
        $info.AtualizacaoAutomatica = if ($rf.refreshSchedule -and $rf.refreshSchedule.enabled) { 'Sim' } else { 'Não' }
        $info.Agenda = Format-Agenda $rf.refreshSchedule
        if ($rf.lastRefresh) {
            $info.UltimaAtualizacao = ConvertTo-Local $rf.lastRefresh.startTime
            $info.StatusUltima      = $rf.lastRefresh.status
            $info.TipoUltima        = $rf.lastRefresh.refreshType
        }
    } else {
        # Fora dos refreshables: nunca atualizado, DirectQuery, conexão dinâmica ou sem acesso
        try {
            try {
                $ag = Invoke-PBI "groups/$wsId/datasets/$dsId/refreshSchedule"
                $info.AtualizacaoAutomatica = if ($ag.enabled) { 'Sim' } else { 'Não' }
                $info.Agenda = Format-Agenda $ag
            } catch {
                $dq = Invoke-PBI "groups/$wsId/datasets/$dsId/directQueryRefreshSchedule"
                $info.AtualizacaoAutomatica = 'DirectQuery'
                $info.Agenda = if ($dq.frequency) { "Cache a cada $($dq.frequency) min" } else { Format-Agenda $dq }
            }
        } catch {
            $info.AtualizacaoAutomatica = 'Não se aplica'
            $info.Obs = 'Sem agendamento (conexão dinâmica, modelo push ou sem acesso ao workspace)'
        }
    }

    # Histórico recente: precisa de acesso ao workspace do modelo
    try {
        $hist = @((Invoke-PBI "groups/$wsId/datasets/$dsId/refreshes?`$top=20").value)
        if ($hist.Count -gt 0) {
            $info.UltimaAtualizacao = ConvertTo-Local $hist[0].startTime
            $info.StatusUltima      = $hist[0].status
            $info.TipoUltima        = $hist[0].refreshType
            $info.AtualizadoViaApi  = if ($hist | Where-Object refreshType -eq 'ViaApi') { 'Sim' } else { 'Não' }
        }
    } catch {
        if ($info.TipoUltima -eq 'ViaApi') { $info.AtualizadoViaApi = 'Sim' }
        elseif ($info.TipoUltima) { $info.AtualizadoViaApi = 'Não verificado' }
        if (-not $info.Obs) { $info.Obs = 'Sem acesso ao histórico de atualização (só a última foi lida)' }
    }

    $cacheModelo[$chave] = $info
    return $info
}

# ---------- 6. Monta a tabela ----------
$i = 0
$resultado = foreach ($r in $baixoUso) {
    $i++
    Write-Progress -Activity 'Modelos' -Status "$i / $($baixoUso.Count)" -PercentComplete ($i / [math]::Max($baixoUso.Count, 1) * 100)
    $wsId   = $r.workspaceId.ToLower()
    $dsId   = $r.datasetId
    $dsWsId = if ($dsId -and $dsWorkspace[$dsId.ToLower()]) { $dsWorkspace[$dsId.ToLower()] } else { $wsId }
    $ac     = $acessos[$r.id.ToLower()]

    $at = if ($r.reportType -eq 'PaginatedReport' -or -not $dsId) {
        [ordered]@{ Modelo = ''; AtualizacaoAutomatica = 'Não se aplica'; Agenda = ''; UltimaAtualizacao = $null
                    StatusUltima = ''; TipoUltima = ''; AtualizadoViaApi = ''; Obs = 'Relatório paginado ou sem modelo vinculado' }
    } else { Get-InfoAtualizacao $dsWsId $dsId }

    [pscustomobject]@{
        Relatorio             = $r.name
        Workspace             = $wsCapacidade[$wsId]
        Tipo                  = if ($r.reportType) { $r.reportType } else { 'PowerBIReport' }
        CriadoEm              = ConvertTo-Local $r.createdDateTime
        CriadoPor             = $r.createdBy
        ModificadoEm          = ConvertTo-Local $r.modifiedDateTime
        "Acessos_${Dias}d"    = if ($ac) { $ac.Qtd } else { 0 }
        "Usuarios_${Dias}d"   = if ($ac) { $ac.Usuarios.Count } else { 0 }
        UltimoAcesso          = if ($ac) { $ac.Ultimo } else { $null }
        AtualizacaoAutomatica = $at.AtualizacaoAutomatica
        Agenda                = $at.Agenda
        UltimaAtualizacao     = $at.UltimaAtualizacao
        StatusUltima          = $at.StatusUltima
        TipoUltimaAtualizacao = $at.TipoUltima
        AtualizadoViaApi      = $at.AtualizadoViaApi
        Modelo                = $at.Modelo
        Observacao            = $at.Obs
        LinkRelatorio         = "https://app.powerbi.com/groups/$wsId/reports/$($r.id)"
        ReportId              = $r.id
        DatasetId             = $dsId
    }
}
Write-Progress -Activity 'Modelos' -Completed
$resultado = @($resultado | Sort-Object "Acessos_${Dias}d", Workspace, Relatorio)

# ---------- 7. Exporta ----------
New-Item -ItemType Directory -Force -Path $Saida | Out-Null
$Saida = (Resolve-Path $Saida).Path
$arquivo = Join-Path $Saida ('Relatorios_baixo_uso_{0}.xlsx' -f (Get-Date -Format 'yyyyMMdd_HHmm'))
$resultado | Export-Excel -Path $arquivo -AutoSize -FreezeTopRow -TableName Relatorios -WorksheetName Relatorios

$zero      = @($resultado | Where-Object { $_."Acessos_${Dias}d" -eq 0 }).Count
$comAgenda = @($resultado | Where-Object AtualizacaoAutomatica -eq 'Sim').Count
Write-Host ''
Write-Host "Concluído em $([int]((Get-Date) - $inicio).TotalMinutes) min."
Write-Host "Com até $MaxAcessos acessos: $($resultado.Count) | Com zero acessos: $zero | Ainda com refresh agendado: $comAgenda"
Write-Host "Arquivo: $arquivo"
Write-Host 'Atenção: relatórios criados há menos de 30 dias também entram na lista. Filtre pela coluna CriadoEm antes de propor desligamentos.'
