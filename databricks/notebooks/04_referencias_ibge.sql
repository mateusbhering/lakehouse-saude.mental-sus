-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 04 - Referência: municípios de MG (IBGE)
-- MAGIC
-- MAGIC Cria `silver.ref_municipios_mg`: 1 linha por município, com código IBGE de 7 e de 6
-- MAGIC dígitos (o SIH usa 6), nome, região imediata/intermediária e população estimada.
-- MAGIC
-- MAGIC A origem é o Parquet gerado por `ingestion/download_ibge.py` e enviado para
-- MAGIC `/Volumes/saude_mental/landing/ibge/`.
-- MAGIC
-- MAGIC **Por que direto na silver, sem bronze?** É uma tabela pequena (853 linhas), que muda
-- MAGIC uma vez por ano e já chega limpa da API do IBGE. Uma bronze aqui só repetiria o arquivo.
-- MAGIC
-- MAGIC **`read_files`** é o jeito SQL de ler arquivos de um Volume (o "primo" em lote do Auto
-- MAGIC Loader).

-- COMMAND ----------

USE CATALOG saude_mental;

-- COMMAND ----------

CREATE OR REPLACE TABLE silver.ref_municipios_mg
COMMENT 'Municípios de MG (IBGE): códigos 7 e 6 dígitos, nome, regiões e população estimada'
AS
SELECT
  cod_ibge7,
  cod_ibge6,
  municipio,
  regiao_imediata,
  regiao_intermediaria,
  CAST(populacao AS BIGINT)    AS populacao,
  CAST(ano_populacao AS INT)   AS ano_populacao
FROM read_files('/Volumes/saude_mental/landing/ibge/', format => 'parquet');

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Conferência
-- MAGIC Esperado: **853** municípios, população de MG em 2025 de **21.393.441**, e a função
-- MAGIC `silver.municipio_ibge7` acertando o código de 7 dígitos de todos eles.

-- COMMAND ----------

SELECT
  ano_populacao,
  count(*)                                              AS municipios,
  count(DISTINCT cod_ibge6)                             AS codigos6_distintos,
  count_if(silver.municipio_ibge7(cod_ibge6) = cod_ibge7) AS ibge7_calculado_ok,
  sum(populacao)                                        AS populacao_mg
FROM silver.ref_municipios_mg
GROUP BY ano_populacao;

-- COMMAND ----------

SELECT * FROM silver.ref_municipios_mg ORDER BY populacao DESC LIMIT 10;
