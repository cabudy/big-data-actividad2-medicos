## 1. Introducción y dominio

En esta práctica abordamos el diseño y la implementación de un sistema de datos estructurados sobre la oferta de profesionales médicos y la dotación hospitalaria en España. El dominio elegido es el de la sanidad territorial: queremos poder responder, con una única base de datos coherente, a preguntas sobre cuántos médicos colegiados hay por provincia, cómo se distribuyen por sexo y edad, cómo ha evolucionado su ratio respecto a la población residente y qué relación guarda todo ello con la red hospitalaria del Catálogo Nacional de Hospitales (CNH).

La idea inicial consistía en construir un directorio de médicos colegiados a partir del registro público de colegiados. La descartamos por una decisión ética y jurídica explícita: aunque el registro de colegiados es de consulta pública, está pensado para verificar a un profesional concreto; su extracción masiva y el tratamiento de datos personales individuales (nombre, número de colegiado, especialidad, localidad) chocan con el RGPD y con los términos de uso del sitio, y además nuestro repositorio es público, por lo que esos datos quedarían republicados. Optamos, por tanto, por **datos agregados oficiales**, que preservan la utilidad analítica del proyecto sin tratar datos de personas identificables. Esta decisión condicionó todo el diseño posterior: el grano de análisis es la provincia-año-sexo-categoría, nunca el individuo.

## 2. Fuentes de datos

Trabajamos con cuatro fuentes de origen institucional y enciclopédico, todas registradas en la tabla `fuente` (6 registros, con URL, organismo, tipo, fecha de extracción y licencia).

| Fuente | Organismo | Contenido | Acceso |
|---|---|---|---|
| Estadística de Profesionales Sanitarios Colegiados (EPS) | INE | Médicos colegiados por provincia, año (2011–2025), sexo, grupo de edad y situación laboral | CSV, INEbase (JAXI) |
| Estadística Continua de Población | INE | Población a 1 de enero por provincia y sexo (2011–2026) | API Tempus, tabla 56945 |
| Catálogo Nacional de Hospitales 2025 | Ministerio de Sanidad | 848 hospitales (municipio, camas, clase, dependencia) y hojas de CCAA, provincias y municipios (8.131) | XLSX |
| Wikipedia y CGCOM | Wikimedia / Consejo General de Colegios Oficiales de Médicos | Capital, comunidad, nº de municipios, superficie; 52 colegios y su web | Scraping HTML |

La combinación resulta pertinente porque el INE aporta los hechos demográficos y profesionales, el Ministerio la dimensión asistencial y el scraping los atributos dimensionales que ninguna de las dos fuentes oficiales ofrece de forma directamente explotable (superficie provincial, número de municipios, capital y catálogo de colegios con su sede web).

## 3. Modelo E/R y normalización

El modelo conceptual (véase **Figura 1: diagrama E/R**) se organiza en torno a una jerarquía geográfica de tres niveles —comunidad autónoma, provincia y municipio— y a un conjunto de catálogos de clasificación. Las entidades geográficas se relacionan mediante vínculos 1:N (una comunidad tiene muchas provincias; una provincia, muchos municipios). Sobre la provincia se apoyan dos relaciones de interés: una 1:1 con `colegio_medicos` (un colegio oficial por provincia) y una segunda relación con `municipio` (0..1) que representa la capitalidad.

Los hechos son cuatro: `colegiados_edad`, `colegiados_situacion`, `poblacion` y `hospital`. Los tres primeros son medidas periódicas cuyo atributo multivaluado es el tiempo, por lo que su identificación exige la combinación de provincia, año, sexo y categoría. El hospital, en cambio, es una entidad de catálogo con identificador propio (`cod_cnh`).

Normalizamos hasta **3FN** con tres decisiones deliberadas:

- **No almacenamos los totales del INE.** Solo se persisten categorías hoja; los totales se recalculan con `SUM`. Guardarlos introduciría un dato derivado, redundancia y anomalías de actualización.
- **Separamos los dos hechos de colegiados.** El INE publica la edad y la situación laboral en tablas independientes y no ofrece el cruce edad × situación laboral; unificarlos habría implicado inventar un grano inexistente.
- **Externalizamos los catálogos** (`grupo_edad`, `situacion_laboral`, `clase_centro`, `dependencia_funcional`), de modo que las etiquetas textuales no se repiten en los hechos y no existen dependencias transitivas.

## 4. Mapeo E/R → relacional e implementación MySQL

El mapeo es directo: cada entidad se convierte en tabla; las relaciones 1:N se resuelven con una clave foránea en el lado N; la relación 1:1 colegio–provincia se implementa como `cod_provincia` en `colegio_medicos` con restricción `UNIQUE`; y los atributos multivaluados por tiempo se traducen en tablas de hechos con clave primaria compuesta.

Implementamos **13 tablas** en MySQL 8.0 (`sql/01_schema.sql`), sobre la base `medicos_es` con juego de caracteres `utf8mb4` y colación `utf8mb4_spanish_ci`, adecuada para la ordenación y comparación de topónimos españoles. Preferimos las **claves naturales del INE** (`cod_provincia CHAR(2)`, `cod_municipio CHAR(5)`) a identificadores autoincrementales: son estables, están presentes en las tres fuentes y hacen el emparejamiento trivial y auditable.

Otros detalles de implementación que consideramos relevantes:

- La dependencia circular provincia ↔ municipio (una provincia tiene municipios; su capital es un municipio) se resuelve creando primero `municipio` y añadiendo después `fk_prov_capital` mediante `ALTER TABLE`.
- La **trazabilidad** se modela con la tabla `fuente` y claves foráneas `id_fuente` en todos los hechos y en los atributos scrapeados de `provincia`, lo que permite saber de dónde procede cada valor.
- Añadimos `CHECK` de dominio (sexo en `H`/`M`, códigos con `REGEXP` de 2 o 5 dígitos, superficie > 0, rangos de edad coherentes), `UNIQUE` sobre `nombre_normalizado` y sobre la provincia del colegio, e índices en las claves foráneas y en `anio`, que es el filtro más frecuente.
- Creamos una base independiente, `medicos_es_staging`, sin restricciones, para las cargas en bruto.

## 5. Web scraping

El enriquecimiento dimensional se realiza en `src/scraping.py` con `requests` y `BeautifulSoup` sobre tres objetivos: (a) el artículo «Provincia (España)» de Wikipedia y sus anexos provinciales de municipios, de donde obtenemos capital, comunidad autónoma y número de municipios; (b) el «Anexo:Provincias y ciudades autónomas de España», del que extraemos la superficie en km²; y (c) el mapa de colegios del CGCOM (`https://www.cgcom.es/colegios-mapa`), que aporta los 52 Colegios Oficiales de Médicos con su dirección web.

Aplicamos buenas prácticas de forma sistemática: comprobación previa de `robots.txt` con `robotparser`, `User-Agent` identificable (`UE-BigData-Actividad2/1.0 (uso academico)`), pausa de 2 segundos entre peticiones, reintentos con *backoff*, *timeout* explícito y almacenamiento del HTML con fecha, de modo que el modo `--offline` reproduce el resultado sin volver a golpear los servidores.

La limpieza del HTML elimina el texto oculto de ordenación (`display:none`, del tipo `&&&&07113886`), las notas al pie `[1]`, los espacios no separables y los separadores de miles. La **clave de emparejamiento** es el nombre normalizado (minúsculas, sin tildes ni artículos y con alias bilingües: Bizkaia/Vizcaya, Araba/Álava, A Coruña, Girona/Gerona, Alacant, Castelló, Illes Balears, Orense…), que se resuelve al código INE de dos dígitos: **0 provincias no emparejadas sobre 52**.

Un paso adicional convierte el texto de la capital en una clave foránea real (`provincia.cod_municipio_capital` → `municipio`): primero coincidencia exacta y, si falla, variantes (nombres cooficiales `X/Y`, artículo pospuesto tipo «Coruña, A», guiones) más un diccionario de exónimos (Gerona→Girona, Lérida→Lleida, La Coruña→A Coruña, Palma de Mallorca→Palma, Castellón→Castelló de la Plana). Se resuelven **50 de 50** capitales. Ceuta y Melilla no figuran en la tabla provincial de Wikipedia, por lo que `capital` y `num_municipios` quedan a NULL, documentado; su superficie sí se obtiene del anexo correspondiente.

## 6. Pipeline ETL y calidad de datos

El proceso (`notebooks/etl_medicos.ipynb`, Python + `pymysql`) sigue el patrón *ingesta → staging → transformación → carga*. Los CSV, XLSX y HTML se vuelcan íntegros, con todas las columnas como `TEXT`, en tablas `stg_*` de `medicos_es_staging`; la transformación se hace en pandas y la inserción en `medicos_es` respeta el orden de las claves foráneas, borrando previamente las tablas destino para que la ejecución sea **idempotente**.

| Tabla | Filas | Tabla | Filas |
|---|---:|---|---:|
| `fuente` | 6 | `colegiados_edad` | 10.920 |
| `comunidad_autonoma` | 19 | `colegiados_situacion` | 4.680 |
| `provincia` | 52 | `poblacion` | 1.664 |
| `municipio` | 8.131 | `hospital` | 848 |
| `colegio_medicos` | 52 | catálogos (edad/situación/clase/dependencia) | 7 / 3 / 5 / 11 |

Las decisiones de limpieza más destacadas son la normalización de códigos (provincia `4.0` → `04`; municipio de 6 dígitos del CNH → los 5 primeros, sin dígito de control), la unificación del sexo (`Hombres`/`Varones` en 2011 → `H`), el descarte de las filas `Total`, la conservación de la categoría «no consta» (con `edad_min`/`edad_max` a NULL y 44 casos en situación laboral), la conversión de `C11`…`C190` a entero, el `zfill(5)` del código postal y la derivación de `es_publica` (TRUE para dependencias 1–8; FALSE para 20 privados, 21 mutuas y 22 ONG).

Ejecutamos **38 reglas de calidad automáticas** mediante `assert`, todas satisfechas: conteos esperados (52×15×2×7, 52×15×2×3, 52×16×2), ausencia de nulos en columnas `NOT NULL`, unicidad de claves, **0 huérfanos en las 18 claves foráneas**, cobertura de las 52 provincias y de las 50 capitales, rangos y dominios, y coherencia con el INE: la suma de categorías hoja coincide con el total publicado en las 4.680 comparaciones, y los totales por edad cuadran con los de situación laboral. En población, H+M difiere del total en ±1 habitante en 34 casos de 2011–2012 por redondeo del propio INE; se registran y se toleran con |dif| ≤ 1. El contraste del número de municipios scrapeado con el CNH muestra tres diferencias informativas (Málaga −1, Navarra +3, Vizcaya +1).

## 7. Consultas SQL

En `sql/03_consultas.sql` definimos **3 vistas** (`v_medicos_provincia_anio`, `v_hospitales_provincia`, `v_envejecimiento_provincia`) y **20 consultas** (Q01–Q20) que cubren `JOIN` y `LEFT JOIN`, `GROUP BY`/`HAVING`, subconsultas escalares y correlacionadas, `EXISTS`/`NOT EXISTS`, `IN`, CTEs encadenadas, funciones de ventana (`RANK`, `DENSE_RANK`, `ROW_NUMBER`, `LAG`, `NTILE`, `SUM OVER` acumulado y media móvil con `AVG OVER … ROWS BETWEEN 2 PRECEDING`). Cinco consultas cruzan datos scrapeados: Q09 (densidad de médicos por km²), Q12 (hospital mayor por provincia y si está en la capital), Q14 (colegios del CGCOM y médicos por colegio y CCAA), Q15 (médicos por municipio y web del colegio) y Q20 (concentración de camas en la capital).

Densidad de médicos sobre la superficie obtenida por scraping:

```sql
SELECT p.nombre, p.superficie_km2, v.medicos_total,
       ROUND(v.medicos_total / NULLIF(p.superficie_km2, 0), 4) AS medicos_por_km2
FROM provincia p
JOIN v_medicos_provincia_anio v ON v.cod_provincia = p.cod_provincia
WHERE v.anio = 2025
ORDER BY medicos_por_km2 DESC;
```

Variación interanual con `LAG` (versión simplificada):

```sql
SELECT p.nombre, v.anio, v.medicos_total,
       LAG(v.medicos_total) OVER w AS anio_anterior,
       ROUND(100 * (v.medicos_total / NULLIF(LAG(v.medicos_total) OVER w, 0) - 1), 2) AS var_pct
FROM v_medicos_provincia_anio v
JOIN provincia p ON p.cod_provincia = v.cod_provincia
WHERE p.nombre = 'Almería'
WINDOW w AS (PARTITION BY v.cod_provincia ORDER BY v.anio);
```

## 8. Principales resultados

| Año | Médicos | Mujeres | % mujeres | Habitantes | Médicos/1.000 hab. |
|---|---:|---:|---:|---:|---:|
| 2011 | 226.424 | 104.985 | 46,4 | 46.667.175 | 4,85 |
| 2018 | 260.588 | 133.142 | 51,1 | 46.645.070 | 5,59 |
| 2025 | 322.787 | 177.746 | 55,1 | 49.128.297 | 6,57 |

El número de colegiados crece un **42,6 %** entre 2011 y 2025 y la ratio pasa de 4,85 a 6,57 por 1.000 habitantes, mientras la feminización avanza del 46,4 % al 55,1 %. El envejecimiento es el rasgo más acusado: el peso de los mayores de 55 años sube del 32,7 % al 44,1 % y el de los de 65 o más del 11,3 % al 28,0 % (incluye colegiados jubilados).

Por provincias, las mayores ratios de 2025 corresponden a Salamanca (9,420), Valladolid (8,811) y Zaragoza (8,365), seguidas de Vizcaya y Asturias, un patrón compatible con la presencia de facultades de medicina y hospitales universitarios. En el extremo inferior figuran Melilla (3,813), Toledo (4,196), Guadalajara (4,503), Almería (4,534) y Cuenca (4,563). El mayor crecimiento relativo 2011–2025 se da en Almería (+68,9 %), Santa Cruz de Tenerife (+64,9 %) y Las Palmas (+64,4 %). La red hospitalaria suma **848 centros y 159.679 camas**, con un **68,1 %** de camas de dependencia pública; y en **44 de las 52** provincias el hospital de mayor tamaño se sitúa en la capital, lo que confirma una fuerte concentración territorial de la capacidad asistencial.

## 9. Reproducibilidad

El repositorio se organiza en `data/raw` y `data/processed`, `sql/` (`00_crear_usuario.sql`, `01_schema.sql`, `02_seed_inserts.sql`, `03_consultas.sql`), `notebooks/`, `src/scraping.py`, `src/db.py`, `docs/` y `config_mysql.example.ini`. Los pasos son: (1) crear el usuario `etl_medicos` con `00_crear_usuario.sql`; (2) ejecutar `01_schema.sql`; (3) lanzar el notebook de ETL (que puede reutilizar el HTML guardado con `--offline`); y (4) ejecutar `03_consultas.sql`. Las credenciales se leen de configuración local, nunca del código versionado.

## 10. Conclusiones y limitaciones

Hemos construido un modelo en 3FN de 13 tablas que integra cuatro fuentes heterogéneas mediante claves naturales del INE y una clave de emparejamiento normalizada, con trazabilidad por fuente, 38 controles de calidad automáticos y una capa analítica de vistas y consultas avanzada. El enriquecimiento por scraping aporta atributos dimensionales genuinamente nuevos (superficie, municipios, capital resuelta a FK y colegios) sin comprometer la legalidad ni la ética del tratamiento.

Las limitaciones deben leerse como parte del resultado: el CNH solo ofrece el corte de 2025, por lo que no cabe analizar la evolución hospitalaria; no disponemos de especialidad médica por provincia, lo que impide valorar desajustes por especialidad; la EPS cuenta **colegiados**, no médicos en ejercicio, de modo que las ratios sobrestiman la oferta efectiva y el peso de los 65+ refleja en buena medida jubilados que mantienen la colegiación; y Wikipedia es una fuente secundaria, con las tres discrepancias de municipios ya señaladas y los NULL documentados de Ceuta y Melilla. Como trabajo futuro proponemos incorporar datos de ejercientes y de plazas MIR para aproximar mejor la capacidad asistencial real.
