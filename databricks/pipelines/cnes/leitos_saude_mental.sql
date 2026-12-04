-- =====================================================================
-- silver.leitos_saude_mental: leitos de saúde mental de MG, 1 linha por estabelecimento,
-- tipo de leito e competência.
--
-- Tipos (TP_LEITO/CODLEITO do CNES LT), conferidos com o TabNet do DATASUS (CNES, leitos
-- de internação, MG, dez/2025: as quantidades de cada especialidade batem com os códigos):
--   6/47  Psiquiatria (outras especialidades): leitos de hospital psiquiátrico
--   2/87  Saúde mental (clínicos): leitos de saúde mental em hospital geral
--   7/73  Hospital-dia saúde mental
--   6/84  Acolhimento noturno: leitos de CAPS 24 h, não são leitos hospitalares
--
-- qt_existente: todos os leitos; qt_sus: os disponíveis para o SUS. As internações do SIH
-- são do SUS, então a comparação com a taxa usa qt_sus.
-- =====================================================================

CREATE OR REFRESH MATERIALIZED VIEW leitos_saude_mental (
  CONSTRAINT municipio_valido      EXPECT (munic_ibge7 IS NOT NULL) ON VIOLATION DROP ROW,
  CONSTRAINT municipio_de_mg       EXPECT (munic_ibge6 LIKE '31%') ON VIOLATION DROP ROW,
  CONSTRAINT quantidade_valida     EXPECT (qt_existente >= 0 AND qt_sus >= 0) ON VIOLATION DROP ROW,
  CONSTRAINT sus_ate_o_existente   EXPECT (qt_sus <= qt_existente)
)
COMMENT 'Leitos de saúde mental (psiquiatria, hospital geral, hospital-dia, acolhimento noturno) por estabelecimento'
AS
SELECT
  CNES                                               AS cnes,
  _competencia                                       AS competencia,
  CODUFMUN                                           AS munic_ibge6,
  ${catalogo}.silver.municipio_ibge7(CODUFMUN)       AS munic_ibge7,
  TP_UNID                                            AS tp_unid,
  concat(TP_LEITO, '/', CODLEITO)                    AS codigo_leito,
  CASE concat(TP_LEITO, '/', CODLEITO)
    WHEN '6/47' THEN 'Psiquiatria'
    WHEN '2/87' THEN 'Saúde mental em hospital geral'
    WHEN '7/73' THEN 'Hospital-dia saúde mental'
    WHEN '6/84' THEN 'Acolhimento noturno (CAPS)'
  END                                                AS tipo_leito,
  concat(TP_LEITO, '/', CODLEITO) <> '6/84'          AS leito_hospitalar,
  try_cast(QT_EXIST AS INT)                          AS qt_existente,
  try_cast(QT_SUS AS INT)                            AS qt_sus
FROM ${catalogo}.bronze.cnes_lt
WHERE concat(TP_LEITO, '/', CODLEITO) IN ('6/47', '2/87', '7/73', '6/84');
