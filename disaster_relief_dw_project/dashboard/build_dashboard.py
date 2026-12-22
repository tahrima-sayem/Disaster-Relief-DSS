"""
Rebuilds dashboard.html from dashboard_template.html + the latest dashboard_data.json.
Run this AFTER export_dashboard_data.py, any time the database has changed and you
want the dashboard to reflect it.
"""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent

with open(HERE / "dashboard_data.json", encoding="utf-8") as f:
    data = json.load(f)

with open(HERE / "dashboard_template.html", encoding="utf-8") as f:
    html = f.read()

html = html.replace("__DATA_JSON__", json.dumps(data))

# index.html is what a web server opens by default, so keep it identical to dashboard.html
for name in ("dashboard.html", "index.html"):
    with open(HERE / name, "w", encoding="utf-8") as f:
        f.write(html)

print("dashboard.html and index.html rebuilt from latest data.")
