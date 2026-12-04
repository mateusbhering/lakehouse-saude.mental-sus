-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 05 - Gold: internações F e taxa por 100 mil habitantes
-- MAGIC
-- MAGIC Responde à pergunta do MVP: **quantas internações por transtorno mental (F00–F99) os
-- MAGIC moradores de cada município de MG tiveram, e quanto isso representa para o tamanho da
-- MAGIC população?**
-- MAGIC
-- MAGIC Duas tabelas:
-- MAGIC
-- MAGIC | Tabela | Grão | Para quê |
-- MAGIC |---|---|---|
-- MAGIC | `gold.internacoes_f_municipio_mes` | mês × município × categoria CID | séries mensais, detalhamento por diagnóstico |
-- MAGIC | `gold.taxa_internacao_f_municipio_ano` | ano × município (todos os 853) | comparar municípios de tamanhos diferentes |
-- MAGIC
-- MAGIC Decisões:
-- MAGIC - **Município de residência** (`munic_res`), não onde o paciente foi internado: medimos a
-- MAGIC   população de cada município, mesmo que ela seja atendida em outra cidade.
-- MAGIC - **Só residentes de MG** (código IBGE começa com `31`).
-- MAGIC - **Mês = competência** (mês em que a AIH foi processada), como no TabNet.
-- MAGIC - **Taxa = internações ÷ população × 100 mil**, com a estimativa do IBGE do mesmo ano.
-- MAGIC - Pré-requisitos: pipeline `silver_sih` (silver) e notebook 04 (referência IBGE).

-- COMMAND ----------

USE CATALOG saude_mental;

-- COMMAND ----------

CREATE OR REPLACE TABLE gold.internacoes_f_municipio_mes
COMMENT 'Internações F00-F99 de residentes de MG por mês (competência), município de residência e categoria CID'
AS
SELECT
  i.competencia,
  i.munic_res_ibge7              AS cod_ibge7,
  m.municipio,
  m.regiao_intermediaria,
  m.populacao,
  i.cid_categoria,
  count(*)                       AS internacoes,
  sum(i.dias_permanencia)        AS dias_permanencia_total,
  count_if(i.obito_hospitalar)   AS obitos_hospitalares
FROM silver.internacoes_saude_mental AS i
LEFT JOIN silver.ref_municipios_mg AS m
  ON  m.cod_ibge7     = i.munic_res_ibge7
  AND m.ano_populacao = year(i.competencia)
WHERE i.munic_res_ibge6 LIKE '31%'
GROUP BY ALL;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC A tabela anual parte da **referência** (`LEFT JOIN` a partir dos municípios), para que
-- MAGIC municípios sem nenhuma internação apareçam com 0, em vez de sumirem.

-- COMMAND ----------

CREATE OR REPLACE TABLE gold.taxa_internacao_f_municipio_ano
COMMENT 'Taxa anual de internação F00-F99 por 100 mil habitantes, por município de residência (MG)'
AS
WITH internacoes_ano AS (
  SELECT year(competencia) AS ano, cod_ibge7, sum(internacoes) AS internacoes
  FROM gold.internacoes_f_municipio_mes
  GROUP BY ALL
)
SELECT
  m.ano_populacao                                        AS ano,
  m.cod_ibge7,
  m.cod_ibge6,
  m.municipio,
  m.regiao_imediata,
  m.regiao_intermediaria,
  m.populacao,
  coalesce(i.internacoes, 0)                             AS internacoes,
  round(coalesce(i.internacoes, 0) / m.populacao * 1e5, 1) AS taxa_100mil
FROM silver.ref_municipios_mg AS m
LEFT JOIN internacoes_ano AS i
  ON  i.cod_ibge7 = m.cod_ibge7
  AND i.ano       = m.ano_populacao;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Conferência
-- MAGIC Esperado para 2025: **27.087** internações, **853** municípios na tabela de taxa, e uma
-- MAGIC taxa de MG em torno de **127 por 100 mil**.

-- COMMAND ----------

SELECT
  ano,
  count(*)                                         AS municipios,
  sum(internacoes)                                 AS internacoes,
  count_if(internacoes = 0)                        AS municipios_sem_internacao,
  round(sum(internacoes) / sum(populacao) * 1e5, 1) AS taxa_mg_100mil
FROM gold.taxa_internacao_f_municipio_ano
GROUP BY ano;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Visual 1: evolução mês a mês em MG
-- MAGIC No resultado: **+ → Visualization → Line** (X = `competencia`, Y = `internacoes`).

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
-- MAGIC ## Visual 3: taxa por região intermediária
-- MAGIC Agrupar municípios em regiões suaviza o "sobe e desce" dos municípios pequenos, onde
-- MAGIC poucas internações já mudam muito a taxa. Sugestão: **Bar** ordenado pela taxa.

-- COMMAND ----------

SELECT
  regiao_intermediaria,
  sum(populacao)                                    AS populacao,
  sum(internacoes)                                  AS internacoes,
  round(sum(internacoes) / sum(populacao) * 1e5, 1) AS taxa_100mil
FROM gold.taxa_internacao_f_municipio_ano
GROUP BY regiao_intermediaria
ORDER BY taxa_100mil DESC;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Visual 4: municípios com 100 mil habitantes ou mais
-- MAGIC Contagem absoluta favorece cidades grandes; a taxa compara de igual para igual. O corte
-- MAGIC de 100 mil habitantes evita que um município de 3 mil pessoas com 10 internações apareça no topo.

-- COMMAND ----------

SELECT municipio, populacao, internacoes, taxa_100mil
FROM gold.taxa_internacao_f_municipio_ano
WHERE populacao >= 100000
ORDER BY taxa_100mil DESC;
