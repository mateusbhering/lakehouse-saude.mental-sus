-- bronze.cnes_st: CNES ST, estabelecimentos (1 linha por estabelecimento por competência).
-- Igual à fonte (tudo texto), mais metadados de origem. Auto Loader (STREAM read_files):
-- cada execução lê só os arquivos novos de landing/datasus/cnes/st/.

CREATE OR REFRESH STREAMING TABLE ${catalogo}.bronze.cnes_st
COMMENT 'CNES ST (MG) como vem do DATASUS: estabelecimentos (1 linha por estabelecimento por competência)'
AS
SELECT
  *,
  _metadata.file_path            AS _arquivo_origem,
  current_timestamp()            AS _ingerido_em,
  to_date(COMPETEN, 'yyyyMM')    AS _competencia
FROM STREAM read_files('/Volumes/${catalogo}/landing/datasus/cnes/st/', format => 'parquet');
