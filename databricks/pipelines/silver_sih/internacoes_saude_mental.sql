-- =====================================================================
-- silver.internacoes_saude_mental (pipeline Lakeflow "silver_sih")
--
-- Uma linha por internação com diagnóstico principal no capítulo V da CID-10 (F00–F99),
-- a partir da bronze.sih_rd. Substitui o antigo notebook 03_silver_sih.sql, agora com
-- expectations (regras de qualidade medidas a cada execução).
--
-- Regras de transformação (iguais às do notebook):
-- 1. Só IDENT = '1' (AIH principal). As AIHs de continuação (IDENT = '5', longa
--    permanência) repetem a internação em outra competência. É o critério do TabNet;
--    o QUALIFY é só uma garantia de 1 linha por N_AIH.
-- 2. Só CID começando com F.
-- 3. Tipos: datas AAAAMMDD → DATE, números → INT, códigos ficam texto.
-- 4. Município com 6 e 7 dígitos (função silver.municipio_ibge7, do setup).
--
-- Expectations: o que cada uma faz quando a linha não passa
-- - FAIL UPDATE: a execução falha e nada é gravado. Para o que nunca pode acontecer.
-- - DROP ROW: a linha é descartada e contada. Para registro que não dá para usar.
-- - (sem ação): a linha é mantida e contada. Para medir problemas sem perder dado.
-- As contagens ficam na aba "Data quality" do pipeline e no event log.
--
-- ${catalogo} vem da configuração do pipeline (databricks/resources/silver_sih.pipeline.yml).
-- Fora do próprio pipeline (função e bronze), o nome precisa do catálogo: a sessão do
-- pipeline não resolve nomes de 2 partes pelo catálogo de destino.
--
-- É uma materialized view: a deduplicação olha a tabela inteira, então a silver é
-- recalculada a partir da bronze (que continua no Auto Loader, notebook 02).
-- =====================================================================

CREATE OR REFRESH MATERIALIZED VIEW internacoes_saude_mental (
  -- chave da internação: sem ela, não há como deduplicar nem contar
  CONSTRAINT aih_informada        EXPECT (n_aih IS NOT NULL) ON VIOLATION FAIL UPDATE,

  -- registros inutilizáveis para a taxa
  CONSTRAINT cid_valido           EXPECT (cid_principal RLIKE '^F[0-9]{2}[0-9X]?$') ON VIOLATION DROP ROW,
  CONSTRAINT residencia_valida    EXPECT (munic_res_ibge7 IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT hospital_em_mg       EXPECT (munic_mov_ibge6 LIKE '31%') ON VIOLATION DROP ROW,
  CONSTRAINT data_internacao      EXPECT (dt_internacao IS NOT NULL) ON VIOLATION DROP ROW,

  -- coerência: mede, mas mantém a linha
  CONSTRAINT saida_apos_entrada   EXPECT (dt_saida >= dt_internacao),
  CONSTRAINT dias_nao_negativos   EXPECT (dias_permanencia >= 0),
  CONSTRAINT dias_batem_com_datas EXPECT (dias_permanencia = datediff(dt_saida, dt_internacao)),
  CONSTRAINT idade_plausivel      EXPECT (idade_anos BETWEEN 0 AND 120),
  CONSTRAINT sexo_informado       EXPECT (sexo IS NOT NULL)
)
COMMENT 'Internações SIH-RD com diagnóstico principal F00-F99, 1 linha por AIH (IDENT=1)'
AS
SELECT
  N_AIH                                              AS n_aih,
  _competencia                                       AS competencia,
  DIAG_PRINC                                         AS cid_principal,
  substr(DIAG_PRINC, 1, 3)                           AS cid_categoria,
  MUNIC_RES                                          AS munic_res_ibge6,  -- residência do paciente
  ${catalogo}.silver.municipio_ibge7(MUNIC_RES)      AS munic_res_ibge7,
  MUNIC_MOV                                          AS munic_mov_ibge6,  -- onde foi internado
  ${catalogo}.silver.municipio_ibge7(MUNIC_MOV)      AS munic_mov_ibge7,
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
FROM ${catalogo}.bronze.sih_rd
WHERE IDENT = '1'
  AND DIAG_PRINC LIKE 'F%'
QUALIFY row_number() OVER (PARTITION BY N_AIH ORDER BY _competencia) = 1;
