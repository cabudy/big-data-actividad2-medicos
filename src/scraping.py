"""Web scraping de Wikipedia (provincias) y CGCOM (colegios de médicos).

Uso:
    python src/scraping.py            # descarga (respetando robots.txt) y procesa
    python src/scraping.py --offline  # reutiliza el HTML ya guardado en data/raw/html/

Salidas (data/processed/):
    provincias_scraping.csv  -> capital, nº de municipios y superficie por provincia
    colegios_medicos.csv     -> colegio oficial de médicos y web por provincia
    fuentes_scraping.csv     -> URL y fecha de extracción de cada página usada
"""
import argparse
import re
import sys
import time
import unicodedata
import urllib.robotparser as robotparser
from datetime import date
from pathlib import Path
from urllib.parse import urlparse

import pandas as pd
import requests
from bs4 import BeautifulSoup

ROOT = Path(__file__).resolve().parents[1]
RAW_HTML = ROOT / "data" / "raw" / "html"
PROCESSED = ROOT / "data" / "processed"

USER_AGENT = "UE-BigData-Actividad2/1.0 (uso academico)"
ESPERA_S = 2          # pausa cortés entre peticiones
TIMEOUT_S = 30
REINTENTOS = 4

URL_WIKI_PROV = "https://es.wikipedia.org/wiki/Provincia_(Espa%C3%B1a)"
URL_WIKI_SUP = ("https://es.wikipedia.org/wiki/"
                "Anexo:Provincias_y_ciudades_aut%C3%B3nomas_de_Espa%C3%B1a")
URL_CGCOM = "https://www.cgcom.es/colegios-mapa"

# --------------------------------------------------------------------------
# Referencia: código INE -> (nombre, clave normalizada = nombre_normalizado)
# --------------------------------------------------------------------------
PROVINCIAS_REF = {
    "01": ("Álava", "alava"), "02": ("Albacete", "albacete"),
    "03": ("Alicante", "alicante"), "04": ("Almería", "almeria"),
    "05": ("Ávila", "avila"), "06": ("Badajoz", "badajoz"),
    "07": ("Illes Balears", "balears"), "08": ("Barcelona", "barcelona"),
    "09": ("Burgos", "burgos"), "10": ("Cáceres", "caceres"),
    "11": ("Cádiz", "cadiz"), "12": ("Castellón", "castellon"),
    "13": ("Ciudad Real", "ciudad real"), "14": ("Córdoba", "cordoba"),
    "15": ("A Coruña", "coruna"), "16": ("Cuenca", "cuenca"),
    "17": ("Girona", "girona"), "18": ("Granada", "granada"),
    "19": ("Guadalajara", "guadalajara"), "20": ("Guipúzcoa", "guipuzcoa"),
    "21": ("Huelva", "huelva"), "22": ("Huesca", "huesca"),
    "23": ("Jaén", "jaen"), "24": ("León", "leon"),
    "25": ("Lleida", "lleida"), "26": ("La Rioja", "rioja"),
    "27": ("Lugo", "lugo"), "28": ("Madrid", "madrid"),
    "29": ("Málaga", "malaga"), "30": ("Murcia", "murcia"),
    "31": ("Navarra", "navarra"), "32": ("Ourense", "ourense"),
    "33": ("Asturias", "asturias"), "34": ("Palencia", "palencia"),
    "35": ("Las Palmas", "palmas"), "36": ("Pontevedra", "pontevedra"),
    "37": ("Salamanca", "salamanca"), "38": ("Santa Cruz de Tenerife", "santa cruz de tenerife"),
    "39": ("Cantabria", "cantabria"), "40": ("Segovia", "segovia"),
    "41": ("Sevilla", "sevilla"), "42": ("Soria", "soria"),
    "43": ("Tarragona", "tarragona"), "44": ("Teruel", "teruel"),
    "45": ("Toledo", "toledo"), "46": ("Valencia", "valencia"),
    "47": ("Valladolid", "valladolid"), "48": ("Vizcaya", "vizcaya"),
    "49": ("Zamora", "zamora"), "50": ("Zaragoza", "zaragoza"),
    "51": ("Ceuta", "ceuta"), "52": ("Melilla", "melilla"),
}
# Alias (ya normalizados y sin artículo inicial) -> clave canónica
ALIAS = {
    "araba": "alava", "araba alava": "alava",
    "gipuzkoa": "guipuzcoa", "bizkaia": "vizcaya",
    "alacant": "alicante", "castello": "castellon",
    "baleares": "balears", "islas baleares": "balears", "illes balears": "balears",
    "la coruna": "coruna", "a coruna": "coruna",
    "gerona": "girona", "lerida": "lleida", "orense": "ourense",
    "las palmas": "palmas", "la rioja": "rioja",
    "principado de asturias": "asturias", "asturies": "asturias",
    "comunidad de madrid": "madrid", "region de murcia": "murcia", "comunidad foral de navarra": "navarra",
    "santa cruz tenerife": "santa cruz de tenerife",
}
_CLAVES = {v[1]: cod for cod, v in PROVINCIAS_REF.items()}
ARTICULOS = {"a", "la", "las", "el", "los", "l", "les", "illes", "o", "os"}


# --------------------------------------------------------------------------
# Normalización y emparejamiento
# --------------------------------------------------------------------------
def sin_tildes(txt):
    return "".join(c for c in unicodedata.normalize("NFD", txt) if unicodedata.category(c) != "Mn")


def _limpiar_variante(txt):
    t = sin_tildes(txt).lower()
    t = re.sub(r"[^a-z0-9 ]+", " ", t)
    return re.sub(r"\s+", " ", t).strip()


def candidatos(nombre):
    """Genera variantes normalizadas de un nombre ('Balears, Illes', 'Alicante/Alacant', 'a-coruña')."""
    nombre = str(nombre)
    partes = [p for p in re.split(r"/", nombre) if p.strip()]
    salida = []
    for p in partes:
        if "," in p:                                  # 'Coruña, A' -> 'A Coruña'
            a, b = p.split(",", 1)
            salida.append(b.strip() + " " + a.strip())
        salida.append(p)
    for v in list(salida):
        n = _limpiar_variante(v)
        sal = n.split()
        yield n
        while sal and sal[0] in ARTICULOS and len(sal) > 1:   # quitar artículos iniciales
            sal = sal[1:]
            yield " ".join(sal)


def normalizar(nombre):
    """Devuelve la clave canónica (nombre_normalizado) o None si no se reconoce."""
    for c in candidatos(nombre):
        c = ALIAS.get(c, c)
        if c in _CLAVES:
            return c
    return None


def cod_provincia(nombre):
    k = normalizar(nombre)
    return _CLAVES.get(k) if k else None


# --------------------------------------------------------------------------
# Descarga educada: robots.txt, User-Agent, pausa, reintentos, caché con fecha
# --------------------------------------------------------------------------
_sesion = requests.Session()
_sesion.headers.update({"User-Agent": USER_AGENT, "Accept-Language": "es"})
_robots = {}
_ultima_peticion = [0.0]


def permitido_por_robots(url):
    u = urlparse(url)
    base = f"{u.scheme}://{u.netloc}"
    if base not in _robots:
        rp = robotparser.RobotFileParser()
        try:
            r = _sesion.get(base + "/robots.txt", timeout=TIMEOUT_S)
            rp.parse(r.text.splitlines() if r.status_code == 200 else [])
        except requests.RequestException:
            rp.parse([])
        _robots[base] = rp
        time.sleep(ESPERA_S)
    return _robots[base].can_fetch(USER_AGENT, url)


def html_guardado(nombre, carpeta=RAW_HTML):
    """Ruta del HTML más reciente guardado para `nombre` (con o sin fecha en el nombre)."""
    cands = list(carpeta.glob(f"{nombre}_????????.html")) + list(carpeta.glob(f"{nombre}.html"))
    return max(cands, key=lambda p: p.stat().st_mtime) if cands else None


def obtener_html(url, nombre, offline=False, carpeta=RAW_HTML):
    """Devuelve (html, fecha_extraccion). En modo offline lee el último HTML guardado."""
    carpeta.mkdir(parents=True, exist_ok=True)
    if offline:
        ruta = html_guardado(nombre, carpeta)
        if ruta is None:
            raise FileNotFoundError(f"No hay HTML guardado para '{nombre}' en {carpeta}")
        fecha = date.fromtimestamp(ruta.stat().st_mtime)
        return ruta.read_text(encoding="utf-8"), fecha
    if not permitido_por_robots(url):
        raise PermissionError(f"robots.txt no permite descargar {url}")
    espera = ESPERA_S
    for intento in range(1, REINTENTOS + 1):
        pausa = ESPERA_S - (time.time() - _ultima_peticion[0])
        if pausa > 0:
            time.sleep(pausa)
        try:
            r = _sesion.get(url, timeout=TIMEOUT_S)
            _ultima_peticion[0] = time.time()
            if r.status_code == 200:
                r.encoding = "utf-8"
                hoy = date.today()
                (carpeta / f"{nombre}_{hoy:%Y%m%d}.html").write_text(r.text, encoding="utf-8")
                return r.text, hoy
            if r.status_code not in (429, 500, 502, 503, 504):
                r.raise_for_status()
        except requests.RequestException as e:
            print(f"  intento {intento}/{REINTENTOS} fallido para {url}: {e}", file=sys.stderr)
        time.sleep(espera)
        espera *= 2                                   # backoff exponencial
    raise RuntimeError(f"No se pudo descargar {url} tras {REINTENTOS} intentos")


# --------------------------------------------------------------------------
# Limpieza de celdas
# --------------------------------------------------------------------------
def texto_celda(celda):
    """Texto visible de una celda: sin texto oculto de ordenación, sin notas [1]."""
    celda = BeautifulSoup(str(celda), "html.parser")
    for el in celda.select('[style*="display:none"], [style*="display: none"], sup, .reference'):
        el.decompose()
    t = celda.get_text(" ", strip=True).replace("\xa0", " ")
    t = re.sub(r"\[\s*\w+\s*\]", "", t)                # notas [1], [nota 2]
    t = re.sub(r"&{3,}\S*", "", t)                     # restos tipo '&&&&07113886'
    return re.sub(r"\s+", " ", t).strip()


def a_numero(txt, decimal=","):
    """'7 113 886' / '1.234,5' / '8028' -> float; '-' o vacío -> None."""
    t = re.sub(r"[^\d,.\-]", "", txt.replace(" ", ""))
    if t in ("", "-"):
        return None
    if decimal == ",":
        t = t.replace(".", "").replace(",", ".")
    else:
        t = t.replace(",", "")
    try:
        return float(t)
    except ValueError:
        return None


def tabla_wikitable(html):
    t = BeautifulSoup(html, "html.parser").select_one("table.wikitable.sortable")
    if t is None:
        raise ValueError("No se encontró table.wikitable.sortable")
    return t


# --------------------------------------------------------------------------
# Parseo de las fuentes
# --------------------------------------------------------------------------
def parsear_wiki_provincias(html):
    """Tabla 'Provincia (España)': provincia, nombre oficial, capital, URL del anexo de municipios, CCAA."""
    filas = []
    for tr in tabla_wikitable(html).find_all("tr")[1:]:
        tds = tr.find_all("td")
        if len(tds) < 5:
            continue
        enlace = tds[3].find("a", href=True)
        filas.append({
            "provincia_wiki": texto_celda(tds[0]),
            "nombre_oficial_wiki": texto_celda(tds[1]),
            "capital": texto_celda(tds[2]) or None,
            "url_municipios": enlace["href"] if enlace else None,
            "ccaa_wiki": texto_celda(tds[4]),
        })
    return pd.DataFrame(filas)


def parsear_wiki_superficie(html):
    """1.ª tabla del Anexo: nombre de provincia/ciudad autónoma y superficie en km²."""
    t = tabla_wikitable(html)
    cab = [texto_celda(c) for c in t.find_all("tr")[0].find_all(["th", "td"])]
    i_nom = next(i for i, c in enumerate(cab) if c.startswith("Nombre"))
    i_sup = next(i for i, c in enumerate(cab) if c.startswith("Superficie"))
    filas = []
    for tr in t.find_all("tr")[1:]:
        tds = tr.find_all("td")
        if len(tds) <= i_sup or not texto_celda(tds[0]).isdigit():   # salta fila 'Total'
            continue
        filas.append({"provincia_wiki_sup": texto_celda(tds[i_nom]),
                      "superficie_km2": a_numero(texto_celda(tds[i_sup]), decimal=",")})
    return pd.DataFrame(filas)


def contar_municipios(html):
    """Nº de municipios = filas de la tabla del anexo 'Municipios de la provincia de X'."""
    t = tabla_wikitable(html)
    n = 0
    for tr in t.find_all("tr")[1:]:
        tds = tr.find_all(["td", "th"])
        if not tds or texto_celda(tds[0]).lower().startswith("total"):
            continue
        if tr.find("td") is None:
            continue
        n += 1
    return n


def parsear_cgcom(html):
    """CGCOM colegios-mapa: div[data-province] con <a href> de la web del colegio."""
    soup = BeautifulSoup(html, "html.parser")
    filas = []
    for d in soup.select("div.map-item-link__field-map-link[data-province]"):
        a = d.find("a", href=True)
        filas.append({"slug_provincia": d["data-province"].strip(),
                      "web_url": a["href"].strip() if a else None})
    return pd.DataFrame(filas)


# --------------------------------------------------------------------------
# Pipeline
# --------------------------------------------------------------------------
def informe_emparejamiento(df, col, etiqueta, esperados):
    sin = df[df["cod_provincia"].isna()][col].tolist()
    cods = set(df["cod_provincia"].dropna())
    dup = df["cod_provincia"].dropna().duplicated().sum()
    faltan = sorted(set(esperados) - cods)
    print(f"[{etiqueta}] filas={len(df)} emparejadas={df['cod_provincia'].notna().sum()} "
          f"NO emparejadas={len(sin)} duplicadas={dup} provincias sin fila={faltan}")
    if sin:
        print("   sin emparejar:", sin)
    return len(sin), dup, faltan


def ejecutar(offline=False):
    PROCESSED.mkdir(parents=True, exist_ok=True)
    fuentes = []

    # 1) Wikipedia: provincias
    html1, f1 = obtener_html(URL_WIKI_PROV, "wiki_provincia_espana", offline)
    fuentes.append(("Wikipedia - Provincia (España)", URL_WIKI_PROV, f1))
    prov = parsear_wiki_provincias(html1)
    prov["cod_provincia"] = prov["provincia_wiki"].map(cod_provincia)

    # 2) Wikipedia: superficie
    html2, f2 = obtener_html(URL_WIKI_SUP, "wiki_provincias_poblacion", offline)
    fuentes.append(("Wikipedia - Provincias y ciudades autónomas de España", URL_WIKI_SUP, f2))
    sup = parsear_wiki_superficie(html2)
    sup["cod_provincia"] = sup["provincia_wiki_sup"].map(cod_provincia)

    # 3) Nº de municipios: una petición por anexo provincial (caché en data/raw/html/municipios)
    carpeta_mun = RAW_HTML / "municipios"
    nums = {}
    for _, r in prov.iterrows():
        if r["cod_provincia"] is None or not r["url_municipios"]:
            continue
        try:
            h, _f = obtener_html(r["url_municipios"], f"municipios_{r['cod_provincia']}", offline, carpeta_mun)
            nums[r["cod_provincia"]] = contar_municipios(h)
        except FileNotFoundError:
            print(f"  aviso: sin HTML de municipios para {r['provincia_wiki']} (offline)")
    prov["num_municipios"] = prov["cod_provincia"].map(nums)
    if nums:
        fuentes.append(("Wikipedia - Anexos 'Municipios de la provincia de X'",
                        "https://es.wikipedia.org/wiki/Anexo:Municipios_de_la_provincia_de_Albacete", f1))

    esperados = list(PROVINCIAS_REF)
    informe_emparejamiento(prov, "provincia_wiki", "Wikipedia provincias (esperadas 50, sin Ceuta/Melilla)",
                           [c for c in esperados if c not in ("51", "52")])
    informe_emparejamiento(sup, "provincia_wiki_sup", "Wikipedia superficie (esperadas 52)", esperados)

    # Unión por código INE (outer: Ceuta y Melilla solo aparecen en la tabla de superficie)
    out = prov.drop(columns=["provincia_wiki"]).merge(
        sup[["cod_provincia", "provincia_wiki_sup", "superficie_km2"]], on="cod_provincia", how="outer")
    out["nombre"] = out["cod_provincia"].map(lambda c: PROVINCIAS_REF[c][0])
    out["nombre_normalizado"] = out["cod_provincia"].map(lambda c: PROVINCIAS_REF[c][1])
    out["capital"] = out["capital"].where(out["capital"].fillna("-") != "-", None)
    out = out.sort_values("cod_provincia")[
        ["cod_provincia", "nombre", "nombre_normalizado", "capital", "num_municipios",
         "superficie_km2", "nombre_oficial_wiki", "ccaa_wiki", "url_municipios"]]
    out["num_municipios"] = out["num_municipios"].astype("Int64")
    out.to_csv(PROCESSED / "provincias_scraping.csv", index=False, encoding="utf-8-sig")
    print(f"-> provincias_scraping.csv: {len(out)} filas")

    # 4) CGCOM: colegios
    html3, f3 = obtener_html(URL_CGCOM, "cgcom_colegios_mapa", offline)
    fuentes.append(("CGCOM - Colegios oficiales de médicos (mapa)", URL_CGCOM, f3))
    col = parsear_cgcom(html3)
    col["cod_provincia"] = col["slug_provincia"].map(cod_provincia)
    informe_emparejamiento(col, "slug_provincia", "CGCOM colegios (esperados 52)", esperados)
    col["nombre"] = col["cod_provincia"].map(
        lambda c: f"Colegio Oficial de Médicos de {PROVINCIAS_REF[c][0]}" if c else None)
    col = col.dropna(subset=["cod_provincia"]).sort_values("cod_provincia")[
        ["cod_provincia", "nombre", "web_url", "slug_provincia"]]
    col.to_csv(PROCESSED / "colegios_medicos.csv", index=False, encoding="utf-8-sig")
    print(f"-> colegios_medicos.csv: {len(col)} filas")

    pd.DataFrame(fuentes, columns=["nombre", "url", "fecha_extraccion"]).to_csv(
        PROCESSED / "fuentes_scraping.csv", index=False, encoding="utf-8-sig")
    return out, col


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--offline", action="store_true", help="reutiliza el HTML guardado, sin peticiones")
    ejecutar(ap.parse_args().offline)
