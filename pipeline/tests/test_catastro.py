import hashlib
import ssl

from conftest import FIXTURES
from padelpack.catastro import FNMT_ROOT_PEM, FNMT_ROOT_SHA256, municipality_zip_urls


def test_municipalities_overlapping_the_city_bbox():
    atom = (FIXTURES / "catastro_atom_sample.xml").read_text(encoding="utf-8")
    urls = municipality_zip_urls(atom, (2.05, 41.31, 2.24, 41.47))
    assert urls == ["https://www.catastro.hacienda.gob.es/INSPIRE/Buildings/08/08900-BARCELONA/A.ES.SDGC.BU.08900.zip"]


def test_bundled_fnmt_root_is_the_published_one():
    der = ssl.PEM_cert_to_DER_cert(FNMT_ROOT_PEM.read_text())
    assert hashlib.sha256(der).hexdigest() == FNMT_ROOT_SHA256
