# Tideway Growth Analytics - run `make all` from the repo root.
PY      := .venv/bin/python
VENV    := .venv/.installed

.PHONY: all install data db notebook metabase test dashboard clean

all: install data db notebook metabase test

install: $(VENV)

$(VENV): requirements.txt
	python3 -m venv .venv
	.venv/bin/pip install -q --upgrade pip
	.venv/bin/pip install -q -r requirements.txt
	touch $(VENV)

data: install
	$(PY) pipeline/generate_data.py

db: install
	$(PY) pipeline/build_db.py

notebook: install
	.venv/bin/jupyter nbconvert --to notebook --execute --inplace notebooks/analysis.ipynb

metabase: install
	$(PY) pipeline/export_metabase.py

test: install
	.venv/bin/pytest -q

dashboard: install
	.venv/bin/streamlit run app/streamlit_app.py

clean:
	rm -f data/raw/*.csv data/tideway.duckdb metabase/csv/*.csv
