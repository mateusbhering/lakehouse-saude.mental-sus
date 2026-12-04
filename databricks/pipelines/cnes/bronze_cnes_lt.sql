-- bronze.cnes_lt: CNES LT, leitos (1 linha por tipo de leito de cada estabelecimento).
-- Igual à fonte (tudo texto), mais metadados de origem. Auto Loader (STREAM read_files):
-- cada execução lê só os arquivos novos de landing/datasus/cnes/lt/.

CREATE OR REFRESH STREAMING TABLE ${catalogo}.bronze.cnes_lt
COMMENT 'CNES LT (MG) como vem do DATASUS: leitos (1 linha por tipo de leito de cada estabelecimento)'
AS
SELECT
  *,
  _metadata.file_path            AS _arquivo_origem,
  current_timestamp()            AS _ingerido_em,
  to_date(COMPETEN, 'yyyyMM')    AS _competencia
FROM STREAM read_files('/Volumes/${catalogo}/landing/datasus/cnes/lt/', format => 'parquet');
