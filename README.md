# Lakehouse de saúde mental com dados do SUS (MG)

Projeto de estudo de Databricks (Free Edition) com arquitetura medallion, usando
dados públicos do DATASUS para analisar internações psiquiátricas (CID-10 F00–F99)
em Minas Gerais.

![Arquitetura](docs/arquitetura.png)

Roteiro de 5 semanas e status de cada etapa: [docs/roadmap.md](docs/roadmap.md).

**Resultado do MVP:** dashboard AI/BI com as internações de 2025 (gráficos e leitura na
[seção 6](#6-dashboard)).

![Indicadores do dashboard de internações por transtornos mentais no SUS-MG, 2025](docs/dashboard/01_indicadores.png)

**Status: v1.0 concluída (semanas 1 a 4).** SIH-RD de MG de 2025 inteiro passando por bronze (Auto Loader),
silver e gold, terminando na taxa de internação F00–F99 por 100 mil habitantes por
município (com nomes e população do IBGE). A silver roda num pipeline Lakeflow com
expectations (regras de qualidade). O CNES (CAPS e leitos de saúde mental) entra num
segundo pipeline e é cruzado com as internações (seção 7). SIM, agendamento e ML ficaram como
[possibilidades futuras](#possibilidades-futuras).

## Principais achados (MG, 2025)

- **126,6 internações por transtorno mental a cada 100 mil habitantes** (27.087 internações
  de residentes). Montes Claros tem a maior taxa entre as regiões (241,9) e Belo Horizonte a
  menor (59,3), uma diferença de quatro vezes.
- **Mais CAPS não aparece junto de menos internação.** Entre as 13 regiões, cobertura de CAPS
  e taxa de internação andam juntas (correlação de 0,61), e os leitos psiquiátricos quase não
  se relacionam com a taxa (0,15). Uma leitura possível é que a rede identifica e encaminha
  casos, em vez de evitá-los; com 13 regiões, é um indício e não uma conclusão.
- **Uma em cada sete internações (13,7%) acontece em hospital sem nenhum leito de saúde
  mental**, em leito clínico de hospital geral; álcool (F10) é o diagnóstico mais comum nesses
  casos.
- **Uma em cada quatro (26,9%) é feita fora da cidade onde o paciente mora.** Belo Horizonte,
  São Sebastião do Paraíso, Uberaba e Barbacena são os principais polos.
- **A rede de CAPS de MG é ampla** (409 habilitados, 1,54 por 100 mil, acima do patamar de
  0,70 que o Ministério da Saúde considera muito bom), mas **77% dos leitos de psiquiatria
  do estado não atendem pelo SUS**.

Gráficos por região, polos de internação e ressalvas na [seção 7](#7-rede-de-atenção-psicossocial-cnes).

## Estrutura

```
docs/                  diagrama de arquitetura, prints do dashboard e roteiro
  arquitetura.png      diagrama (gerado a partir de arquitetura.html; comando no próprio arquivo)
  arquitetura.html     fonte editável do diagrama
  dashboard.png        print completo do dashboard
  dashboard/           o mesmo print recortado por gráfico (usado na seção 6)
  roadmap.md
ingestion/             scripts locais de download (PySUS)
  download_sih.py      SIH-RD (DATASUS) via PySUS
  download_ibge.py     municípios de MG + população (APIs do IBGE)
  download_cnes.py     CNES: estabelecimentos, habilitações e leitos (PySUS)
databricks.yml         bundle (DAB): recursos do Databricks versionados
databricks/
  resources/           definição dos recursos do bundle
    silver_sih.pipeline.yml
    cnes.pipeline.yml
  pipelines/           código dos pipelines Lakeflow (SQL puro)
    silver_sih/
      internacoes_saude_mental.sql  → silver.internacoes_saude_mental (com expectations)
    cnes/
      bronze_cnes_st.sql, bronze_cnes_hb.sql, bronze_cnes_lt.sql → bronze.cnes_* (Auto Loader)
      caps.sql                      → silver.caps
      leitos_saude_mental.sql       → silver.leitos_saude_mental
  setup/               SQL de criação de catálogo, schemas, volumes e funções
    01_create_objects.sql
  notebooks/           notebooks no formato fonte do Databricks
    01_exploracao_sih.py   exploração do Parquet bruto
    02_bronze_sih.py       Auto Loader → bronze.sih_rd
    04_referencias_ibge.sql → silver.ref_municipios_mg
    05_gold_sih.sql        → gold.internacoes_f_municipio_mes, gold.taxa_internacao_f_municipio_ano
    06_gold_rede.sql       → gold.rede_saude_mental_municipio, gold.rede_saude_mental_regiao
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

CNES (rede de saúde mental): estabelecimentos (ST), habilitações (HB) e leitos (LT). O CNES
é um retrato mensal da rede; para 2025 usamos dezembro:

```powershell
python ingestion/download_cnes.py --ano 2025 --meses 12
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

O CNES vai para uma pasta por grupo, `landing/datasus/cnes/{st,hb,lt}/`:

```powershell
foreach ($g in "st", "hb", "lt") {
  databricks fs mkdir dbfs:/Volumes/saude_mental/landing/datasus/cnes/$g
  databricks fs cp -r data/cnes/$g dbfs:/Volumes/saude_mental/landing/datasus/cnes/$g
}
```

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
| pipeline `cnes` | `bronze.cnes_st`, `cnes_hb`, `cnes_lt` | Auto Loader lê os Parquet novos do CNES; tudo texto + metadados | 61.363 estabelecimentos, 4.194 habilitações, 5.310 linhas de leitos (dez/2025) |
| | `silver.caps` | CAPS (habilitados ou cadastrados como tipo 70), modalidade e peso na cobertura, expectations | 483 CAPS, 409 habilitados |
| | `silver.leitos_saude_mental` | leitos de psiquiatria, saúde mental em hospital geral, hospital-dia e acolhimento noturno | 845 leitos hospitalares SUS |
| notebook `06_gold_rede.sql` | `gold.rede_saude_mental_municipio` | por município: CAPS, cobertura, leitos, internados fora do município, polos | cobertura MG 1,54 por 100 mil |
| | `gold.rede_saude_mental_regiao` | o mesmo por região intermediária, com internações fora da região | 13 regiões |

O pipeline da silver é publicado e executado pelo bundle, com a CLI na raiz do repositório:

```powershell
databricks bundle deploy --profile DEFAULT   # cria/atualiza os pipelines no workspace
databricks bundle run silver_sih --profile DEFAULT
databricks bundle run cnes --profile DEFAULT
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

Ordem completa: notebook 02 → pipeline `silver_sih` → notebooks 04 e 05 → pipeline `cnes` →
notebook 06. Os dois pipelines são independentes entre si; o notebook 06 precisa dos dois.

Para incluir um mês novo: baixe, suba para o Volume e rode bronze, pipeline e gold de novo.
A bronze processa só o arquivo novo; silver e gold são recalculadas por inteiro (rápido
nesse volume).

## 6. Dashboard

`databricks/dashboards/sih_saude_mental.lvdash.json` é o dashboard AI/BI ("Saúde mental
SUS-MG 2025"), com duas páginas: **Visão geral** (internações, abaixo) e **Rede de atenção**
(CAPS e leitos × internações, seção 7). A página **Filtros** recorta por período, região e
grupo de diagnóstico; o filtro de região vale nas duas.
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
a seção 7 cruza a taxa com a rede do CNES.

Para (re)criar a partir do arquivo, com a CLI. O JSON tem ~45 mil caracteres, mais do que
a linha de comando do Windows aceita, então ele vai num arquivo (`--json @arquivo`):

```powershell
$json = @{ serialized_dashboard = [IO.File]::ReadAllText("$PWD\databricks\dashboards\sih_saude_mental.lvdash.json") } | ConvertTo-Json -Compress
[IO.File]::WriteAllText("$env:TEMP\dashboard_payload.json", $json)   # UTF-8 sem BOM
databricks lakeview create --display-name "Saúde mental SUS-MG 2025" `
  --warehouse-id <ID do SQL warehouse> `
  --dataset-catalog saude_mental --dataset-schema gold `
  --json "@$env:TEMP\dashboard_payload.json"
```

Para atualizar um dashboard que já existe, troque `create --display-name ... --warehouse-id ...`
por `update <ID do dashboard>` (mantendo `--dataset-catalog`, `--dataset-schema` e `--json`) e
depois rode `databricks lakeview publish <ID do dashboard>`.

As consultas do arquivo usam nomes de tabela sem catálogo/schema; quem define onde elas
estão são os parâmetros `--dataset-catalog` e `--dataset-schema`. Ou importe pela interface:
Dashboards → Create → Import dashboard from file.

## 7. Rede de atenção psicossocial (CNES)

A pergunta: **as regiões com mais internações têm menos CAPS, mais leitos psiquiátricos, ou
nenhum dos dois?** A rede é o retrato do CNES em dezembro/2025; as internações são as de 2025.
É a página **Rede de atenção** do dashboard.

![Indicadores da rede de atenção psicossocial em MG, 2025](docs/dashboard/06_rede_indicadores.png)

**Indicadores.** A cobertura de CAPS de MG (1,54 por 100 mil) é mais que o dobro do patamar
que o Ministério da Saúde considera muito bom (0,70). Uma em cada quatro internações (26,9%) é
feita fora da cidade onde o paciente mora, e uma em cada sete (13,7%, 3.709 em 158 hospitais)
em hospital sem nenhum leito de saúde mental, em leito clínico de hospital geral. Nesses
hospitais a permanência é menor (5,0 dias, contra 8,2 nos que têm leito de saúde mental do
SUS), e álcool (F10) é o diagnóstico mais frequente (792 internações, 19% de todas as de F10),
compatível com intoxicação e abstinência atendidas em hospital geral.

| Mais números (MG, 2025) | Valor |
|---|---|
| CAPS habilitados | 409 (207 CAPS I, 63 II, 21 III, 69 AD, 49 infantil) |
| CAPS cadastrados sem habilitação federal | 74 (fora da cobertura) |
| Leitos psiquiátricos SUS (psiquiatria, hospital geral, hospital-dia) | 845 |
| Leitos de psiquiatria existentes / do SUS | 1.855 / 425 (77% fora do SUS) |

![Taxa de internação e cobertura de CAPS por região intermediária](docs/dashboard/07_rede_taxa_cobertura.png)

**Taxa × cobertura.** Mais CAPS não aparece junto de menos internação. Entre as 13 regiões, as
duas andam juntas (correlação de 0,61): Teófilo Otoni tem a maior cobertura (2,81) e a segunda
maior taxa; Belo Horizonte, a menor taxa com cobertura abaixo da média (1,23). Uma leitura
possível é que a rede identifica e encaminha casos, em vez de evitá-los. Com 13 pontos, é um
indício, não uma conclusão.

![Leitos psiquiátricos SUS por 100 mil, por região intermediária](docs/dashboard/08_rede_leitos.png)

**Leitos.** A oferta varia quase oito vezes entre regiões: Barbacena (9,5), Varginha (8,9) e
Uberaba (7,9) no topo, Divinópolis (1,2) embaixo. Ela quase não acompanha a taxa (correlação de
0,15): Montes Claros, a maior taxa, tem só 3,1 leitos por 100 mil. Os leitos estão no município
do hospital, então uma região com muitos leitos também atende moradores de fora.

![Polos de internação: municípios que mais internam moradores de outras cidades](docs/dashboard/09_rede_polos.png)

**Polos.** Belo Horizonte recebe 970 internações de outras cidades, e 724 das 1.732 internações
feitas na capital (42%) acontecem em hospitais sem leito de saúde mental. São Sebastião do
Paraíso é o caso extremo: 635 das 666 internações são de fora, sustentadas por 120 leitos
psiquiátricos SUS. Barbacena recebe 296. Já em Montes Claros quase todo mundo é internado na
própria região (0,8% fora): a taxa alta é dos moradores, não de pacientes atraídos de fora.

## Possibilidades futuras

O projeto fecha na v1.0 (semanas 1 a 4). O que ficou de fora, em ordem de prioridade:

- **SIM e mais anos.** Óbitos por transtornos mentais e lesões autoprovocadas; SIH de 2018 a
  2025, que habilita séries históricas e previsão.
- **Workflow agendado.** Um Job no mesmo bundle rodando bronze → silver → gold a cada nova
  competência do DATASUS.
- **Agrupamento de municípios pelo perfil da rede** (k-means com MLflow): cobertura de CAPS,
  leitos, taxa, evasão e internação em hospital sem leito.
- **Genie** sobre as tabelas gold, para perguntas em linguagem natural ligadas ao dashboard.
- **Sazonalidade e previsão.** STL, detecção de meses fora do padrão e `ai_forecast` (pede
  mais anos de dados).
- **Taxas suavizadas** (Bayes empírico) para municípios pequenos.
- **Modelo de permanência** (dias de internação) por CID, idade e tipo de hospital. Reinternação
  não é possível: o SIH público não identifica o paciente.

Tudo aqui é dado agregado por município ou região: modelos mostram associação, não causa.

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
  Um Job agendado entraria no mesmo bundle.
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
- **CNES: retrato de dezembro.** O CNES é um cadastro mensal da rede, não um registro de
  eventos. Para comparar com as internações do ano, usamos a última competência do ano
  (dez/2025); a gold escolhe sozinha a última competência disponível de cada ano.
- **O que conta como CAPS.** Entra quem tem habilitação de CAPS vigente (o que o Ministério da
  Saúde financia e o que vale no indicador de cobertura) ou quem está cadastrado como tipo de
  unidade 70 (Centro de Atenção Psicossocial). Os dois critérios quase coincidem: 9 CAPS
  habilitados estão cadastrados com outro tipo, e 74 cadastrados não têm habilitação. As duas
  diferenças viraram expectations que só medem (`cadastrado_como_caps`, `caps_habilitado`).
- **Códigos conferidos na fonte, não de memória.** Habilitações: tabela de habilitações do
  DATASUS (0616 CAPS I, 0617 II, 0618 III, 0619 álcool e drogas, 0620 infantil) e portarias
  (0635 AD III, 0637 AD IV). Leitos: as quantidades por especialidade do TabNet (CNES, MG,
  dez/2025) batem com os códigos 6/47 psiquiatria, 2/87 saúde mental em hospital geral, 7/73
  hospital-dia e 6/84 acolhimento noturno.
- **Pesos da cobertura.** Seguem a população de referência do Ministério (CAPS I ~50 mil; II,
  AD e infantil ~100 mil; III ~150 mil). O CAPS AD IV (criado em 2017) não tem peso histórico
  no indicador; usamos 1,5, como os outros CAPS 24 h (só há um em MG, o efeito é pequeno).
- **Leitos SUS.** As internações do SIH são do SUS, então a comparação usa os leitos para o
  SUS (`QT_SUS`). O acolhimento noturno de CAPS fica fora da conta de leitos hospitalares.
- **Bronze do CNES dentro do pipeline.** Diferente do SIH (notebook com Auto Loader), a bronze
  do CNES são streaming tables com `STREAM read_files` no próprio pipeline `cnes`: o mesmo
  Auto Loader, sem checkpoint para administrar à mão.
- **Município com 6 dígitos.** O SIH (e também SIM e CNES) usa o código IBGE sem o dígito
  verificador (ex.: `310620` = Belo Horizonte, `3106200` no IBGE). A conversão fica na
  silver, pela função `silver.municipio_ibge7`, e as junções passam a usar o código de
  7 dígitos. A função calcula o dígito pela regra do IBGE (pesos 1-2-1-2-1-2) e não
  depende da tabela de referência, então também funciona para residentes de outros
  estados. Nove municípios do país fogem da regra, dois deles em MG (Cônego Marinho e
  Ponto Chique), e entram numa lista fixa. Conferido com os 5.571 municípios da API do
  IBGE.
