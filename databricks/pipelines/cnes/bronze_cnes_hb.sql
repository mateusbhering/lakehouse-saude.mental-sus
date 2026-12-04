-- bronze.cnes_hb: CNES HB, habilitações (1 linha por habilitação de cada estabelecimento).
-- Igual à fonte (tudo texto), mais metadados de origem. Auto Loader (STREAM read_files):
-- cada execução lê só os arquivos novos de landing/datasus/cnes/hb/.

CREATE OR REFRESH STREAMING TABLE ${catalogo}.bronze.cnes_hb
COMMENT 'CNES HB (MG) como vem do DATASUS: habilitações (1 linha por habilitação de cada estabelecimento)'
AS
SELECT
  *,
  _metadata.file_path            AS _arquivo_origem,
  current_timestamp()            AS _ingerido_em,
  to_date(COMPETEN, 'yyyyMM')    AS _competencia
FROM STREAM read_files('/Volumes/${catalogo}/landing/datasus/cnes/hb/', format => 'parquet');
