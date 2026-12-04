-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 06 - Gold: rede de atenção psicossocial × internações
-- MAGIC
-- MAGIC Responde à pergunta da semana 4: **as regiões com mais internações por transtorno
-- MAGIC mental têm menos CAPS, mais leitos psiquiátricos, ou nenhum dos dois?**
-- MAGIC
-- MAGIC | Tabela | Grão | Para quê |
-- MAGIC |---|---|---|
-- MAGIC | `gold.rede_saude_mental_municipio` | ano × município (todos os 853) | CAPS, cobertura, leitos, evasão e taxa lado a lado |
-- MAGIC | `gold.rede_saude_mental_regiao` | ano × região intermediária | o mesmo, somado por região (onde as taxas oscilam menos) |
-- MAGIC
-- MAGIC Definições:
-- MAGIC - **Rede = retrato de dezembro** (a última competência do CNES no ano). O CNES é um
-- MAGIC   cadastro: cada mês mostra a rede como estava, não o que aconteceu no mês.
-- MAGIC - **Cobertura de CAPS por 100 mil hab.** = soma dos pesos (CAPS I 0,5; II, AD e infantil
-- MAGIC   1,0; III, AD III e AD IV 1,5) × 100 mil ÷ população. Só CAPS habilitados. O Ministério da
-- MAGIC   Saúde considera **acima de 0,70** muito boa. Num município pequeno um único CAPS I já dá
-- MAGIC   um número alto; compare regiões.
-- MAGIC - **Leitos psiquiátricos SUS por 100 mil hab.**: psiquiatria + saúde mental em hospital
-- MAGIC   geral + hospital-dia, só os do SUS, no município do hospital. Acolhimento noturno de
-- MAGIC   CAPS fica à parte (não é leito hospitalar).
-- MAGIC - **Evasão**: internações de residentes do município feitas **em outro município**
-- MAGIC   (`munic_res` ≠ `munic_mov`). **Recebidas**: internações feitas no município de pacientes
-- MAGIC   que moram em outro. Juntas, mostram quem é polo e quem depende de fora.
-- MAGIC - **Internações em hospital sem leito de saúde mental**: feitas num estabelecimento
-- MAGIC   (CNES da AIH) sem nenhum leito de psiquiatria, saúde mental ou hospital-dia; em geral
-- MAGIC   leito clínico de hospital geral. Contadas no município do hospital.
-- MAGIC - Pré-requisitos: pipelines `silver_sih` e `cnes`, notebooks 04 e 05.

-- COMMAND ----------

USE CATALOG saude_mental;

-- COMMAND ----------

CREATE OR REPLACE TABLE gold.rede_saude_mental_municipio
COMMENT 'Rede de saúde mental (CAPS, leitos) e internações F00-F99 por município de MG e ano'
AS
WITH competencia_rede AS (
  -- retrato da rede: última competência do CNES em cada ano
  SELECT year(competencia) AS ano, max(competencia) AS competencia
  FROM silver.caps
  GROUP BY ALL
),
caps AS (
  SELECT
    r.ano,
    c.munic_ibge7,
    count_if(c.habilitado)                          AS caps_habilitados,
    count_if(c.modalidade = 'CAPS I')               AS caps_i,
    count_if(c.modalidade = 'CAPS II')              AS caps_ii,
    count_if(c.modalidade = 'CAPS III')             AS caps_iii,
    count_if(c.modalidade LIKE 'CAPS AD%')          AS caps_ad,
    count_if(c.modalidade = 'CAPS infantil')        AS caps_infantil,
    count_if(NOT c.habilitado)                      AS caps_sem_habilitacao,
    sum(c.peso_cobertura)                           AS caps_ponderados
  FROM silver.caps AS c
  JOIN competencia_rede AS r USING (competencia)
  GROUP BY ALL
),
leitos AS (
  SELECT
    r.ano,
    l.munic_ibge7,
    sum(IF(l.leito_hospitalar, l.qt_sus, 0))        AS leitos_psiq_sus,
    sum(IF(l.leito_hospitalar, l.qt_existente, 0))  AS leitos_psiq_existentes,
    sum(IF(l.tipo_leito = 'Psiquiatria', l.qt_sus, 0)) AS leitos_hosp_psiquiatrico_sus,
    sum(IF(NOT l.leito_hospitalar, l.qt_sus, 0))    AS leitos_acolhimento_noturno
  FROM silver.leitos_saude_mental AS l
  JOIN competencia_rede AS r USING (competencia)
  GROUP BY ALL
),
-- internações de residentes de MG: por município de residência e por município do hospital
residentes AS (
  SELECT
    year(competencia)                               AS ano,
    munic_res_ibge7                                 AS munic_ibge7,
    count_if(munic_mov_ibge7 <> munic_res_ibge7)    AS internacoes_fora_do_municipio
  FROM silver.internacoes_saude_mental
  WHERE munic_res_ibge6 LIKE '31%'
  GROUP BY ALL
),
-- hospitais com algum leito hospitalar de saúde mental (SUS ou não) no retrato de dezembro
hospitais_com_leito AS (
  SELECT DISTINCT r.ano, l.cnes
  FROM silver.leitos_saude_mental AS l
  JOIN competencia_rede AS r USING (competencia)
  WHERE l.leito_hospitalar AND l.qt_existente > 0
),
hospitais AS (
  SELECT
    year(i.competencia)                                 AS ano,
    i.munic_mov_ibge7                                   AS munic_ibge7,
    count(*)                                            AS internacoes_realizadas,
    count_if(i.munic_res_ibge7 <> i.munic_mov_ibge7)    AS internacoes_recebidas_de_fora,
    count_if(h.cnes IS NULL)                            AS internacoes_em_hospital_sem_leito_sm
  FROM silver.internacoes_saude_mental AS i
  LEFT JOIN hospitais_com_leito AS h
    ON h.cnes = i.cnes_estabelecimento AND h.ano = year(i.competencia)
  WHERE i.munic_res_ibge6 LIKE '31%'
  GROUP BY ALL
)
SELECT
  t.ano,
  t.cod_ibge7,
  t.municipio,
  t.regiao_imediata,
  t.regiao_intermediaria,
  t.populacao,
  -- internações (por residência) e taxa, da gold do notebook 05
  t.internacoes,
  t.taxa_100mil,
  -- CAPS
  coalesce(c.caps_habilitados, 0)                   AS caps_habilitados,
  coalesce(c.caps_i, 0)                             AS caps_i,
  coalesce(c.caps_ii, 0)                            AS caps_ii,
  coalesce(c.caps_iii, 0)                           AS caps_iii,
  coalesce(c.caps_ad, 0)                            AS caps_ad,
  coalesce(c.caps_infantil, 0)                      AS caps_infantil,
  coalesce(c.caps_sem_habilitacao, 0)               AS caps_sem_habilitacao,
  coalesce(c.caps_ponderados, 0)                    AS caps_ponderados,
  round(coalesce(c.caps_ponderados, 0) / t.populacao * 1e5, 2) AS cobertura_caps_100mil,
  -- leitos (no município do hospital)
  coalesce(l.leitos_psiq_sus, 0)                    AS leitos_psiq_sus,
  coalesce(l.leitos_psiq_existentes, 0)             AS leitos_psiq_existentes,
  coalesce(l.leitos_hosp_psiquiatrico_sus, 0)       AS leitos_hosp_psiquiatrico_sus,
  coalesce(l.leitos_acolhimento_noturno, 0)         AS leitos_acolhimento_noturno,
  round(coalesce(l.leitos_psiq_sus, 0) / t.populacao * 1e5, 1) AS leitos_psiq_sus_100mil,
  -- fluxo de pacientes
  coalesce(r.internacoes_fora_do_municipio, 0)      AS internacoes_fora_do_municipio,
  round(coalesce(r.internacoes_fora_do_municipio, 0) / nullif(t.internacoes, 0) * 100, 1) AS pct_internados_fora,
  coalesce(h.internacoes_realizadas, 0)             AS internacoes_realizadas,
  coalesce(h.internacoes_recebidas_de_fora, 0)      AS internacoes_recebidas_de_fora,
  coalesce(h.internacoes_em_hospital_sem_leito_sm, 0) AS internacoes_em_hospital_sem_leito_sm
FROM gold.taxa_internacao_f_municipio_ano AS t
LEFT JOIN caps      AS c ON c.munic_ibge7 = t.cod_ibge7 AND c.ano = t.ano
LEFT JOIN leitos    AS l ON l.munic_ibge7 = t.cod_ibge7 AND l.ano = t.ano
LEFT JOIN residentes AS r ON r.munic_ibge7 = t.cod_ibge7 AND r.ano = t.ano
LEFT JOIN hospitais AS h ON h.munic_ibge7 = t.cod_ibge7 AND h.ano = t.ano;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC Por região, as razões são recalculadas a partir das somas (e não pela média das razões
-- MAGIC dos municípios). A evasão aqui é **para fora da região**: um morador de um município
-- MAGIC internado em outro da mesma região conta como atendido dentro dela.

-- COMMAND ----------

CREATE OR REPLACE TABLE gold.rede_saude_mental_regiao
COMMENT 'Rede de saúde mental e internações F00-F99 por região intermediária de MG e ano'
AS
WITH regiao_de AS (
  SELECT cod_ibge7, regiao_intermediaria FROM silver.ref_municipios_mg
),
fluxo AS (
  -- internações de residentes de MG feitas fora da região de residência
  SELECT
    year(i.competencia)                                       AS ano,
    rr.regiao_intermediaria,
    count_if(rm.regiao_intermediaria IS DISTINCT FROM rr.regiao_intermediaria) AS internacoes_fora_da_regiao
  FROM silver.internacoes_saude_mental AS i
  JOIN regiao_de AS rr ON rr.cod_ibge7 = i.munic_res_ibge7
  LEFT JOIN regiao_de AS rm ON rm.cod_ibge7 = i.munic_mov_ibge7
  GROUP BY ALL
)
SELECT
  m.ano,
  m.regiao_intermediaria,
  count(*)                                                    AS municipios,
  count_if(m.caps_habilitados > 0)                            AS municipios_com_caps,
  sum(m.populacao)                                            AS populacao,
  sum(m.internacoes)                                          AS internacoes,
  round(sum(m.internacoes) / sum(m.populacao) * 1e5, 1)       AS taxa_100mil,
  sum(m.caps_habilitados)                                     AS caps_habilitados,
  sum(m.caps_sem_habilitacao)                                 AS caps_sem_habilitacao,
  sum(m.caps_ponderados)                                      AS caps_ponderados,
  round(sum(m.caps_ponderados) / sum(m.populacao) * 1e5, 2)   AS cobertura_caps_100mil,
  sum(m.internacoes_em_hospital_sem_leito_sm)                 AS internacoes_em_hospital_sem_leito_sm,
  sum(m.leitos_psiq_sus)                                      AS leitos_psiq_sus,
  round(sum(m.leitos_psiq_sus) / sum(m.populacao) * 1e5, 1)   AS leitos_psiq_sus_100mil,
  first(f.internacoes_fora_da_regiao)                         AS internacoes_fora_da_regiao,
  round(first(f.internacoes_fora_da_regiao) / sum(m.internacoes) * 100, 1) AS pct_internados_fora_da_regiao
FROM gold.rede_saude_mental_municipio AS m
LEFT JOIN fluxo AS f ON f.regiao_intermediaria = m.regiao_intermediaria AND f.ano = m.ano
GROUP BY m.ano, m.regiao_intermediaria;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Conferência
-- MAGIC Esperado para 2025: **853** municípios, **409** CAPS habilitados (74 sem habilitação),
-- MAGIC cobertura de MG em torno de **1,5 CAPS por 100 mil**, **845** leitos psiquiátricos SUS
-- MAGIC as mesmas **27.087** internações da gold do notebook 05, **26,9%** delas fora do
-- MAGIC município de residência e **3.709** em hospital sem leito de saúde mental.

-- COMMAND ----------

SELECT
  ano,
  count(*)                                                    AS municipios,
  sum(caps_habilitados)                                       AS caps_habilitados,
  sum(caps_sem_habilitacao)                                   AS caps_sem_habilitacao,
  round(sum(caps_ponderados) / sum(populacao) * 1e5, 2)       AS cobertura_mg,
  sum(leitos_psiq_sus)                                        AS leitos_psiq_sus,
  sum(internacoes)                                            AS internacoes,
  sum(internacoes_fora_do_municipio)                          AS internados_fora_do_municipio,
  round(sum(internacoes_fora_do_municipio) / sum(internacoes) * 100, 1) AS pct_fora,
  sum(internacoes_em_hospital_sem_leito_sm)                   AS em_hospital_sem_leito_sm
FROM gold.rede_saude_mental_municipio
GROUP BY ano;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Visual 1: cobertura de CAPS × taxa de internação, por região
-- MAGIC Sugestão: **Scatter** (X = `cobertura_caps_100mil`, Y = `taxa_100mil`, rótulo = região).

-- COMMAND ----------

SELECT regiao_intermediaria, cobertura_caps_100mil, leitos_psiq_sus_100mil, taxa_100mil,
       pct_internados_fora_da_regiao
FROM gold.rede_saude_mental_regiao
ORDER BY taxa_100mil DESC;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Visual 2: polos de internação
-- MAGIC Municípios que mais internam pacientes de outras cidades.

-- COMMAND ----------

SELECT municipio, regiao_intermediaria, internacoes_realizadas, internacoes_recebidas_de_fora,
       leitos_psiq_sus, leitos_hosp_psiquiatrico_sus
FROM gold.rede_saude_mental_municipio
ORDER BY internacoes_recebidas_de_fora DESC
LIMIT 15;
