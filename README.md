# Fabric Governance Toolkit

Kit aberto de governança para Power BI e Microsoft Fabric. Ele ajuda a responder perguntas que aparecem em qualquer capacidade compartilhada por muitos relatórios.

- Quem consumiu a capacidade no momento do pico?
- Quantos relatórios e workspaces existem, e como isso cresce ao longo do tempo?
- O que está parado há meses, e o que está parado mas continua sendo usado?
- Quais modelos são atualizados por fluxos do Power Automate, fora da agenda do Power BI?

**Site do projeto, com demonstração interativa:** https://reverthon.github.io/fabric-governance-toolkit/

> Todos os dados de exemplo deste repositório e do site são fictícios.

[English version below](#english)

---

## Módulos

| Módulo | Tipo | O que responde |
|---|---|---|
| [`notebooks/inventario_diario.ipynb`](notebooks/inventario_diario.ipynb) | Notebook PySpark (Fabric) | Quantos relatórios e workspaces existem na capacidade, dia após dia |
| [`notebooks/itens_obsoletos.ipynb`](notebooks/itens_obsoletos.ipynb) | Notebook PySpark (Fabric) | Relatórios sem modificação há 90 ou 180 dias, com o responsável pelo modelo |
| [`powershell/baixo_uso.ps1`](powershell/baixo_uso.ps1) | PowerShell | Relatórios com poucos acessos e o modelo que continua atualizando por trás deles |
| [`powershell/refresh_ocultos.ps1`](powershell/refresh_ocultos.ps1) | PowerShell | Fluxos do Power Automate que disparam refresh de modelos |
| [`diagnostico/diagnostico_cu.py`](diagnostico/diagnostico_cu.py) | Python | O minuto e o item que explicam um pico, a partir da exportação do Capacity Metrics |

## Como funciona

```
APIs de administração  →  Coleta (notebooks e PowerShell)  →  Histórico (Delta Lake)  →  Painel Power BI
```

As APIs do Power BI e do Fabric mostram só o estado de hoje. Por isso os notebooks rodam todo dia, gravam uma linha por data com merge (rodar duas vezes no mesmo dia não duplica nada) e o painel lê apenas o histórico.

## Requisitos

- Conta com papel de **administrador do Fabric**. As APIs de administração e o log de atividades exigem isso.
- Um workspace com **lakehouse** para os notebooks.
- **PowerShell** com os módulos `MicrosoftPowerBIMgmt` e `ImportExcel`. Os scripts instalam os dois se faltarem.
- Para `refresh_ocultos.ps1`, acesso de administrador ao **Power Platform** e o módulo `Microsoft.PowerApps.Administration.PowerShell`.
- Para o diagnóstico, **Python 3.10+** com as dependências de `diagnostico/requirements.txt`.

## Primeiros passos

1. Clone o repositório e copie `config.example.json` para `config.json`. Preencha o ID da sua capacidade. O arquivo `config.json` está no `.gitignore` e nunca vai para o repositório.
2. Importe os notebooks no workspace, ligue ao lakehouse, preencha a célula de parâmetros e agende a execução diária.
3. Rode os scripts PowerShell quando precisar de um levantamento pontual. Cada um gera uma planilha com data e hora no nome, na pasta `saida/`.
4. Para testar o diagnóstico sem dados reais:

```bash
cd diagnostico
pip install -r requirements.txt
python exemplo/gerar_export_sintetico.py
python diagnostico_cu.py exemplo/export_sintetico.csv
```

O resultado do exemplo está em [`diagnostico/exemplo/relatorio_exemplo.md`](diagnostico/exemplo/relatorio_exemplo.md).

## O que as APIs não contam na documentação

Comportamentos que mudam o resultado de qualquer levantamento. O kit já trata todos eles.

- **Relatórios paginados ficam fora do filtro mais óbvio.** `admin/items?type=Report` não traz relatórios paginados, e o tipo `PaginatedReport` não é aceito nesse filtro. Eles aparecem em `admin/reports`, pelo campo `reportType`.
- **A rota de administrador do Power Automate não mostra os IDs.** A visão de administrador traz só um resumo das ações, sem workspace e modelo. A rota comum (`providers/Microsoft.ProcessSimple`) devolve a definição completa.
- **Nenhuma API guarda o passado.** Série histórica só existe se alguém gravar desde o primeiro dia.
- **Uma API que falha parece um ambiente que encolheu.** Se um erro vira lista vazia, o histórico registra uma queda falsa. Os notebooks param sem gravar quando a resposta vem incompleta ou quando o total cai mais que o limite configurado.
- **O log de atividades tem memória curta.** Responde um dia por chamada e guarda cerca de 30 dias.
- **Relatórios sem data parecem parados há 2 mil anos.** A API devolve `0001-01-01` quando não há data real de modificação. Sem tratamento, esses relatórios inflam a contagem de obsoletos. O kit descarta essas datas.
- **Parado não quer dizer esquecido.** A data de modificação mede edição, não uso. Antes de desligar qualquer relatório, cruze com o log de acessos.

## Estrutura

```
fabric-governance-toolkit/
├── docs/                 site do projeto (GitHub Pages)
├── notebooks/            inventário diário e itens obsoletos (Fabric)
├── powershell/           baixo uso e refreshes fora da agenda
├── diagnostico/          diagnóstico de pico e dados de exemplo
├── config.example.json   modelo de configuração
└── LICENSE               MIT
```

## Autor

**Reverthon Santos** · [LinkedIn](https://www.linkedin.com/in/reverthon-da-silva-correia-santos-0a7988a8/)

## Licença

[MIT](LICENSE). Use, adapte e compartilhe, mantendo o aviso de copyright.

---

<a id="english"></a>

## English

**Fabric Governance Toolkit** is an open governance kit for Power BI and Microsoft Fabric. It helps answer questions that show up in any capacity shared by many reports: who consumed the capacity during a peak, how the number of reports and workspaces grows over time, what has not been modified in months (and what is idle but still used), and which semantic models are refreshed by Power Automate flows outside the Power BI schedule.

**Project site with an interactive demo:** https://reverthon.github.io/fabric-governance-toolkit/ (in Portuguese)

### Modules

| Module | Type | Purpose |
|---|---|---|
| `notebooks/inventario_diario.ipynb` | Fabric PySpark notebook | Daily count of reports and workspaces in a capacity, stored in Delta |
| `notebooks/itens_obsoletos.ipynb` | Fabric PySpark notebook | Reports not modified for 90 or 180 days, with the model owner |
| `powershell/baixo_uso.ps1` | PowerShell | Low-usage reports and the refresh schedule of their models |
| `powershell/refresh_ocultos.ps1` | PowerShell | Power Automate flows that trigger dataset refreshes |
| `diagnostico/diagnostico_cu.py` | Python | Finds the critical minute and the item behind a capacity peak |

### Getting started

1. Copy `config.example.json` to `config.json` and set your capacity ID (the file is git-ignored).
2. Import the notebooks into a Fabric workspace, attach a lakehouse, fill in the parameters cell and schedule a daily run.
3. Run the PowerShell scripts for on-demand surveys. Each one writes a timestamped spreadsheet to `saida/`.
4. Try the peak diagnosis with synthetic data: `python diagnostico/exemplo/gerar_export_sintetico.py` and then `python diagnostico/diagnostico_cu.py diagnostico/exemplo/export_sintetico.csv`.

### Requirements

Fabric administrator role, a lakehouse for the notebooks, PowerShell with `MicrosoftPowerBIMgmt` and `ImportExcel`, Power Platform admin access for the flow scan, and Python 3.10+ for the diagnosis.

### API gotchas handled by the kit

- Paginated reports are not returned by `admin/items?type=Report`; use `admin/reports` and the `reportType` field.
- The Power Automate admin route returns only an action summary without workspace or dataset IDs; the regular `Microsoft.ProcessSimple` route returns the full definition.
- No API keeps history, so the kit records one row per day from the first run.
- A failing API call can look like a shrinking environment; the notebooks stop without writing when a response is incomplete or the total drops beyond a set threshold.
- The activity log returns one day per call and keeps about 30 days.
- Reports without a real modification date come back as `0001-01-01`; the kit discards them instead of counting them as obsolete.
- Not modified does not mean not used; always cross-check with the activity log before retiring a report.

All sample data in this repository is synthetic. Licensed under [MIT](LICENSE).
