#!/usr/bin/env bash
# Same steps as `make all`, for machines without make.
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f .venv/.installed ]; then
    python3 -m venv .venv
    .venv/bin/pip install -q --upgrade pip
    .venv/bin/pip install -q -r requirements.txt
    touch .venv/.installed
fi

.venv/bin/python pipeline/generate_data.py
.venv/bin/python pipeline/build_db.py
.venv/bin/jupyter nbconvert --to notebook --execute --inplace notebooks/analysis.ipynb
.venv/bin/python pipeline/export_metabase.py
.venv/bin/pytest -q

echo
echo "Done. Start the dashboard with: .venv/bin/streamlit run app/streamlit_app.py"
