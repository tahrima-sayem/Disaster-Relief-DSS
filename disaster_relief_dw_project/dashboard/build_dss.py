import json
from pathlib import Path

HERE = Path(__file__).resolve().parent

with open(HERE / "dss_data.json", encoding="utf-8") as f:
    data = json.load(f)

with open(HERE / "dss_template.html", encoding="utf-8") as f:
    html = f.read()

html = html.replace("__DATA_JSON__", json.dumps(data))

with open(HERE / "dss.html", "w", encoding="utf-8") as f:
    f.write(html)

print("dss.html built from latest data.")
