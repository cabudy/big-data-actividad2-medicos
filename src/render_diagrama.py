"""Renderiza docs/diagrama_er.md (Mermaid erDiagram) a docs/diagrama_er.png usando kroki.io."""
import re, urllib.request
from pathlib import Path

DOCS = Path(__file__).resolve().parents[1] / "docs"
codigo = re.search(r"```mermaid\n(.*?)```", (DOCS / "diagrama_er.md").read_text(encoding="utf-8"), re.S).group(1)
req = urllib.request.Request("https://kroki.io/mermaid/png", data=codigo.encode("utf-8"),
                             headers={"Content-Type": "text/plain", "User-Agent": "UE-BigData-Actividad2/1.0"})
(DOCS / "diagrama_er.png").write_bytes(urllib.request.urlopen(req, timeout=90).read())
print("docs/diagrama_er.png generado")
