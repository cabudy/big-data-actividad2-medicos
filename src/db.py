"""Conexión a MySQL leyendo config_mysql.ini (no versionado)."""
import configparser
from pathlib import Path
import pymysql

ROOT = Path(__file__).resolve().parents[1]

def conectar(database=None, **kw):
    c = configparser.ConfigParser()
    c.read(ROOT / "config_mysql.ini", encoding="utf-8")
    m = c["mysql"]
    return pymysql.connect(host=m.get("host", "localhost"), port=int(m.get("port", 3306)),
                           user=m["user"], password=m["password"], database=database,
                           charset="utf8mb4", autocommit=False, **kw)

def ejecutar_script(ruta, database=None):
    """Ejecuta un .sql con varias sentencias separadas por ';' (sin DELIMITER)."""
    sql = Path(ruta).read_text(encoding="utf-8")
    lineas = [l for l in sql.splitlines() if not l.strip().startswith("--")]
    sentencias = [s.strip() for s in "\n".join(lineas).split(";") if s.strip()]
    cn = conectar(database)
    with cn.cursor() as cur:
        for s in sentencias:
            cur.execute(s)
    cn.commit(); cn.close()
    return len(sentencias)

if __name__ == "__main__":
    import sys
    print(ejecutar_script(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None), "sentencias OK")
