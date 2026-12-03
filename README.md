# Lakehouse de saúde mental com dados do SUS (MG)

Projeto de estudo de Databricks (Free Edition) com arquitetura medallion, usando
dados públicos do DATASUS para analisar internações psiquiátricas (CID-10 F00–F99)
em Minas Gerais.

![Arquitetura](docs/arquitetura.png)

Roteiro de 5 semanas e status de cada etapa: [docs/roadmap.md](docs/roadmap.md).

**Etapa atual (semana 1):** 1 mês de internações do SIH-RD de MG (jan/2024) explorável no
Databricks. Auto Loader, DLT, SIM, CNES e Gold vêm nas próximas semanas.

## Estrutura

```
docs/                  diagrama de arquitetura e roteiro
  arquitetura.png
  roadmap.md
ingestion/             scripts locais de download (PySUS)
  download_sih.py
databricks/
  setup/               SQL de criação de catálogo, schemas e volume
    01_create_objects.sql
  notebooks/           exploração (formato de notebook fonte do Databricks)
    01_exploracao_sih.py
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

Saída: `data/sih/rd/RDMG2401.parquet` (~6,7 MB, 122.143 linhas × 113 colunas).
Rodar de novo não baixa outra vez: arquivos que já existem são pulados.
Use `--uf SP` para outra UF.

## 2. Criar os objetos no Databricks

Abra o **SQL Editor** e rode `databricks/setup/01_create_objects.sql`. Ele cria:

- catálogo `saude_mental`
- schemas `landing`, `bronze`, `silver`, `gold`
- volume `saude_mental.landing.datasus`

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
- **IDENT e duplicatas.** Já em um único mês há 29 `N_AIH` repetidos; AIHs de
  continuação (`IDENT = 5`) também reaparecem entre competências. Por isso a
  deduplicação por `N_AIH` está planejada para a silver.
- **Município com 6 dígitos.** O SIH usa o código IBGE sem o dígito verificador
  (ex.: `310620` = Belo Horizonte). Bases de população usam 7 dígitos; a conversão
  entra na silver.
