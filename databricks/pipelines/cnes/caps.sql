-- =====================================================================
-- silver.caps: Centros de Atenção Psicossocial de MG, 1 linha por CAPS por competência.
--
-- Um CAPS entra por dois caminhos (FULL OUTER JOIN):
-- - tem habilitação de CAPS vigente no CNES HB (é o que o Ministério da Saúde financia e
--   o que conta no indicador de cobertura), ou
-- - está cadastrado no CNES ST com tipo de unidade 70 (Centro de Atenção Psicossocial),
--   mesmo sem habilitação (ex.: CAPS mantido só pelo município, ou aguardando habilitação).
--
-- Códigos de habilitação (tabela de habilitações do DATASUS, Tipo 1 Federal, e portarias):
--   0616 CAPS I · 0617 CAPS II · 0618 CAPS III · 0619 CAPS álcool e drogas (AD)
--   0620 CAPS infantil · 0635 CAPS AD III · 0637 CAPS AD IV
--
-- Peso no indicador de cobertura (CAPS por 100 mil hab.), pela população de referência do
-- Ministério: CAPS I atende ~50 mil (0,5), CAPS II, AD e infantil ~100 mil (1,0), CAPS III e
-- AD III ~150 mil (1,5). O CAPS AD IV (2017) não tem peso histórico no indicador; usamos 1,5,
-- como os outros CAPS 24 h. CAPS sem habilitação têm peso 0 (não entram na cobertura).
--
-- Habilitação vigente: CMPT_INI <= competência <= CMPT_FIM (999999 = sem data de fim).
-- =====================================================================

CREATE OR REFRESH MATERIALIZED VIEW caps (
  -- um CAPS com duas habilitações de CAPS ao mesmo tempo seria contado duas vezes
  CONSTRAINT uma_habilitacao_por_caps EXPECT (n_habilitacoes_caps <= 1) ON VIOLATION FAIL UPDATE,
  CONSTRAINT municipio_valido         EXPECT (munic_ibge7 IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT municipio_de_mg          EXPECT (munic_ibge6 LIKE '31%') ON VIOLATION DROP ROW,
  -- medem a rede, sem descartar nada:
  CONSTRAINT caps_habilitado          EXPECT (habilitado),
  CONSTRAINT cadastrado_como_caps     EXPECT (tp_unid = '70')
)
COMMENT 'CAPS de MG por competência: modalidade, habilitação federal e peso no indicador de cobertura'
AS
WITH habilitacoes AS (
  SELECT CNES, _competencia AS competencia, CODUFMUN, TP_UNID, SGRUPHAB
  FROM ${catalogo}.bronze.cnes_hb
  WHERE SGRUPHAB IN ('0616', '0617', '0618', '0619', '0620', '0635', '0637')
    AND CMPT_INI <= COMPETEN
    AND CMPT_FIM >= COMPETEN
),
cadastrados AS (
  SELECT CNES, _competencia AS competencia, CODUFMUN, TP_UNID
  FROM ${catalogo}.bronze.cnes_st
  WHERE TP_UNID = '70'
),
caps AS (
  SELECT
    coalesce(h.CNES, c.CNES)                 AS cnes,
    coalesce(h.competencia, c.competencia)   AS competencia,
    coalesce(c.CODUFMUN, h.CODUFMUN)         AS munic_ibge6,
    coalesce(c.TP_UNID, h.TP_UNID)           AS tp_unid,
    h.SGRUPHAB                               AS habilitacao
  FROM habilitacoes AS h
  FULL OUTER JOIN cadastrados AS c
    ON c.CNES = h.CNES AND c.competencia = h.competencia
)
SELECT
  cnes,
  competencia,
  munic_ibge6,
  ${catalogo}.silver.municipio_ibge7(munic_ibge6)   AS munic_ibge7,
  tp_unid,
  habilitacao,
  CASE habilitacao
    WHEN '0616' THEN 'CAPS I'
    WHEN '0617' THEN 'CAPS II'
    WHEN '0618' THEN 'CAPS III'
    WHEN '0619' THEN 'CAPS AD'
    WHEN '0620' THEN 'CAPS infantil'
    WHEN '0635' THEN 'CAPS AD III'
    WHEN '0637' THEN 'CAPS AD IV'
    ELSE 'Sem habilitação'
  END                                               AS modalidade,
  CAST(CASE habilitacao
    WHEN '0616' THEN 0.5
    WHEN '0617' THEN 1.0
    WHEN '0618' THEN 1.5
    WHEN '0619' THEN 1.0
    WHEN '0620' THEN 1.0
    WHEN '0635' THEN 1.5
    WHEN '0637' THEN 1.5
    ELSE 0
  END AS DECIMAL(2, 1))                             AS peso_cobertura,
  habilitacao IS NOT NULL                           AS habilitado,
  count(habilitacao) OVER (PARTITION BY cnes, competencia) AS n_habilitacoes_caps
FROM caps;
