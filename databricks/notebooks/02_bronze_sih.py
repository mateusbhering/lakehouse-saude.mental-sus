# Databricks notebook source
# MAGIC %md
# MAGIC # 02 - Bronze: SIH-RD com Auto Loader
# MAGIC
# MAGIC Lê os Parquet do Volume (`landing/datasus/sih/rd/`) e grava a tabela Delta
# MAGIC `bronze.sih_rd`, **sem transformar os dados**: todas as colunas continuam como texto,
# MAGIC iguais à fonte. Só acrescentamos 3 colunas de metadados:
# MAGIC
# MAGIC | Coluna | O que é |
# MAGIC |---|---|
# MAGIC | `_arquivo_origem` | caminho do arquivo de onde a linha veio (rastreabilidade) |
# MAGIC | `_ingerido_em` | quando a linha entrou na bronze |
# MAGIC | `_competencia` | mês de referência (1º dia do mês), tirado do nome do arquivo `RDMGaamm` |
# MAGIC
# MAGIC **Por que Auto Loader?** Ele guarda num *checkpoint* quais arquivos já leu. Rodando de
# MAGIC novo, processa **só os arquivos novos** do Volume. Assim, subir um mês novo e rodar este
# MAGIC notebook basta para atualizar a bronze, sem duplicar nada.
# MAGIC
# MAGIC **Por que `availableNow`?** O Auto Loader é um *stream*. Com `trigger(availableNow=True)`
# MAGIC ele processa tudo o que há de novo e **para** (modo lote). É o único modo no compute
# MAGIC serverless da Free Edition, e é o que faz sentido para dados mensais.

# COMMAND ----------

from pyspark.sql import functions as F

dbutils.widgets.text("catalogo", "saude_mental")
CATALOGO = dbutils.widgets.get("catalogo")

ORIGEM = f"/Volumes/{CATALOGO}/landing/datasus/sih/rd/"
TABELA = f"{CATALOGO}.bronze.sih_rd"
# O checkpoint (o "caderninho" do Auto Loader) também precisa morar num Volume.
CHECKPOINT = f"/Volumes/{CATALOGO}/bronze/checkpoints/sih_rd"

spark.sql(f"CREATE VOLUME IF NOT EXISTS {CATALOGO}.bronze.checkpoints")

# COMMAND ----------

# MAGIC %md
# MAGIC ## Leitura (stream)
# MAGIC - `cloudFiles.format = parquet`: o tipo de arquivo da origem.
# MAGIC - `cloudFiles.schemaLocation`: onde o Auto Loader salva o schema que descobriu.
# MAGIC - `schemaEvolutionMode = addNewColumns`: os arquivos a partir de mar/2025 têm uma
# MAGIC   coluna nova (`FONTE_ORC`). Se uma coluna nova aparecer num arquivo **futuro**, o stream
# MAGIC   para com erro avisando; é só rodar de novo que ele segue com a coluna incluída.
# MAGIC - `_metadata`: coluna "escondida" que o Spark oferece com informações do arquivo lido.

# COMMAND ----------

nome_arquivo = F.col("_metadata.file_name")
padrao = r"RD[A-Z]{2}(\d{2})(\d{2})"

df_stream = (
    spark.readStream.format("cloudFiles")
    .option("cloudFiles.format", "parquet")
    .option("cloudFiles.schemaLocation", f"{CHECKPOINT}/schema")
    .option("cloudFiles.schemaEvolutionMode", "addNewColumns")
    .load(ORIGEM)
    .withColumn("_arquivo_origem", F.col("_metadata.file_path"))
    .withColumn("_ingerido_em", F.current_timestamp())
    .withColumn(
        "_competencia",
        F.to_date(
            F.concat(
                F.lit("20"), F.regexp_extract(nome_arquivo, padrao, 1),
                F.lit("-"), F.regexp_extract(nome_arquivo, padrao, 2),
                F.lit("-01"),
            )
        ),
    )
)

# COMMAND ----------

# MAGIC %md
# MAGIC ## Escrita na tabela Delta
# MAGIC `mergeSchema` deixa a tabela ganhar colunas novas junto com o stream.

# COMMAND ----------

consulta = (
    df_stream.writeStream
    .option("checkpointLocation", f"{CHECKPOINT}/stream")
    .option("mergeSchema", "true")
    .trigger(availableNow=True)
    .toTable(TABELA)
)
consulta.awaitTermination()

progresso = consulta.recentProgress
linhas_novas = sum(p["numInputRows"] for p in progresso) if progresso else 0
print(f"Linhas novas nesta execução: {linhas_novas:,}")

# COMMAND ----------

# MAGIC %md
# MAGIC ## Conferência
# MAGIC Esperado para 2025: **1.598.728 linhas**, 12 competências.
# MAGIC Rode o notebook de novo: "Linhas novas" deve dar **0** (o checkpoint lembra o que já foi lido).

# COMMAND ----------

display(
    spark.table(TABELA)
    .groupBy("_competencia", "_arquivo_origem")
    .agg(
        F.count("*").alias("linhas"),
        F.count("FONTE_ORC").alias("linhas_com_FONTE_ORC"),
    )
    .orderBy("_competencia")
)

# COMMAND ----------

print(f"Total na bronze: {spark.table(TABELA).count():,} linhas")
