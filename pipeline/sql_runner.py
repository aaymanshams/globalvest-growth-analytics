"""Run the named queries in a .sql file.

Each query in sql/01-09 starts with a line like `-- name: funnel_overall`.
run_file() returns {name: DataFrame}.
"""
import re
from pathlib import Path

import duckdb

ROOT = Path(__file__).resolve().parents[1]
SQL_DIR = ROOT / "sql"
DB = ROOT / "data" / "tideway.duckdb"

NAME_RE = re.compile(r"^--\s*name:\s*(\w+)\s*$", re.MULTILINE)


def load_queries(path):
    text = Path(path).read_text()
    parts = NAME_RE.split(text)
    # parts = [preamble, name1, body1, name2, body2, ...]
    return {parts[i]: parts[i + 1].strip().rstrip(";") for i in range(1, len(parts), 2)}


def connect(db=DB):
    return duckdb.connect(str(db), read_only=True)


def run_file(con, filename):
    path = SQL_DIR / filename if not Path(filename).is_absolute() else Path(filename)
    return {name: con.execute(sql).df() for name, sql in load_queries(path).items()}


def run_query(con, filename, name):
    return con.execute(load_queries(SQL_DIR / filename)[name]).df()
