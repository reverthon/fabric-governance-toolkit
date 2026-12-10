# Diagnóstico de pico de consumo

Janela analisada de 15/01/2026 09:00 a 15/01/2026 17:59, com 3.941 operações.

## 1. Momento mais crítico

O minuto de maior consumo foi **15/01 14:01**, com 2.232 segundos de CU.

Os cinco minutos mais pesados da janela:

| Minuto              | CU (s)   |
|:--------------------|:---------|
| 2026-01-15 14:01:00 | 2.232,2  |
| 2026-01-15 14:09:00 | 2.133,1  |
| 2026-01-15 14:02:00 | 2.104,5  |
| 2026-01-15 14:03:00 | 2.033,4  |
| 2026-01-15 14:19:00 | 2.020,8  |

## 2. Itens que mais consumiram nesse minuto

| Item name              | CU (s)   |   Operações | Falhas %   | % do total   |
|:-----------------------|:---------|------------:|:-----------|:-------------|
| modelo_vendas_regional | 2.106,2  |          15 | 20,0       | 94,4         |
| rel_operacoes_campo    | 55,1     |           2 | 0,0        | 2,5          |
| modelo_atendimento_sla | 30,4     |           1 | 0,0        | 1,4          |
| rel_financeiro         | 24,5     |           1 | 0,0        | 1,1          |
| modelo_rh_headcount    | 12,3     |           1 | 0,0        | 0,5          |

O item principal é **modelo_vendas_regional**, com 94,4% do consumo do minuto.
20% das operações dele falharam nesse minuto, o que costuma indicar consultas pesadas demais para o modelo.

## 3. Usuários no minuto crítico

| User                  | CU (s)   |   Operações | Falhas %   | % do total   |
|:----------------------|:---------|------------:|:-----------|:-------------|
| usuario04@exemplo.com | 926,0    |           7 | 42,9       | 41,5         |
| usuario01@exemplo.com | 514,3    |           4 | 0,0        | 23,0         |
| usuario03@exemplo.com | 397,0    |           7 | 0,0        | 17,8         |
| usuario02@exemplo.com | 394,9    |           3 | 0,0        | 17,7         |

## 4. Maiores consumidores do período inteiro

| Item name              | CU (s)   |   Operações | Falhas %   | % do total   |
|:-----------------------|:---------|------------:|:-----------|:-------------|
| modelo_vendas_regional | 43.667,7 |         877 | 10,4       | 40,5         |
| rel_financeiro         | 13.414,7 |         638 | 0,0        | 12,5         |
| rel_operacoes_campo    | 13.265,2 |         645 | 0,0        | 12,3         |
| modelo_atendimento_sla | 12.896,6 |         602 | 0,0        | 12,0         |
| modelo_rh_headcount    | 12.713,1 |         605 | 0,0        | 11,8         |

## Próximo passo

Rode o Best Practice Analyzer no modelo de **modelo_vendas_regional** e priorize as regras de severidade alta. Ligue cada achado ao sintoma observado aqui (falhas de consulta, refresh longo) antes de recomendar ajustes ao dono do modelo.