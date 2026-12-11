"""
Diagnóstico de pico de consumo de capacidade (Power BI / Fabric).

Lê o export de operações do Capacity Metrics e responde, em ordem:
1. Qual foi o minuto mais crítico da janela exportada.
2. Quais itens e usuários consumiram mais nesse minuto, e quanto isso representa.
3. Qual a taxa de falha das operações desses itens.
4. Quem mais consumiu no período inteiro.

O resultado sai no terminal e num relatório em Markdown, pronto para colar num e-mail
ou anexar a um chamado. Para cruzar com a causa técnica, rode o Best Practice Analyzer
(Tabular Editor) no modelo que aparecer em primeiro lugar.

Uso
    python diagnostico_cu.py exemplo/export_sintetico.csv
    python diagnostico_cu.py meu_export.xlsx --top 10 --saida relatorio_diagnostico.md
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import pandas as pd

COLUNAS = {
    "item": "Item name",
    "tipo": "Item kind",
    "workspace": "Workspace",
    "operacao": "Operation",
    "inicio": "Start",
    "status": "Status",
    "usuario": "User",
    "cu": "Total CU (s)",
    "duracao": "Duration (s)",
}


def ler_export(caminho: Path) -> pd.DataFrame:
    if caminho.suffix.lower() in (".xlsx", ".xls"):
        df = pd.read_excel(caminho)
    else:
        df = pd.read_csv(caminho)
    faltando = [c for c in (COLUNAS["item"], COLUNAS["inicio"], COLUNAS["cu"]) if c not in df.columns]
    if faltando:
        sys.exit(f"Colunas obrigatórias ausentes no export: {', '.join(faltando)}")
    df[COLUNAS["inicio"]] = pd.to_datetime(df[COLUNAS["inicio"]])
    df["Minuto"] = df[COLUNAS["inicio"]].dt.floor("min")
    return df


def ranking(df: pd.DataFrame, coluna: str, top: int) -> pd.DataFrame:
    total = df[COLUNAS["cu"]].sum()
    grupo = df.groupby(coluna)
    r = pd.DataFrame({
        "CU (s)": grupo[COLUNAS["cu"]].sum(),
        "Operações": grupo.size(),
    })
    if COLUNAS["status"] in df.columns:
        r["Falhas %"] = grupo[COLUNAS["status"]].apply(lambda s: (s == "Failure").mean() * 100)
    r["% do total"] = r["CU (s)"] / total * 100 if total else 0
    return r.sort_values("CU (s)", ascending=False).head(top)


def num(valor: float, casas: int = 0) -> str:
    """Número no padrão brasileiro: ponto no milhar e vírgula no decimal."""
    return f"{valor:,.{casas}f}".replace(",", "X").replace(".", ",").replace("X", ".")


def formatar(df: pd.DataFrame) -> str:
    fmt = df.copy()
    for c in fmt.columns:
        if fmt[c].dtype.kind == "f":
            fmt[c] = fmt[c].map(lambda v: num(v, 1))
    return fmt.to_markdown()


def diagnosticar(df: pd.DataFrame, top: int) -> str:
    cu = COLUNAS["cu"]
    inicio, fim = df[COLUNAS["inicio"]].min(), df[COLUNAS["inicio"]].max()
    por_minuto = df.groupby("Minuto")[cu].sum().sort_values(ascending=False)
    pico = por_minuto.index[0]
    janela = df[df["Minuto"] == pico]

    itens_pico = ranking(janela, COLUNAS["item"], top)
    principal = itens_pico.index[0]
    linhas = [
        "# Diagnóstico de pico de consumo",
        "",
        f"Janela analisada de {inicio:%d/%m/%Y %H:%M} a {fim:%d/%m/%Y %H:%M}, com {num(len(df))} operações.",
        "",
        "## 1. Momento mais crítico",
        "",
        f"O minuto de maior consumo foi **{pico:%d/%m %H:%M}**, com {num(por_minuto.iloc[0])} segundos de CU.",
        "",
        "Os cinco minutos mais pesados da janela:",
        "",
        formatar(por_minuto.head(5).rename("CU (s)").to_frame()),
        "",
        "## 2. Itens que mais consumiram nesse minuto",
        "",
        formatar(itens_pico),
        "",
        f"O item principal é **{principal}**, com {num(itens_pico.loc[principal, '% do total'], 1)}% do consumo do minuto.",
    ]
    if "Falhas %" in itens_pico.columns and itens_pico.loc[principal, "Falhas %"] > 0:
        linhas.append(
            f"{itens_pico.loc[principal, 'Falhas %']:.0f}% das operações dele falharam nesse minuto, "
            "o que costuma indicar consultas pesadas demais para o modelo."
        )
    if COLUNAS["usuario"] in df.columns:
        linhas += ["", "## 3. Usuários no minuto crítico", "", formatar(ranking(janela, COLUNAS["usuario"], top))]
    linhas += [
        "",
        "## 4. Maiores consumidores do período inteiro",
        "",
        formatar(ranking(df, COLUNAS["item"], top)),
        "",
        "## Próximo passo",
        "",
        f"Rode o Best Practice Analyzer no modelo de **{principal}** e priorize as regras de severidade alta. "
        "Ligue cada achado ao sintoma observado aqui (falhas de consulta, refresh longo) antes de recomendar ajustes ao dono do modelo.",
    ]
    return "\n".join(linhas)


def main() -> None:
    p = argparse.ArgumentParser(description="Diagnóstico de pico a partir da exportação do Capacity Metrics.")
    p.add_argument("export", type=Path, help="Arquivo .xlsx ou .csv exportado do Capacity Metrics")
    p.add_argument("--top", type=int, default=5, help="Quantidade de itens nos rankings (padrão 5)")
    p.add_argument("--saida", type=Path, default=Path("relatorio_diagnostico.md"), help="Arquivo Markdown de saída")
    args = p.parse_args()

    relatorio = diagnosticar(ler_export(args.export), args.top)
    args.saida.write_text(relatorio, encoding="utf-8")
    print(relatorio)
    print(f"\nRelatório salvo em {args.saida}")


if __name__ == "__main__":
    main()
