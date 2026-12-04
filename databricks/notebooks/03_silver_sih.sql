-- Databricks notebook source
-- MAGIC %md
-- MAGIC # 03 - Silver: internações por transtorno mental
-- MAGIC
-- MAGIC A partir da `bronze.sih_rd`, cria `silver.internacoes_saude_mental`: **uma linha por
-- MAGIC internação** com diagnóstico principal no capítulo V da CID-10 (F00–F99), já com tipos.
-- MAGIC
-- MAGIC Regras (MVP):
-- MAGIC 1. **Só `IDENT = '1'`** (AIH principal). As AIHs de continuação (`IDENT = '5'`, longa
-- MAGIC    permanência) repetem a mesma internação em outra competência. É o mesmo critério do
-- MAGIC    TabNet/DATASUS para contar "internações". Com isso, cada `N_AIH` aparece uma vez; o
-- MAGIC    `QUALIFY` abaixo é só uma garantia.
-- MAGIC 2. **Só CID começando com `F`.**
-- MAGIC 3. **Tipos:** datas `AAAAMMDD` → `DATE`, números → `INT`, códigos ficam texto.
-- MAGIC 4. **Município com 7 dígitos.** O SIH usa o código IBGE de 6 dígitos; a função
-- MAGIC    `silver.municipio_ibge7` (criada em `setup/01_create_objects.sql`) acrescenta o
-- MAGIC    dígito verificador. Mantemos os dois: o de 6 para conferir com a fonte, o de 7 para
-- MAGIC    juntar com IBGE, SIM e CNES.
-- MAGIC
-- MAGIC A tabela é recriada inteira a cada execução (`CREATE OR REPLACE`): simples e suficiente
-- MAGIC para ~1,6 milhão de linhas. Na próxima versão, isto vira um pipeline Lakeflow (DLT) com
-- MAGIC expectations.
-- MAGIC
-- MAGIC > Free Edition sem catálogo próprio? Troque `saude_mental` por `workspace` na célula abaixo.

-- COMMAND ----------

USE CATALOG saude_mental;

-- COMMAND ----------

CREATE OR REPLACE TABLE silver.internacoes_saude_mental
COMMENT 'Internações SIH-RD com diagnóstico principal F00-F99, 1 linha por AIH (IDENT=1)'
AS
SELECT
  N_AIH                                              AS n_aih,
  _competencia                                       AS competencia,
  DIAG_PRINC                                         AS cid_principal,
  substr(DIAG_PRINC, 1, 3)                           AS cid_categoria,
  MUNIC_RES                                          AS munic_res_ibge6,  -- residência do paciente
  silver.municipio_ibge7(MUNIC_RES)                  AS munic_res_ibge7,
  MUNIC_MOV                                          AS munic_mov_ibge6,  -- onde foi internado
  silver.municipio_ibge7(MUNIC_MOV)                  AS munic_mov_ibge7,
  CNES                                               AS cnes_estabelecimento,
  to_date(DT_INTER, 'yyyyMMdd')                      AS dt_internacao,
  to_date(DT_SAIDA, 'yyyyMMdd')                      AS dt_saida,
  try_cast(DIAS_PERM AS INT)                         AS dias_permanencia,
  CASE SEXO WHEN '1' THEN 'M' WHEN '3' THEN 'F' END  AS sexo,
  -- IDADE vem com a unidade em COD_IDADE: 2 = dias, 3 = meses, 4 = anos, 5 = anos + 100
  CASE COD_IDADE
    WHEN '4' THEN try_cast(IDADE AS INT)
    WHEN '5' THEN 100 + try_cast(IDADE AS INT)
    ELSE 0
  END                                                AS idade_anos,
  MORTE = '1'                                        AS obito_hospitalar,
  _arquivo_origem                                    AS arquivo_origem
FROM bronze.sih_rd
WHERE IDENT = '1'
  AND DIAG_PRINC LIKE 'F%'
QUALIFY row_number() OVER (PARTITION BY N_AIH ORDER BY _competencia) = 1;

-- COMMAND ----------

-- MAGIC %md
-- MAGIC ## Conferência
-- MAGIC Esperado para 2025: **27.280** internações, nenhum `n_aih` repetido, nenhuma data nula
-- MAGIC e nenhum município sem código de 7 dígitos.

-- COMMAND ----------

SELECT
  count(*)                                  AS internacoes,
  count(DISTINCT n_aih)                     AS aihs_distintas,
  count_if(dt_internacao IS NULL)           AS dt_internacao_nula,
  count_if(NOT munic_res_ibge6 LIKE '31%')  AS residentes_fora_de_mg,
  count_if(munic_res_ibge7 IS NULL)         AS munic_res_sem_ibge7,
  count_if(munic_mov_ibge7 IS NULL)         AS munic_mov_sem_ibge7,
  min(competencia)                          AS primeira_competencia,
  max(competencia)                          AS ultima_competencia
FROM silver.internacoes_saude_mental;

-- COMMAND ----------

SELECT * FROM silver.internacoes_saude_mental LIMIT 20;
