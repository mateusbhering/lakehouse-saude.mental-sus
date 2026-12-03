# Roteiro e arquitetura

![Arquitetura do lakehouse de saúde mental](arquitetura.png)

Pipeline medallion no Databricks com SIH, SIM e CNES de Minas Gerais. O DBC precisa
virar Parquet **antes** do Auto Loader. A Silver padroniza CID e município e deduplica
AIHs. A Gold entrega taxas, sazonalidade, cobertura de CAPS e o cruzamento
internação × rede. **MVP: só SIH, 12 meses.**

Legenda: `[x]` feito · `[~]` parcial · `[ ]` a fazer.

## Camadas

### Fontes (DATASUS, MG)

| Fonte | Arquivo | Periodicidade | Status |
|---|---|---|---|
| SIH · internações | `RDMGaamm` | mensal | `[~]` jan/2024 baixado |
| SIM · óbitos | `DOMGaaaa` | anual | `[ ]` semana 5 |
| CNES · CAPS | `STMG` + `HBMG` | mensal | `[ ]` semana 4 |

### Ingestão

- `[x]` Job Python + PySUS que baixa e entrega Parquet → `ingestion/download_sih.py`
- `[x]` Landing: Volume UC `saude_mental.landing.datasus` (no lugar do S3, ver README)
- ⚠️ Auto Loader não lê DBC: a conversão é o desafio da ingestão. Hoje o PySUS 2.x
  já serve Parquet; o DBC original fica como opção via `pyreaddbc`.

### Bronze

- `[ ]` Auto Loader, 1 tabela por fonte + arquivo de origem, data de ingestão e competência
- ⚠️ DATASUS republica arquivos: versionar a landing ou usar `allowOverwrites`

### Silver

- `[ ]` Padronização: CID em 3–4 caracteres + grupos F; município 6 → 7 dígitos
- `[ ]` 🔶 Deduplicação do SIH: 1 linha por `N_AIH` (AIH de continuação, `IDENT = 5`)
- `[ ]` Expectations (Lakeflow): `expect_or_drop` CID válido e município de MG;
  `expect` datas coerentes e dias ≥ 0
- `[ ]` Referências: municípios IBGE, população, CID-10

### Gold

- `[ ]` Taxa de internação por 100 mil hab, município de residência × mês
- `[ ]` Sazonalidade: índice mês ÷ média anual, STL
- `[ ]` Cobertura de CAPS por 100 mil hab, com peso por tipo de CAPS
- `[ ]` Internação × rede: cobertura de CAPS vs taxa; evasão (`MUNIC_RES ≠ MUNIC_MOV`)
- ⚠️ Municípios pequenos oscilam muito: mostrar por região de saúde ou suavizar

## Roteiro em 5 semanas

| Semana | Escopo | Status |
|---|---|---|
| 1 | Databricks + armazenamento + Unity Catalog. PySUS baixa 12 meses do RDMG para a landing | `[~]` UC e volume prontos; 1 de 12 meses baixado |
| 2 | Bronze com Auto Loader. Silver do SIH: CID, município, dedup, expectations | `[ ]` |
| 3 · **MVP** | Referências (municípios, população). Gold de taxa por município × mês + dashboard | `[ ]` |
| 4 | CNES e habilitações. Cobertura de CAPS e tabela internação × rede | `[ ]` |
| 5 | SIM, sazonalidade, mais anos e Workflow agendado para novas competências | `[ ]` |

### Próximo passo

Fechar a semana 1: `python ingestion/download_sih.py --ano 2024 --meses 1-12` e subir
os 12 arquivos para `/Volumes/saude_mental/landing/datasus/sih/rd/`.
