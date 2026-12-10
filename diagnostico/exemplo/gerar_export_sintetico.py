"""
Gera um export fictício no formato do Capacity Metrics, para testar o diagnóstico
sem usar dados reais. Todos os nomes, usuários e números são inventados.

Uso
    python gerar_export_sintetico.py
"""
from datetime import datetime, timedelta
from pathlib import Path
import random

import pandas as pd

random.seed(42)

ITENS = [
    ("Vendas", "SemanticModel", "modelo_vendas_regional"),
    ("Financeiro", "Report", "rel_financeiro"),
    ("Suprimentos", "SemanticModel", "modelo_estoque_diario"),
    ("Atendimento", "SemanticModel", "modelo_atendimento_sla"),
    ("Operações", "Report", "rel_operacoes_campo"),
    ("Pessoas", "SemanticModel", "modelo_rh_headcount"),
]
USUARIOS = [f"usuario{n:02d}@exemplo.com" for n in range(1, 13)]
DIA = datetime(2026, 1, 15)

linhas = []
for minuto in range(9 * 60, 18 * 60):
    inicio_min = DIA + timedelta(minutes=minuto)
    pico = 14 * 60 <= minuto < 14 * 60 + 20
    for _ in range(random.randint(4, 9) + (14 if pico else 0)):
        ws, tipo, nome = random.choice(ITENS)
        if pico and random.random() < 0.6:
            ws, tipo, nome = ITENS[0]
        consulta = tipo == "Report" or random.random() < 0.8
        cu = random.uniform(2, 40) * (6 if pico and nome == "modelo_vendas_regional" else 1)
        dur = cu / random.uniform(4, 10)
        falha = pico and nome == "modelo_vendas_regional" and random.random() < 0.35
        inicio = inicio_min + timedelta(seconds=random.randint(0, 59))
        linhas.append({
            "Workspace": ws,
            "Item kind": tipo,
            "Item name": nome,
            "Operation": "Query" if consulta else "Dataset On-Demand Refresh",
            "Start": inicio,
            "End": inicio + timedelta(seconds=dur),
            "Status": "Failure" if falha else "Success",
            "User": random.choice(USUARIOS[:4] if pico else USUARIOS),
            "Duration (s)": round(dur, 2),
            "Total CU (s)": round(cu, 2),
            "Timepoint CU (s)": round(cu / 30, 3),
            "Throttling (s)": 0,
            "% of Base capacity": round(cu / 30 / 128 * 100, 3),
            "Billing type": "Billable",
        })

destino = Path(__file__).with_name("export_sintetico.csv")
pd.DataFrame(linhas).sort_values("Start").to_csv(destino, index=False)
print(f"{len(linhas)} operações fictícias gravadas em {destino}")
