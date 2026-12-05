import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "pipeline"))

DB = ROOT / "data" / "tideway.duckdb"


@pytest.fixture(scope="session")
def con():
    if not DB.exists():
        pytest.skip("database not built; run `make data db` first")
    from sql_runner import connect
    c = connect(DB)
    yield c
    c.close()
