"""Genera docs/Memoria_Actividad2.docx (y .pdf con Word) a partir de docs/memoria.md + docs/diagrama_er.png."""
import re
import sys
from datetime import date
from pathlib import Path

from docx import Document
from docx.enum.table import WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH, WD_BREAK
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Pt, RGBColor

DOCS = Path(__file__).resolve().parents[1] / "docs"
AUTOR = sys.argv[1] if len(sys.argv) > 1 else "[Nombre y apellidos]"
ROJO = RGBColor(0xC0, 0x1F, 0x2E)


def runs(par, texto, size=None):
    """Añade texto con **negrita** y `código` en línea."""
    for trozo in re.split(r"(\*\*.+?\*\*|`[^`]+`|\*[^*\s][^*]*\*)", texto):
        if not trozo:
            continue
        if trozo.startswith("**"):
            r = par.add_run(trozo[2:-2]); r.bold = True
        elif trozo.startswith("*"):
            r = par.add_run(trozo[1:-1]); r.italic = True
        elif trozo.startswith("`"):
            r = par.add_run(trozo[1:-1]); r.font.name = "Consolas"; r.font.size = Pt(9.5)
        else:
            r = par.add_run(trozo)
        if size:
            r.font.size = Pt(size)


def sombrear(celda, color):
    tc = celda._tc.get_or_add_tcPr()
    shd = OxmlElement("w:shd"); shd.set(qn("w:val"), "clear"); shd.set(qn("w:fill"), color)
    tc.append(shd)


doc = Document()
sec = doc.sections[0]
sec.top_margin = sec.bottom_margin = Cm(2.0)
sec.left_margin = sec.right_margin = Cm(2.0)
st = doc.styles["Normal"]; st.font.name = "Calibri"; st.font.size = Pt(10.5)
st.paragraph_format.space_after = Pt(4); st.paragraph_format.line_spacing = 1.05
for nivel, tam in ((1, 15), (2, 12.5)):
    h = doc.styles[f"Heading {nivel}"]; h.font.color.rgb = ROJO; h.font.size = Pt(tam); h.font.name = "Calibri"

# --- Portada ---
for _ in range(6):
    doc.add_paragraph()
for texto, tam, neg in (("PROYECTO OPEN DATA I", 14, False), ("Actividad 2 – Datos estructurados", 24, True),
                        ("Médicos colegiados y hospitales en España", 16, False)):
    p = doc.add_paragraph(); p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    r = p.add_run(texto); r.font.size = Pt(tam); r.bold = neg; r.font.color.rgb = ROJO if neg else None
p = doc.add_paragraph(); p.alignment = WD_ALIGN_PARAGRAPH.CENTER
r = p.add_run("Modelo E/R · MySQL · Web scraping · ETL · SQL"); r.italic = True
for _ in range(8):
    doc.add_paragraph()
for linea in (AUTOR, "Universidad Europea", date.today().strftime("%d/%m/%Y")):
    p = doc.add_paragraph(linea); p.alignment = WD_ALIGN_PARAGRAPH.CENTER
doc.add_paragraph().add_run().add_break(WD_BREAK.PAGE)

# --- Cuerpo desde Markdown ---
lineas = (DOCS / "memoria.md").read_text(encoding="utf-8").splitlines()
i, figura_puesta = 0, False
while i < len(lineas):
    l = lineas[i]
    if l.startswith("```"):
        bloque = []; i += 1
        while not lineas[i].startswith("```"):
            bloque.append(lineas[i]); i += 1
        p = doc.add_paragraph(); p.paragraph_format.left_indent = Cm(0.4)
        r = p.add_run("\n".join(bloque)); r.font.name = "Consolas"; r.font.size = Pt(8.5)
        pPr = p._p.get_or_add_pPr(); shd = OxmlElement("w:shd")
        shd.set(qn("w:val"), "clear"); shd.set(qn("w:fill"), "F3F3F3"); pPr.append(shd)
    elif l.startswith("|"):
        filas = []
        while i < len(lineas) and lineas[i].startswith("|"):
            if not re.match(r"^\|[\s:\-|]+\|$", lineas[i]):
                filas.append([c.strip() for c in lineas[i].strip("|").split("|")])
            i += 1
        i -= 1
        t = doc.add_table(rows=len(filas), cols=len(filas[0])); t.style = "Table Grid"
        t.alignment = WD_TABLE_ALIGNMENT.CENTER
        for fi, fila in enumerate(filas):
            for ci, txt in enumerate(fila):
                cel = t.cell(fi, ci); cel.text = ""
                runs(cel.paragraphs[0], txt, size=9)
                if fi == 0:
                    sombrear(cel, "F4D6D9")
                    for r in cel.paragraphs[0].runs:
                        r.bold = True
    elif l.startswith("## "):
        doc.add_heading(l[3:], level=1)
    elif l.startswith("# "):
        doc.add_heading(l[2:], level=1)
    elif re.match(r"^\s*[-*] ", l):
        runs(doc.add_paragraph(style="List Bullet"), re.sub(r"^\s*[-*] ", "", l))
    elif l.strip():
        runs(doc.add_paragraph(), l)
        if "Figura 1" in l and not figura_puesta:
            doc.add_picture(str(DOCS / "diagrama_er.png"), width=Cm(13.5))
            doc.paragraphs[-1].alignment = WD_ALIGN_PARAGRAPH.CENTER
            cap = doc.add_paragraph(); cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
            r = cap.add_run("Figura 1: diagrama E/R del modelo medicos_es (13 tablas, 18 claves foráneas)")
            r.italic = True; r.font.size = Pt(9)
            figura_puesta = True
    i += 1

salida = DOCS / "Memoria_Actividad2.docx"
doc.save(salida)
print("DOCX:", salida)
try:
    from docx2pdf import convert
    convert(str(salida), str(salida.with_suffix(".pdf")))
    print("PDF :", salida.with_suffix(".pdf"))
except Exception as e:  # sin Word instalado
    print("PDF no generado:", e)
