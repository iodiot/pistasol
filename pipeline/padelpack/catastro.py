"""Catastro INSPIRE buildings: which municipality files cover a city, and downloading their building parts.

The Catastro site's certificate chains to the FNMT-RCM "AC RAIZ FNMT-RCM SERVIDORES SEGUROS" root, which is
not in every trust store, so downloads trust that root (bundled and pinned by fingerprint) on top of the
usual ones."""
from __future__ import annotations

import hashlib
import re
import ssl
import zipfile
from pathlib import Path

import certifi
import requests

FNMT_ROOT_PEM = Path(__file__).resolve().parent / "certs" / "fnmt-ac-raiz-servidores-seguros.pem"
FNMT_ROOT_SHA256 = "554153b13d2cf9ddb753bfbe1a4e0ae08d0aa4187058fe60a2b862b2e4b87bcb"
PARTS_SUFFIX = ".buildingpart.gml"

_ENTRY = re.compile(r"<entry>(.*?)</entry>", re.S)
_ENCLOSURE = re.compile(r'<link[^>]*rel="enclosure"[^>]*href="([^"]+)"')
_POLYGON = re.compile(r"<georss:polygon>([^<]+)</georss:polygon>")


def municipality_zip_urls(atom: str, bbox: tuple[float, float, float, float]) -> list[str]:
    """Zip links of the municipalities whose extent (lat lon pairs in the feed) overlaps bbox (min_lon, min_lat, max_lon, max_lat)."""
    min_lon, min_lat, max_lon, max_lat = bbox
    urls = []
    for entry in _ENTRY.findall(atom):
        link, polygon = _ENCLOSURE.search(entry), _POLYGON.search(entry)
        if not link or not polygon:
            continue
        values = [float(v) for v in polygon.group(1).split()]
        lats, lons = values[0::2], values[1::2]
        if min(lons) <= max_lon and max(lons) >= min_lon and min(lats) <= max_lat and max(lats) >= min_lat:
            urls.append(link.group(1))
    return urls


def ca_bundle(dest: Path) -> Path:
    """certifi's roots plus the pinned FNMT root, written to dest."""
    pem = FNMT_ROOT_PEM.read_text()
    if hashlib.sha256(ssl.PEM_cert_to_DER_cert(pem)).hexdigest() != FNMT_ROOT_SHA256:
        raise RuntimeError(f"{FNMT_ROOT_PEM} does not match the pinned FNMT root")
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(Path(certifi.where()).read_text() + "\n" + pem)
    return dest


def fetch_catastro(atom_url: str, bbox: tuple[float, float, float, float], dest: Path) -> list[Path]:
    """Download the building parts of every municipality overlapping bbox into dest; files already there are kept."""
    verify = str(ca_bundle(dest / "ca-bundle.pem"))
    headers = {"User-Agent": "padelpack/0.1"}
    atom = requests.get(atom_url, timeout=120, headers=headers, verify=verify)
    atom.raise_for_status()
    paths = []
    for url in municipality_zip_urls(atom.text, bbox):
        code = url.rsplit("/", 1)[-1].removesuffix(".zip")
        out = dest / f"{code}{PARTS_SUFFIX}"
        if not out.exists():
            archive = dest / f"{code}.zip"
            with requests.get(url, stream=True, timeout=600, headers=headers, verify=verify) as r:
                r.raise_for_status()
                with open(archive, "wb") as fh:
                    for chunk in r.iter_content(1 << 20):
                        fh.write(chunk)
            with zipfile.ZipFile(archive) as z:
                name = next(n for n in z.namelist() if n.endswith(PARTS_SUFFIX))
                tmp = out.with_suffix(".part")
                with z.open(name) as src, open(tmp, "wb") as dst:
                    while chunk := src.read(1 << 20):
                        dst.write(chunk)
                tmp.rename(out)
            archive.unlink()
        paths.append(out)
    return paths
