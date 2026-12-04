# Lakehouse de saúde mental com dados do SUS (MG)

Projeto de estudo de Databricks (Free Edition) com arquitetura medallion, usando
dados públicos do DATASUS para analisar internações psiquiátricas (CID-10 F00–F99)
em Minas Gerais.

![Arquitetura](docs/arquitetura.png)

Roteiro de 5 semanas e status de cada etapa: [docs/roadmap.md](docs/roadmap.md).

**Resultado do MVP:** dashboard AI/BI com as internações de 2025 (gráficos e leitura na
[seção 6](#6-dashboard)).

![Indicadores do dashboard de internações por transtornos mentais no SUS-MG, 2025](docs/dashboard/01_indicadores.png)

**Etapa atual: MVP.** SIH-RD de MG de 2025 inteiro passando por bronze (Auto Loader),
silver e gold, terminando na taxa de internação F00–F99 por 100 mil habitantes por
município (com nomes e população do IBGE). A silver roda num pipeline Lakeflow com
expectations (regras de qualidade). SIM, CNES e agendamento vêm depois.

## Estrutura

```
docs/                  diagrama de arquitetura, prints do dashboard e roteiro
  arquitetura.png
  dashboard.png        print completo do dashboard
  dashboard/           o mesmo print recortado por gráfico (usado na seção 6)
  roadmap.md
ingestion/             scripts locais de download (PySUS)
  download_sih.py      SIH-RD (DATASUS) via PySUS
  download_ibge.py     municípios de MG + população (APIs do IBGE)
databricks.yml         bundle (DAB): recursos do Databricks versionados
databricks/
  resources/           definição dos recursos do bundle
    silver_sih.pipeline.yml
  pipelines/           código dos pipelines Lakeflow (SQL puro)
    silver_sih/
      internacoes_saude_mental.sql  → silver.internacoes_saude_mental (com expectations)
  setup/               SQL de criação de catálogo, schemas, volumes e funções
    01_create_objects.sql
  notebooks/           notebooks no formato fonte do Databricks
    01_exploracao_sih.py   exploração do Parquet bruto
    02_bronze_sih.py       Auto Loader → bronze.sih_rd
    04_referencias_ibge.sql → silver.ref_municipios_mg
    05_gold_sih.sql        → gold.internacoes_f_municipio_mes, gold.taxa_internacao_f_municipio_ano
  dashboards/          dashboard AI/BI versionado
    sih_saude_mental.lvdash.json
data/                  saída local dos downloads (no .gitignore)
requirements.txt
```

## 1. Download local

Pré-requisito: **Python 3.11**. Em versões muito novas (testamos 3.15) o `pip` não
encontra wheels prontas para dependências do PySUS e tenta compilar, o que exige o
Visual C++ Build Tools no Windows. No Windows dá para instalar o 3.11 com o
gerenciador oficial: `py install 3.11`.

```powershell
py -V:3.11 -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt

# 1 mês
python ingestion/download_sih.py --ano 2024 --meses 1
# vários meses / intervalo
python ingestion/download_sih.py --ano 2024 --meses 1 2 3
python ingestion/download_sih.py --ano 2023 --meses 1-12
```

Referência do IBGE (nomes, regiões e população estimada; padrão 2025):

```powershell
python ingestion/download_ibge.py --ano 2025
```

Saída do SIH: `data/sih/rd/RDMG2401.parquet` (~6,7 MB, 122.143 linhas × 113 colunas).
Rodar de novo não baixa outra vez: arquivos que já existem são pulados.
Use `--uf SP` para outra UF.

## 2. Criar os objetos no Databricks

Abra o **SQL Editor** e rode `databricks/setup/01_create_objects.sql`. Ele cria:

- catálogo `saude_mental`
- schemas `landing`, `bronze`, `silver`, `gold`
- volume `saude_mental.landing.datasus` (arquivos de entrada do DATASUS)
- volume `saude_mental.landing.ibge` (referência de municípios)
- volume `saude_mental.bronze.checkpoints` (controle do Auto Loader)
- função `saude_mental.silver.municipio_ibge7` (código de município de 6 → 7 dígitos)

O script pode ser rodado de novo sem problema: tudo é `IF NOT EXISTS` ou `CREATE OR REPLACE`.
Rode-o outra vez quando ele ganhar objetos novos, como a função acima.

> **Free Edition:** se `CREATE CATALOG` falhar por permissão, use o catálogo
> `workspace` que já existe (troque o nome no SQL e no widget `catalogo` do notebook).

## 3. Subir o arquivo para o Volume

O caminho de destino é `/Volumes/saude_mental/landing/datasus/sih/rd/`.

**Opção A – pela interface:** Catalog → `saude_mental` → `landing` → `datasus` →
*Create directory* `sih/rd` → *Upload to this volume* → escolha o `.parquet`.

**Opção B – Databricks CLI** (bom para muitos arquivos):

```powershell
# instalar: winget install Databricks.DatabricksCLI
databricks auth login --host https://<seu-workspace>.cloud.databricks.com
databricks fs mkdir dbfs:/Volumes/saude_mental/landing/datasus/sih/rd
databricks fs cp data/sih/rd/RDMG2401.parquet dbfs:/Volumes/saude_mental/landing/datasus/sih/rd/
# ou a pasta inteira (sem --overwrite, não sobrescreve arquivos já existentes):
databricks fs cp -r data/sih/rd dbfs:/Volumes/saude_mental/landing/datasus/sih/rd
```

(O prefixo `dbfs:` é só como a CLI endereça arquivos remotos; o destino é o Volume do Unity Catalog.)

## 4. Explorar

Importe `databricks/notebooks/01_exploracao_sih.py` no workspace (Workspace → Import,
ou via Git folder) e rode. Ele mostra contagem, schema, amostra das colunas-chave,
distribuição de `IDENT` e o top de CIDs F00–F99.

Valores esperados para jan/2024: 122.143 AIHs, sendo 571 de continuação (`IDENT = 5`)
e 2.294 com diagnóstico principal F00–F99 (mais frequentes: F10 álcool, F32 depressão,
F20 esquizofrenia).

## 5. MVP: bronze → silver → gold

Com os 12 meses de 2025 em `landing/datasus/sih/rd/` e o `municipios_mg_2025.parquet` em
`landing/ibge/`, rode as etapas abaixo **nessa ordem** (notebooks: Run all, compute
Serverless).

| Etapa | Tabela | O que faz | Esperado (2025) |
|---|---|---|---|
| notebook `02_bronze_sih.py` | `bronze.sih_rd` | Auto Loader lê os Parquet novos; tudo texto + `_arquivo_origem`, `_ingerido_em`, `_competencia` | 1.598.728 linhas, 12 competências |
| pipeline `silver_sih` | `silver.internacoes_saude_mental` | só `IDENT = 1` e CID `F*`, 1 linha por `N_AIH`, colunas tipadas, município com 6 e 7 dígitos, expectations | 27.280 internações |
| notebook `04_referencias_ibge.sql` | `silver.ref_municipios_mg` | `read_files` do Parquet do IBGE | 853 municípios, 21.393.441 hab. |
| notebook `05_gold_sih.sql` | `gold.internacoes_f_municipio_mes` | residentes de MG, competência × município × categoria CID, com nome e população | 27.087 internações |
| | `gold.taxa_internacao_f_municipio_ano` | todos os 853 municípios (0 quando não há internação) com taxa por 100 mil | MG: 126,6 por 100 mil |

O pipeline da silver é publicado e executado pelo bundle, com a CLI na raiz do repositório:

```powershell
databricks bundle deploy --profile DEFAULT   # cria/atualiza o pipeline no workspace
databricks bundle run silver_sih --profile DEFAULT
```

No modo `dev` do bundle o pipeline aparece como `[dev <usuário>] silver_sih` em
**Jobs & Pipelines**. O resultado das expectations fica na aba **Data quality** do
pipeline, com quantas linhas passaram e quantas violaram cada regra:

| Regra | Se a linha não passa |
|---|---|
| `aih_informada` (`N_AIH` preenchido) | a execução falha e nada é gravado |
| `cid_valido` (formato `F00`–`F99`, com 4º caractere opcional), `residencia_valida` (código de 7 dígitos), `hospital_em_mg`, `data_internacao` | a linha é descartada |
| `saida_apos_entrada`, `dias_nao_negativos`, `dias_batem_com_datas`, `idade_plausivel`, `sexo_informado` | a linha fica e a violação é contada |

Em 2025 nenhuma linha violou nenhuma regra. Elas existem para os meses e anos que vierem.

Para incluir um mês novo: baixe, suba para o Volume e rode bronze, pipeline e gold de novo.
A bronze processa só o arquivo novo; silver e gold são recalculadas por inteiro (rápido
nesse volume).

## 6. Dashboard

`databricks/dashboards/sih_saude_mental.lvdash.json` é o dashboard AI/BI ("Saúde mental
SUS-MG 2025"). A página **Filtros** recorta por período, região e grupo de diagnóstico.
Abaixo, cada parte com uma leitura rápida (print completo em
[`docs/dashboard.png`](docs/dashboard.png)).

**Indicadores.** 27,09 mil internações de residentes de MG em 2025, ou 126,6 por 100 mil
habitantes. A permanência média é de 7,1 dias e 0,68% das internações terminaram em óbito.

![Internações por mês](docs/dashboard/02_serie_mensal.png)

**Série mensal.** Oscila entre ~2.040 (fevereiro) e ~2.470 (outubro). O eixo começa em
2.000, então a variação parece maior do que é: o pico fica ~20% acima do vale. Os meses
mais recentes ainda podem crescer, porque AIHs são apresentadas com atraso.

![Internações por grupo de diagnóstico](docs/dashboard/03_grupos_diagnostico.png)

**Grupos de diagnóstico.** Esquizofrenia e psicoses (F20–F29, 7,2 mil) lideram, seguidas
de depressão e outros transtornos do humor (F32–F39, 6,0 mil). Somando álcool (F10) e
outras substâncias (F11–F19), o uso de substâncias chega a 7,2 mil, empatado com as
psicoses. Ansiedade quase não aparece (685): é tratada no ambulatório e raramente interna.

![Taxa anual por região intermediária](docs/dashboard/04_taxa_regiao.png)

**Taxa por região.** Montes Claros (241,9 por 100 mil) tem quatro vezes a taxa de Belo
Horizonte (59,3), a mais baixa do estado. Agrupar por região intermediária evita a
oscilação dos municípios pequenos.

![Municípios com 100 mil habitantes ou mais](docs/dashboard/05_municipios.png)

**Municípios grandes.** Barbacena lidera (340 por 100 mil), cidade com longa história de
hospitais psiquiátricos, seguida de Muriaé (323,7) e Montes Claros (293,9).

**Como ler.** Internações são AIHs principais (`IDENT = 1`), como no TabNet, e o
município é o de residência do paciente, não o do hospital. A taxa usa a população
estimada do IBGE e não responde aos filtros de período e diagnóstico. Taxas altas podem
refletir tanto mais adoecimento quanto mais leitos psiquiátricos ou menos CAPS na região;
o cruzamento com o CNES (próxima etapa) ajuda a separar uma coisa da outra.

Para (re)criar a partir do arquivo, com a CLI:

```powershell
databricks lakeview create --display-name "Saúde mental SUS-MG 2025" `
  --warehouse-id <ID do SQL warehouse> `
  --dataset-catalog saude_mental --dataset-schema gold `
  --serialized-dashboard (Get-Content databricks/dashboards/sih_saude_mental.lvdash.json -Raw)
```

As consultas do arquivo usam nomes de tabela sem catálogo/schema; quem define onde elas
estão são os parâmetros `--dataset-catalog` e `--dataset-schema`. Ou importe pela interface:
Dashboards → Create → Import dashboard from file.

## Decisões e porquês

- **Por que ingestão local e não no Databricks?** O FTP do DATASUS não é acessível
  de forma prática a partir da Free Edition, e o formato original (DBC, um DBF
  comprimido) não é lido pelo Spark/Auto Loader. Então baixamos e entregamos Parquet.
- **PySUS 2.x mudou bastante.** A API atual é `pysus.ftp.sih(uf, ano, mes, group="RD")`
  (as antigas `pysus.online_data.SIH.download` / `SIH().load()` não existem mais).
  Além disso, ela **não baixa mais o `.dbc` cru**: serve um espelho dos arquivos do
  FTP do DATASUS já convertidos em Parquet (com o mesmo nome, `RDMG2401`). Na prática
  a etapa "DBC → Parquet" passou a ser feita pelo PySUS; nosso script só copia o
  arquivo do cache (`~/pysus`) para `data/`. Se um dia precisarmos do DBC original,
  dá para baixar do FTP e converter com o `pyreaddbc` (que já vem como dependência).
- **Volume em vez de S3.** Na Free Edition não há bucket próprio fácil de configurar.
  O Volume do Unity Catalog é armazenamento de arquivos governado pelo catálogo, e o
  código Spark é o mesmo (só muda o caminho), então migrar para S3 depois é simples.
- **Pasta `sih/rd/` dentro do volume.** Uma pasta por fonte/tipo facilita apontar o
  Auto Loader de cada tabela bronze para o lugar certo na próxima etapa.
- **Tudo como string.** O arquivo vem com as 113 colunas em texto, como no DBC.
  Mantemos assim na landing/bronze (fiel à fonte) e tipamos na silver.
- **IDENT e duplicatas.** As AIHs de continuação (`IDENT = 5`, longa permanência)
  repetem o `N_AIH` da internação em outras competências. Em 2025 eram 29.559 linhas F
  para 27.463 `N_AIH` distintos. Filtrando `IDENT = 1` (mesmo critério do TabNet para
  "internações"), cada `N_AIH` aparece uma única vez: essa é a deduplicação da silver.
- **Schema muda com o tempo.** A partir de mar/2025 os arquivos têm uma coluna nova,
  `FONTE_ORC`. O Auto Loader com `schemaEvolutionMode = addNewColumns` e a escrita com
  `mergeSchema` absorvem isso: jan e fev ficam com a coluna nula.
- **Auto Loader com `trigger(availableNow=True)`.** Processa o que há de novo e para.
  É o modo que o compute serverless da Free Edition aceita, e o certo para dados mensais.
- **Silver num pipeline Lakeflow (o antigo DLT).** No MVP cada camada era um notebook
  com `CREATE OR REPLACE TABLE`. Com a lógica estável, a silver virou uma materialized
  view num pipeline declarativo, que ganha as expectations: regras de qualidade medidas
  a cada execução, sem escrever consultas de conferência. É materialized view (e não
  streaming table) porque a deduplicação por `N_AIH` olha a tabela inteira. A bronze
  continua no notebook com Auto Loader e a gold em notebook, por enquanto.
- **Pipeline num bundle (DAB).** O `databricks.yml` versiona a definição do pipeline junto
  com o código e não guarda host nem caminho de usuário: o workspace vem do perfil da CLI.
  O Job agendado da semana 5 entra no mesmo bundle.
- **Gold por residência e competência.** Conta pelo município onde o paciente mora
  (`MUNIC_RES`), não onde foi internado, e pelo mês de processamento da AIH
  (competência), como o TabNet. Só residentes de MG (código começando com `31`).
- **Taxa por 100 mil com a estimativa do IBGE do mesmo ano** (SIDRA, tabela 6579). Em 2025
  todos os códigos de município de MG do SIH casaram com o IBGE.
- **Referência direto na silver.** A tabela de municípios é pequena, anual e já vem limpa
  da API, então é lida com `read_files` sem passar por bronze/Auto Loader.
- **Grupos de diagnóstico no dashboard.** As ~80 categorias CID F viram 10 blocos do
  capítulo V (álcool, outras substâncias, psicoses, humor etc.), legíveis num gráfico.
- **Municípios pequenos oscilam.** Poucas internações mudam muito a taxa de uma cidade de
  3 mil habitantes. Por isso a gold traz a taxa por região intermediária e o ranking de
  municípios usa só os com 100 mil habitantes ou mais.
- **Município com 6 dígitos.** O SIH (e também SIM e CNES) usa o código IBGE sem o dígito
  verificador (ex.: `310620` = Belo Horizonte, `3106200` no IBGE). A conversão fica na
  silver, pela função `silver.municipio_ibge7`, e as junções passam a usar o código de
  7 dígitos. A função calcula o dígito pela regra do IBGE (pesos 1-2-1-2-1-2) e não
  depende da tabela de referência, então também funciona para residentes de outros
  estados. Nove municípios do país fogem da regra, dois deles em MG (Cônego Marinho e
  Ponto Chique), e entram numa lista fixa. Conferido com os 5.571 municípios da API do
  IBGE.
