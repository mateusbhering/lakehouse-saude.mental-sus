# Databricks notebook source
# MAGIC %md
# MAGIC # 01 - Exploração do SIH-RD (MG)
# MAGIC
# MAGIC Primeira olhada nas internações do SIH (AIH reduzida) que subimos para o Volume.
# MAGIC Aqui ainda **não** criamos tabelas: só lemos o Parquet direto do Volume para
# MAGIC entender os dados antes de desenhar a camada bronze.
# MAGIC
# MAGIC Pré-requisitos:
# MAGIC 1. Ter rodado `databricks/setup/01_create_objects.sql`
# MAGIC 2. Ter enviado `RDMG2401.parquet` para `/Volumes/<catalogo>/landing/datasus/sih/rd/`

# COMMAND ----------

# Na Free Edition, se não deu para criar o catálogo `saude_mental`, troque para `workspace`.
dbutils.widgets.text("catalogo", "saude_mental")
CATALOGO = dbutils.widgets.get("catalogo")

CAMINHO_SIH_RD = f"/Volumes/{CATALOGO}/landing/datasus/sih/rd/"
display(dbutils.fs.ls(CAMINHO_SIH_RD))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Leitura
# MAGIC Apontamos para a **pasta**, não para o arquivo: o Spark lê todos os Parquet dela.
# MAGIC Quando subirmos mais meses, este mesmo código já os inclui.

# COMMAND ----------

from pyspark.sql import functions as F

df = spark.read.parquet(CAMINHO_SIH_RD)

print(f"Linhas: {df.count():,}")
print(f"Colunas: {len(df.columns)}")

# COMMAND ----------

# MAGIC %md
# MAGIC ## Schema
# MAGIC Repare que tudo vem como `string` (é assim que o DBC original guarda os campos).
# MAGIC Converter tipos (datas, inteiros, valores) é trabalho da camada silver.

# COMMAND ----------

df.printSchema()

# COMMAND ----------

# MAGIC %md
# MAGIC ## Amostra das colunas que vamos usar
# MAGIC | Coluna | Significado |
# MAGIC |---|---|
# MAGIC | `N_AIH` | Número da AIH (autorização de internação) |
# MAGIC | `DIAG_PRINC` | CID-10 do diagnóstico principal (sem ponto, ex.: `F200`) |
# MAGIC | `MUNIC_RES` | Município de residência do paciente (IBGE, 6 dígitos) |
# MAGIC | `MUNIC_MOV` | Município do estabelecimento que internou (IBGE, 6 dígitos) |
# MAGIC | `DT_INTER` | Data de internação (`AAAAMMDD`) |
# MAGIC | `IDENT` | Tipo de AIH: 1 = principal, 5 = continuação (longa permanência) |
# MAGIC | `DIAS_PERM` | Dias de permanência |

# COMMAND ----------

COLUNAS = ["N_AIH", "DIAG_PRINC", "MUNIC_RES", "MUNIC_MOV", "DT_INTER", "IDENT", "DIAS_PERM"]
display(df.select(COLUNAS).limit(20))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Tipos de AIH (IDENT)
# MAGIC AIHs de continuação (`IDENT = 5`) repetem o mesmo paciente/internação em outra
# MAGIC competência. Contar linhas sem tratar isso superestima internações; a deduplicação
# MAGIC por `N_AIH` fica para a silver.

# COMMAND ----------

display(df.groupBy("IDENT").count().orderBy("IDENT"))

# COMMAND ----------

# MAGIC %md
# MAGIC ## Top CIDs do capítulo V (F00–F99: transtornos mentais e comportamentais)
# MAGIC Como o CID vem sem ponto (`F200` = F20.0), basta filtrar quem começa com `F`.
# MAGIC Mostramos por subcategoria (4 caracteres) e por categoria (3 caracteres, ex.: F20).

# COMMAND ----------

df_f = df.filter(F.col("DIAG_PRINC").startswith("F"))
print(f"Internações com diagnóstico principal F00–F99: {df_f.count():,}")

display(
    df_f.groupBy("DIAG_PRINC")
    .count()
    .orderBy(F.desc("count"))
    .limit(20)
)

# COMMAND ----------

display(
    df_f.withColumn("CID_CATEGORIA", F.substring("DIAG_PRINC", 1, 3))
    .groupBy("CID_CATEGORIA")
    .count()
    .orderBy(F.desc("count"))
    .limit(20)
)
