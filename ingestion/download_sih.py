"""Baixa arquivos do SIH-RD (AIH reduzida) via PySUS e salva em Parquet local.

Uso:
    python ingestion/download_sih.py --ano 2024 --meses 1
    python ingestion/download_sih.py --ano 2024 --meses 1 2 3
    python ingestion/download_sih.py --ano 2023 --meses 1-12

Saída: data/sih/rd/RD{UF}{aa}{mm}.parquet  (ex.: data/sih/rd/RDMG2401.parquet)

Sobre a API do PySUS (versão 2.12.x, a fixada no requirements.txt):
- A função é `pysus.ftp.sih(state, year, month, group="RD")`. Versões antigas
  usavam `from pysus.online_data.SIH import download` ou a classe `SIH().load()`;
  essas não existem mais.
- Ela devolve um `FileBag` com objetos que têm `.path` (o arquivo no cache local
  do PySUS, por padrão em ~/pysus).
- O PySUS 2.x não baixa mais o .dbc cru: ele serve um espelho dos arquivos do
  FTP do DATASUS já convertidos para Parquet. Por isso aqui só copiamos o
  arquivo do cache para a nossa pasta data/, sem converter nada.
"""

import argparse
import shutil
import sys
from pathlib import Path

import pysus

# Raiz do repositório = pasta acima de ingestion/
RAIZ = Path(__file__).resolve().parent.parent
SAIDA_PADRAO = RAIZ / "data" / "sih" / "rd"


def parse_meses(valores: list[str]) -> list[int]:
    """Aceita meses soltos (1 2 3) e intervalos (1-12)."""
    meses: set[int] = set()
    for v in valores:
        if "-" in v:
            ini, fim = (int(x) for x in v.split("-", 1))
            meses.update(range(ini, fim + 1))
        else:
            meses.add(int(v))
    invalidos = [m for m in meses if not 1 <= m <= 12]
    if invalidos:
        raise argparse.ArgumentTypeError(f"Mês inválido: {invalidos}")
    return sorted(meses)


def nome_arquivo(uf: str, ano: int, mes: int) -> str:
    """Segue o padrão do DATASUS: RD + UF + aa + mm."""
    return f"RD{uf}{ano % 100:02d}{mes:02d}.parquet"


def baixar_mes(uf: str, ano: int, mes: int, saida: Path) -> Path | None:
    destino = saida / nome_arquivo(uf, ano, mes)

    # Idempotência: se já baixamos, não baixa de novo.
    if destino.exists():
        print(f"[pula]   {destino.name} já existe")
        return destino

    print(f"[baixa]  {destino.name} ...")
    arquivos = pysus.ftp.sih(uf, ano, mes, group="RD", show_progress=False)
    arquivos = list(arquivos)
    if not arquivos:
        # Acontece com competências recentes que o DATASUS ainda não publicou.
        print(f"[aviso]  {destino.name} não encontrado no PySUS/DATASUS")
        return None

    # O SIH-RD tem 1 arquivo por UF/mês; copiamos do cache do PySUS para data/.
    origem = Path(arquivos[0].path)
    shutil.copy2(origem, destino)
    print(f"[ok]     {destino} ({destino.stat().st_size / 1e6:.1f} MB)")
    return destino


def main() -> int:
    parser = argparse.ArgumentParser(description="Download do SIH-RD via PySUS")
    parser.add_argument("--ano", type=int, required=True, help="Ano com 4 dígitos, ex.: 2024")
    parser.add_argument(
        "--meses", nargs="+", required=True,
        help="Meses: '1', '1 2 3' ou intervalo '1-12'",
    )
    parser.add_argument("--uf", default="MG", help="Sigla da UF (padrão: MG)")
    parser.add_argument("--saida", type=Path, default=SAIDA_PADRAO, help="Pasta de saída")
    args = parser.parse_args()

    uf = args.uf.upper()
    meses = parse_meses(args.meses)
    args.saida.mkdir(parents=True, exist_ok=True)

    faltando = [m for m in meses if baixar_mes(uf, args.ano, m, args.saida) is None]
    if faltando:
        print(f"Meses sem arquivo: {faltando}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
