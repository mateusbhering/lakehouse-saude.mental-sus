-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 04 - Gold: internações F por município × mês
-- MAGIC
-- MAGIC Responde à pergunta do MVP: **quantas internações por transtorno mental (F00–F99) cada
-- MAGIC município de MG teve em cada mês?**
-- MAGIC
-- MAGIC Decisões:
-- MAGIC - **Município de residência** (`munic_res`), não onde o paciente foi internado: queremos
-- MAGIC   medir a população de cada município, mesmo que ela seja atendida em outra cidade.
-- MAGIC - **Só residentes de MG** (código IBGE começa com `31`). Moradores de outros estados
-- MAGIC   internados em MG ficam de fora.
-- MAGIC - **Mês = competência** (mês em que a AIH foi processada), como no TabNet. O mês da
-- MAGIC   internação em si pode ser anterior.
-- MAGIC - **Contagem, não taxa.** A taxa por 100 mil habitantes precisa da população do IBGE: é o
-- MAGIC   próximo passo depois do MVP.

-- COMMAND ----------

USE CATALOG saude_mental;

-- COMMAND ----------

CREATE OR REPLACE TABLE gold.internacoes_f_municipio_mes
COMMENT 'Internações F00-F99 de residentes de MG por município de residência, mês e categoria CID'
AS
SELECT
  competencia,
  munic_res_ibge6,
  cid_categoria,
  count(*)                       AS internacoes,
  sum(dias_permanencia)          AS dias_permanencia_total,
  count_if(obito_hospitalar)     AS obitos_hospitalares
FROM silver.internacoes_saude_mental
WHERE munic_res_ibge6 LIKE '31%'
GROUP BY competencia, munic_res_ibge6, cid_categoria;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Conferência
-- MAGIC Esperado para 2025: **27.087** internações no total.

-- COMMAND ----------

SELECT
  sum(internacoes)                    AS internacoes,
  count(DISTINCT munic_res_ibge6)     AS municipios_com_internacao,
  count(DISTINCT competencia)         AS meses
FROM gold.internacoes_f_municipio_mes;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Visual 1: evolução mês a mês em MG
-- MAGIC Dica: no resultado, clique em **+ → Visualization → Line** (X = `competencia`, Y = `internacoes`).

-- COMMAND ----------

SELECT competencia, sum(internacoes) AS internacoes
FROM gold.internacoes_f_municipio_mes
GROUP BY competencia
ORDER BY competencia;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Visual 2: principais grupos de diagnóstico no ano
-- MAGIC Sugestão: **Bar** (X = `internacoes`, Y = `cid_categoria`).

-- COMMAND ----------

SELECT cid_categoria, sum(internacoes) AS internacoes
FROM gold.internacoes_f_municipio_mes
GROUP BY cid_categoria
ORDER BY internacoes DESC
LIMIT 10;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Visual 3: top 10 municípios de residência no ano
-- MAGIC Por enquanto aparece só o código IBGE (6 dígitos; `310620` = Belo Horizonte). Os nomes
-- MAGIC chegam junto com a tabela de referência de municípios do IBGE, depois do MVP.
-- MAGIC Atenção: municípios grandes lideram por terem mais gente. Comparar de verdade exige a taxa.

-- COMMAND ----------

SELECT munic_res_ibge6, sum(internacoes) AS internacoes
FROM gold.internacoes_f_municipio_mes
GROUP BY munic_res_ibge6
ORDER BY internacoes DESC
LIMIT 10;
