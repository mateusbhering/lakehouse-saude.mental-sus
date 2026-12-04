"""Baixa arquivos do CNES (Cadastro Nacional de Estabelecimentos de Saúde) via PySUS.

Uso:
    python ingestion/download_cnes.py --ano 2025 --meses 12
    python ingestion/download_cnes.py --ano 2025 --meses 12 --grupos ST HB

Grupos usados no projeto (padrão: os três):
    ST  estabelecimentos (tipo de unidade, município, gestão)
    HB  habilitações (ex.: CAPS I, CAPS III, CAPS AD); 1 linha por habilitação
    LT  leitos (quantidade por tipo de leito, incluindo os psiquiátricos)

Saída: data/cnes/{grupo}/{GRUPO}{UF}{aa}{mm}.parquet  (ex.: data/cnes/st/STMG2512.parquet)

O CNES é um retrato mensal: cada competência traz a situação da rede naquele mês
(e não os eventos do mês, como o SIH). Para comparar com um ano de internações,
usamos o retrato de dezembro.

Como no SIH, o PySUS 2.12.x serve os arquivos do FTP do DATASUS já em Parquet;
aqui só copiamos do cache (~/pysus) para data/.
"""

import argparse
import shutil
import sys
from pathlib import Path

import pysus

RAIZ = Path(__file__).resolve().parent.parent
SAIDA_PADRAO = RAIZ / "data" / "cnes"
GRUPOS = ["ST", "HB", "LT"]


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


def nome_arquivo(grupo: str, uf: str, ano: int, mes: int) -> str:
    """Segue o padrão do DATASUS: grupo + UF + aa + mm."""
    return f"{grupo}{uf}{ano % 100:02d}{mes:02d}.parquet"


def baixar(grupo: str, uf: str, ano: int, mes: int, saida: Path) -> Path | None:
    pasta = saida / grupo.lower()
    pasta.mkdir(parents=True, exist_ok=True)
    destino = pasta / nome_arquivo(grupo, uf, ano, mes)

    if destino.exists():
        print(f"[pula]   {destino.name} já existe")
        return destino

    print(f"[baixa]  {destino.name} ...")
    arquivos = list(pysus.ftp.cnes(uf, ano, mes, group=grupo, show_progress=False))
    if not arquivos:
        print(f"[aviso]  {destino.name} não encontrado no PySUS/DATASUS")
        return None
    if len(arquivos) > 1:
        # Não acontece com ST/HB/LT de MG hoje; se acontecer, melhor parar e olhar.
        print(f"[erro]   {destino.name}: {len(arquivos)} arquivos, esperado 1")
        return None

    shutil.copy2(Path(arquivos[0].path), destino)
    print(f"[ok]     {destino} ({destino.stat().st_size / 1e6:.1f} MB)")
    return destino


def main() -> int:
    parser = argparse.ArgumentParser(description="Download do CNES via PySUS")
    parser.add_argument("--ano", type=int, required=True, help="Ano com 4 dígitos, ex.: 2025")
    parser.add_argument("--meses", nargs="+", required=True, help="Meses: '12', '1 2 3' ou '1-12'")
    parser.add_argument("--grupos", nargs="+", default=GRUPOS, help="Grupos do CNES (padrão: ST HB LT)")
    parser.add_argument("--uf", default="MG", help="Sigla da UF (padrão: MG)")
    parser.add_argument("--saida", type=Path, default=SAIDA_PADRAO, help="Pasta de saída")
    args = parser.parse_args()

    uf = args.uf.upper()
    falhas = [
        (g, m)
        for g in (x.upper() for x in args.grupos)
        for m in parse_meses(args.meses)
        if baixar(g, uf, args.ano, m, args.saida) is None
    ]
    if falhas:
        print(f"Sem arquivo: {falhas}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
