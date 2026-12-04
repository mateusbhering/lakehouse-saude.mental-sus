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
| SIH · internações | `RDMGaamm` | mensal | `[x]` 2025 completo (12 meses) na landing |
| SIM · óbitos | `DOMGaaaa` | anual | `[ ]` futuro (fora da v1.0) |
| CNES · CAPS e leitos | `STMG` + `HBMG` + `LTMG` | mensal (retrato da rede) | `[x]` dez/2025 na landing (`ingestion/download_cnes.py`) |

### Ingestão

- `[x]` Job Python + PySUS que baixa e entrega Parquet → `ingestion/download_sih.py`
- `[x]` Landing: Volume UC `saude_mental.landing.datasus` (no lugar do S3, ver README)
- ⚠️ Auto Loader não lê DBC: a conversão é o desafio da ingestão. Hoje o PySUS 2.x
  já serve Parquet; o DBC original fica como opção via `pyreaddbc`.

### Bronze

- `[x]` Auto Loader, 1 tabela por fonte + arquivo de origem, data de ingestão e competência
  → `bronze.sih_rd` (`02_bronze_sih.py`); evolução de schema (`FONTE_ORC` a partir de mar/2025) tratada
- `[x]` CNES: `bronze.cnes_st`, `cnes_hb`, `cnes_lt` como streaming tables (`STREAM read_files`) no pipeline `cnes`
- ⚠️ DATASUS republica arquivos: versionar a landing ou usar `allowOverwrites`

### Silver

- `[x]` Padronização: CID em 3–4 caracteres + grupos F (`cid_categoria`); município 6 → 7 dígitos
  pela função `silver.municipio_ibge7` (`munic_res_ibge7`, `munic_mov_ibge7`), usada nas junções da gold
- `[x]` 🔶 Deduplicação do SIH: 1 linha por `N_AIH` via `IDENT = 1` (critério do TabNet)
  → `silver.internacoes_saude_mental` (pipeline `silver_sih`)
- `[x]` Expectations (Lakeflow): silver virou o pipeline `silver_sih` (materialized view,
  `databricks/pipelines/`, publicado pelo bundle `databricks.yml`). `FAIL UPDATE` sem `N_AIH`;
  `DROP ROW` CID inválido, residência sem código, hospital fora de MG, sem data de internação;
  só mede datas coerentes, dias ≥ 0 e batendo com as datas, idade e sexo
- `[x]` CNES (pipeline `cnes`, com expectations): `silver.caps` (modalidade pela habilitação, peso na
  cobertura; 483 CAPS, 409 habilitados) e `silver.leitos_saude_mental` (psiquiatria, hospital geral,
  hospital-dia, acolhimento noturno); códigos conferidos com o DATASUS/TabNet
- `[~]` Referências: municípios IBGE e população 2025 → `silver.ref_municipios_mg`
  (`ingestion/download_ibge.py` + `04_referencias_ibge.sql`); CID-10 (descrições) falta

### Gold

- `[x]` Taxa de internação por 100 mil hab por município de residência: anual em
  `gold.taxa_internacao_f_municipio_ano`; mensal (contagem + população) em
  `gold.internacoes_f_municipio_mes` (`05_gold_sih.sql`). MG 2025: 126,6 por 100 mil
- `[ ]` Sazonalidade: índice mês ÷ média anual, STL
- `[x]` Cobertura de CAPS por 100 mil hab, com peso por tipo de CAPS → `gold.rede_saude_mental_municipio`
  e `_regiao` (`06_gold_rede.sql`). MG 2025: 1,54 por 100 mil
- `[x]` Internação × rede: cobertura de CAPS e leitos SUS vs taxa; evasão (`MUNIC_RES ≠ MUNIC_MOV`, 26,9%
  fora do município); internações em hospital sem leito de saúde mental (13,7%). Página "Rede de atenção" no dashboard
- ⚠️ Municípios pequenos oscilam muito: mostrar por região de saúde ou suavizar

## Roteiro em 5 semanas

| Semana | Escopo | Status |
|---|---|---|
| 1 | Databricks + armazenamento + Unity Catalog. PySUS baixa 12 meses do RDMG para a landing | `[x]` 2025 na landing |
| 2 | Bronze com Auto Loader. Silver do SIH: CID, município, dedup, expectations | `[x]` bronze, dedup, município 7 dígitos e expectations (pipeline Lakeflow) |
| 3 · **MVP** | Referências (municípios, população). Gold de taxa por município × mês + dashboard | `[x]` gold com taxa + dashboard AI/BI (`databricks/dashboards/`) |
| 4 | CNES e habilitações. Cobertura de CAPS e tabela internação × rede | `[x]` pipeline `cnes`, gold da rede e página no dashboard |
| 5 | SIM, sazonalidade, mais anos e Workflow agendado para novas competências | `[ ]` fora da v1.0, ver abaixo |

### Status

MVP com taxa concluído (2025: 27.087 internações F de residentes de MG, 126,6 por 100 mil).
Dashboard AI/BI publicado (semana 3 fechada) e silver com expectations num pipeline Lakeflow
(semana 2 fechada). Semana 4 fechada: CNES (CAPS e leitos) cruzado com as internações; cobertura
de CAPS e taxa andam juntas entre as regiões (correlação 0,61), e 13,7% das internações acontecem
em hospital sem leito de saúde mental. **Projeto encerrado na v1.0** (semanas 1 a 4). A semana 5 e as ideias de IA/ML
(agrupamento de municípios, Genie, previsão, taxas suavizadas) estão em
[Possibilidades futuras](../README.md#possibilidades-futuras).
