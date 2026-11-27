# Actividad 2 – Datos estructurados · Médicos colegiados y hospitales en España

Proyecto Open Data I (Universidad Europea). Base de datos relacional en **MySQL 8.0** que integra datos abiertos oficiales con **web scraping**, cargada mediante un **ETL reproducible** y explotada con **SQL avanzado**.

> Solo se usan **datos agregados** (por provincia, año, sexo y edad). No se extraen datos personales de profesionales (RGPD y términos de uso del registro de colegiados).

## Fuentes
| Fuente | Tipo | Aporta |
|---|---|---|
| INE – Estadística de Profesionales Sanitarios Colegiados (2011-2025) | dataset CSV | médicos por provincia, año, sexo, edad y situación laboral |
| INE – Estadística Continua de Población (tabla 56945) | API | habitantes por provincia y sexo |
| Ministerio de Sanidad – Catálogo Nacional de Hospitales 2025 | XLSX | 848 hospitales, camas, clase y dependencia; CCAA, provincias y 8.131 municipios |
| Wikipedia (Provincia (España), anexo de provincias y anexos de municipios) | **scraping** | capital (resuelta a FK de municipio), nº de municipios, superficie |
| CGCOM – mapa de colegios | **scraping** | 52 Colegios Oficiales de Médicos y su web |

## Estructura
```
sql/00_crear_usuario.sql    usuario MySQL etl_medicos (ejecutar como root, poniendo una contraseña)
sql/01_schema.sql           CREATE DATABASE, 13 tablas en 3FN, PK/FK, CHECK, UNIQUE, índices
sql/02_seed_inserts.sql     al menos 1 fila de prueba por tabla
sql/03_consultas.sql        3 vistas + 20 consultas (JOIN, HAVING, subconsultas, CTE, ventanas)
src/scraping.py             scraper (robots.txt, User-Agent, pausas, reintentos, --offline)
src/db.py                   conexión MySQL desde config_mysql.ini
notebooks/etl_medicos.ipynb ETL: ingesta -> staging -> transformación -> tablas finales + 38 reglas de calidad
data/raw/                   datos originales y HTML scrapeado (fechado)
data/processed/             salidas normalizadas del scraping
docs/                       memoria (docx/pdf), diagrama E/R (png + Mermaid), reglas de calidad
```

## Cómo reproducirlo
```powershell
pip install -r requirements.txt
copy config_mysql.example.ini config_mysql.ini   # y rellenar la contraseña
# 1) como root: crear el usuario (editar antes la contraseña en el script)
# 2) esquema
python src/db.py sql/01_schema.sql
# 3) scraping (opcional: --offline reutiliza el HTML guardado en data/raw/html)
python src/scraping.py --offline
# 4) ETL completo + reglas de calidad
jupyter nbconvert --to notebook --execute --inplace notebooks/etl_medicos.ipynb
# 5) vistas y consultas
python src/db.py sql/03_consultas.sql
```
Otros: `python src/render_diagrama.py` regenera el diagrama E/R; `python src/build_memoria.py "Nombre"` regenera la memoria en Word/PDF.

## Modelo
![Diagrama E/R](docs/diagrama_er.png)

Dimensiones: `comunidad_autonoma`, `provincia`, `municipio`, `colegio_medicos` (1:1 con provincia), `grupo_edad`, `situacion_laboral`, `clase_centro`, `dependencia_funcional`, `fuente`.
Hechos: `colegiados_edad`, `colegiados_situacion`, `poblacion`, `hospital`.
