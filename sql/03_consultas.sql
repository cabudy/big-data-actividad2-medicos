-- =====================================================================
-- 03_consultas.sql · Práctica: médicos colegiados y hospitales en España
-- MySQL 8.0 · Base de datos medicos_es (esquema en 3FN)
-- Contenido: 3 vistas de apoyo + 20 consultas numeradas (Q01..Q20)
-- Autoría: borrador generado con Qwen y revisado/probado sobre los datos cargados.
-- Notas: los totales NO están almacenados (solo categorías hoja),
--        se calculan siempre con SUM. Divisiones protegidas con NULLIF.
--        Atributos de scraping usados: provincia.superficie_km2,
--        provincia.capital, provincia.num_municipios, colegio_medicos.web_url
-- =====================================================================

USE medicos_es;

-- ---------------------------------------------------------------------
-- VISTA 1 · Médicos, población y ratio por provincia y año
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_medicos_provincia_anio AS
SELECT
  p.cod_provincia                                             AS cod_provincia,
  p.nombre                                                    AS provincia,
  ca.nombre                                                   AS ccaa,
  med.anio                                                    AS anio,
  med.medicos_total                                           AS medicos_total,
  med.medicos_mujeres                                         AS medicos_mujeres,
  pob.habitantes                                              AS habitantes,
  ROUND(1000.0 * med.medicos_total / NULLIF(pob.habitantes, 0), 3) AS medicos_por_1000_hab
FROM provincia p
JOIN comunidad_autonoma ca
  ON ca.cod_ccaa = p.cod_ccaa
JOIN (
  SELECT
    ce.cod_provincia,
    ce.anio,
    SUM(ce.num_medicos)                                          AS medicos_total,
    SUM(CASE WHEN ce.sexo = 'M' THEN ce.num_medicos ELSE 0 END)   AS medicos_mujeres
  FROM colegiados_edad ce
  GROUP BY ce.cod_provincia, ce.anio
) med
  ON med.cod_provincia = p.cod_provincia
LEFT JOIN (
  SELECT po.cod_provincia, po.anio, SUM(po.habitantes) AS habitantes
  FROM poblacion po
  GROUP BY po.cod_provincia, po.anio
) pob
  ON pob.cod_provincia = med.cod_provincia
 AND pob.anio          = med.anio;

-- ---------------------------------------------------------------------
-- VISTA 2 · Hospitales y camas por provincia (público vs total)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_hospitales_provincia AS
SELECT
  p.cod_provincia                                                          AS cod_provincia,
  p.nombre                                                                 AS provincia,
  COUNT(h.cod_cnh)                                                         AS num_hospitales,
  COALESCE(SUM(h.camas), 0)                                                AS camas_totales,
  COALESCE(SUM(CASE WHEN d.es_publica = TRUE THEN h.camas ELSE 0 END), 0)   AS camas_publicas,
  COALESCE(SUM(CASE WHEN d.es_publica = TRUE THEN 1 ELSE 0 END), 0)         AS hospitales_publicos
FROM provincia p
LEFT JOIN municipio m
  ON m.cod_provincia = p.cod_provincia
LEFT JOIN hospital h
  ON h.cod_municipio = m.cod_municipio
LEFT JOIN dependencia_funcional d
  ON d.cod_dependencia = h.cod_dependencia
GROUP BY p.cod_provincia, p.nombre;

-- ---------------------------------------------------------------------
-- VISTA 3 · Envejecimiento del colectivo médico por provincia y año
--           ('No consta' tiene edad_min NULL y no entra en 55+/65+)
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_envejecimiento_provincia AS
SELECT
  p.cod_provincia                                                     AS cod_provincia,
  p.nombre                                                            AS provincia,
  ca.nombre                                                           AS ccaa,
  ce.anio                                                             AS anio,
  SUM(ce.num_medicos)                                                 AS medicos_total,
  SUM(CASE WHEN ge.edad_min >= 55 THEN ce.num_medicos ELSE 0 END)      AS medicos_55_mas,
  SUM(CASE WHEN ge.edad_min >= 65 THEN ce.num_medicos ELSE 0 END)      AS medicos_65_mas,
  ROUND(100.0 * SUM(CASE WHEN ge.edad_min >= 55 THEN ce.num_medicos ELSE 0 END)
        / NULLIF(SUM(ce.num_medicos), 0), 2)                          AS pct_55_mas,
  ROUND(100.0 * SUM(CASE WHEN ge.edad_min >= 65 THEN ce.num_medicos ELSE 0 END)
        / NULLIF(SUM(ce.num_medicos), 0), 2)                          AS pct_65_mas
FROM colegiados_edad ce
JOIN grupo_edad ge
  ON ge.id_grupo_edad = ce.id_grupo_edad
JOIN provincia p
  ON p.cod_provincia = ce.cod_provincia
JOIN comunidad_autonoma ca
  ON ca.cod_ccaa = p.cod_ccaa
GROUP BY p.cod_provincia, p.nombre, ca.nombre, ce.anio;

-- =====================================================================
-- CONSULTAS
-- =====================================================================

-- Q01: Evolución nacional 2011-2025: total de médicos, mujeres, % de mujeres,
--      población y médicos por 1.000 habitantes (CTEs + LEFT JOIN + agregaciones).
WITH nacional AS (
  SELECT
    ce.anio                                                       AS anio,
    SUM(ce.num_medicos)                                           AS medicos_total,
    SUM(CASE WHEN ce.sexo = 'M' THEN ce.num_medicos ELSE 0 END)    AS medicos_mujeres
  FROM colegiados_edad ce
  GROUP BY ce.anio
),
poblacion_nacional AS (
  SELECT po.anio AS anio, SUM(po.habitantes) AS habitantes
  FROM poblacion po
  GROUP BY po.anio
)
SELECT
  n.anio,
  n.medicos_total,
  n.medicos_mujeres,
  ROUND(100.0 * n.medicos_mujeres / NULLIF(n.medicos_total, 0), 2)   AS pct_mujeres,
  p.habitantes,
  ROUND(1000.0 * n.medicos_total / NULLIF(p.habitantes, 0), 3)       AS medicos_por_1000_hab
FROM nacional n
LEFT JOIN poblacion_nacional p ON p.anio = n.anio
ORDER BY n.anio;

-- Q02: Top 15 provincias por médicos/1.000 hab en 2025, comparadas con la media
--      provincial del mismo año (subconsulta escalar en el SELECT).
SELECT
  v.cod_provincia,
  v.provincia,
  v.ccaa,
  v.medicos_total,
  v.habitantes,
  v.medicos_por_1000_hab,
  (SELECT ROUND(AVG(v2.medicos_por_1000_hab), 3)
     FROM v_medicos_provincia_anio v2
    WHERE v2.anio = 2025)                                          AS media_provincial_2025,
  ROUND(v.medicos_por_1000_hab -
        (SELECT AVG(v3.medicos_por_1000_hab)
           FROM v_medicos_provincia_anio v3
          WHERE v3.anio = 2025), 3)                                AS diferencia_vs_media
FROM v_medicos_provincia_anio v
WHERE v.anio = 2025
ORDER BY v.medicos_por_1000_hab DESC
LIMIT 15;

-- Q03: Feminización por provincia y año: % de mujeres y variación interanual
--      en puntos porcentuales (función de ventana LAG + PARTITION BY).
WITH porcentaje AS (
  SELECT
    v.cod_provincia,
    v.provincia,
    v.anio,
    v.medicos_total,
    v.medicos_mujeres,
    ROUND(100.0 * v.medicos_mujeres / NULLIF(v.medicos_total, 0), 2) AS pct_mujeres
  FROM v_medicos_provincia_anio v
)
SELECT
  pc.cod_provincia,
  pc.provincia,
  pc.anio,
  pc.medicos_total,
  pc.medicos_mujeres,
  pc.pct_mujeres,
  LAG(pc.pct_mujeres) OVER (PARTITION BY pc.cod_provincia ORDER BY pc.anio) AS pct_mujeres_anio_anterior,
  ROUND(pc.pct_mujeres - LAG(pc.pct_mujeres)
        OVER (PARTITION BY pc.cod_provincia ORDER BY pc.anio), 2)           AS variacion_pp
FROM porcentaje pc
ORDER BY pc.provincia, pc.anio;

-- Q04: Envejecimiento del colectivo a nivel nacional: % de médicos de 55+ y 65+
--      por año, y volumen sin edad consignada (JOIN + CASE + agregaciones).
SELECT
  ce.anio                                                                        AS anio,
  SUM(ce.num_medicos)                                                            AS medicos_total,
  SUM(CASE WHEN ge.edad_min >= 55 THEN ce.num_medicos ELSE 0 END)                 AS medicos_55_mas,
  SUM(CASE WHEN ge.edad_min >= 65 THEN ce.num_medicos ELSE 0 END)                 AS medicos_65_mas,
  SUM(CASE WHEN ge.edad_min IS NULL THEN ce.num_medicos ELSE 0 END)               AS medicos_no_consta,
  ROUND(100.0 * SUM(CASE WHEN ge.edad_min >= 55 THEN ce.num_medicos ELSE 0 END)
        / NULLIF(SUM(ce.num_medicos), 0), 2)                                     AS pct_55_mas,
  ROUND(100.0 * SUM(CASE WHEN ge.edad_min >= 65 THEN ce.num_medicos ELSE 0 END)
        / NULLIF(SUM(ce.num_medicos), 0), 2)                                     AS pct_65_mas
FROM colegiados_edad ce
JOIN grupo_edad ge ON ge.id_grupo_edad = ce.id_grupo_edad
GROUP BY ce.anio
ORDER BY ce.anio;

-- Q05: Jubilados vs no jubilados por CCAA en 2025, solo CCAA con al menos
--      un 10 % de jubilados (JOIN de 4 tablas + CASE + HAVING).
SELECT
  ca.nombre                                                                       AS ccaa,
  SUM(CASE WHEN sl.nombre = 'Jubilado'    THEN cs.num_medicos ELSE 0 END)            AS jubilados,
  SUM(CASE WHEN sl.nombre = 'No jubilado' THEN cs.num_medicos ELSE 0 END)            AS no_jubilados,
  SUM(cs.num_medicos)                                                             AS medicos_total,
  ROUND(100.0 * SUM(CASE WHEN sl.nombre = 'Jubilado' THEN cs.num_medicos ELSE 0 END)
        / NULLIF(SUM(cs.num_medicos), 0), 2)                                        AS pct_jubilados
FROM colegiados_situacion cs
JOIN situacion_laboral sl ON sl.id_situacion  = cs.id_situacion
JOIN provincia p          ON p.cod_provincia  = cs.cod_provincia
JOIN comunidad_autonoma ca ON ca.cod_ccaa     = p.cod_ccaa
WHERE cs.anio = 2025
GROUP BY ca.cod_ccaa, ca.nombre
HAVING pct_jubilados >= 10.00
ORDER BY pct_jubilados DESC;

-- Q06: Variación del número de colegiados entre 2011 y 2025 por provincia
--      (dos CTEs agregados + JOIN + variación absoluta y relativa).
WITH inicio AS (
  SELECT ce.cod_provincia, SUM(ce.num_medicos) AS medicos_2011
  FROM colegiados_edad ce
  WHERE ce.anio = 2011
  GROUP BY ce.cod_provincia
),
fin AS (
  SELECT ce.cod_provincia, SUM(ce.num_medicos) AS medicos_2025
  FROM colegiados_edad ce
  WHERE ce.anio = 2025
  GROUP BY ce.cod_provincia
)
SELECT
  p.cod_provincia,
  p.nombre                                                              AS provincia,
  ca.nombre                                                             AS ccaa,
  i.medicos_2011,
  f.medicos_2025,
  f.medicos_2025 - i.medicos_2011                                        AS variacion_absoluta,
  ROUND(100.0 * (f.medicos_2025 - i.medicos_2011)
        / NULLIF(i.medicos_2011, 0), 2)                                  AS variacion_pct
FROM provincia p
JOIN comunidad_autonoma ca ON ca.cod_ccaa    = p.cod_ccaa
JOIN inicio i              ON i.cod_provincia = p.cod_provincia
JOIN fin f                 ON f.cod_provincia = p.cod_provincia
ORDER BY variacion_pct DESC;

-- Q07: Médicos por cama hospitalaria en 2025 y camas por 1.000 habitantes
--      (LEFT JOIN entre vistas; provincias sin catálogo quedan a NULL).
SELECT
  m.cod_provincia,
  m.provincia,
  m.ccaa,
  m.medicos_total,
  m.habitantes,
  h.num_hospitales,
  h.camas_totales,
  ROUND(m.medicos_total / NULLIF(h.camas_totales, 0), 2)      AS medicos_por_cama,
  ROUND(1000.0 * h.camas_totales / NULLIF(m.habitantes, 0), 3) AS camas_por_1000_hab
FROM v_medicos_provincia_anio m
LEFT JOIN v_hospitales_provincia h ON h.cod_provincia = m.cod_provincia
WHERE m.anio = 2025
ORDER BY medicos_por_cama DESC;

-- Q08: Provincias cuyo ratio médicos/1.000 hab en 2025 supera la media de su
--      propia CCAA (subconsulta correlacionada en SELECT y en WHERE).
SELECT
  v.cod_provincia,
  v.provincia,
  v.ccaa,
  v.medicos_por_1000_hab,
  (SELECT ROUND(AVG(v2.medicos_por_1000_hab), 3)
     FROM v_medicos_provincia_anio v2
    WHERE v2.ccaa = v.ccaa AND v2.anio = v.anio)               AS media_ccaa,
  ROUND(v.medicos_por_1000_hab -
        (SELECT AVG(v3.medicos_por_1000_hab)
           FROM v_medicos_provincia_anio v3
          WHERE v3.ccaa = v.ccaa AND v3.anio = v.anio), 3)      AS diferencia_vs_ccaa
FROM v_medicos_provincia_anio v
WHERE v.anio = 2025
  AND v.medicos_por_1000_hab > (SELECT AVG(v4.medicos_por_1000_hab)
                                  FROM v_medicos_provincia_anio v4
                                 WHERE v4.ccaa = v.ccaa AND v4.anio = v.anio)
ORDER BY v.ccaa, diferencia_vs_ccaa DESC;

-- Q09: SCRAPING (superficie_km2) · Densidad de médicos por km2 y densidad de
--      población en 2025; Ceuta y Melilla se excluyen por superficie NULL.
SELECT
  p.cod_provincia,
  p.nombre                                                        AS provincia,
  p.superficie_km2,
  v.medicos_total,
  v.habitantes,
  ROUND(v.medicos_total / NULLIF(p.superficie_km2, 0), 4)          AS medicos_por_km2,
  ROUND(v.habitantes    / NULLIF(p.superficie_km2, 0), 2)          AS habitantes_por_km2
FROM provincia p
JOIN v_medicos_provincia_anio v ON v.cod_provincia = p.cod_provincia
WHERE v.anio = 2025
  AND p.superficie_km2 IS NOT NULL
ORDER BY medicos_por_km2 DESC;

-- Q10: Ranking de provincias por ratio médicos/1.000 hab dentro de cada CCAA
--      (RANK + DENSE_RANK + PARTITION BY + subconsulta IN), top 3 por CCAA,
--      solo provincias con al menos un hospital público.
WITH clasificacion AS (
  SELECT
    v.cod_provincia,
    v.provincia,
    v.ccaa,
    v.medicos_por_1000_hab,
    RANK()       OVER (PARTITION BY v.ccaa ORDER BY v.medicos_por_1000_hab DESC) AS puesto_ccaa,
    DENSE_RANK() OVER (ORDER BY v.medicos_por_1000_hab DESC)                     AS puesto_nacional
  FROM v_medicos_provincia_anio v
  WHERE v.anio = 2025
    AND v.cod_provincia IN (
      SELECT m.cod_provincia
      FROM municipio m
      JOIN hospital h              ON h.cod_municipio   = m.cod_municipio
      JOIN dependencia_funcional d ON d.cod_dependencia = h.cod_dependencia
      WHERE d.es_publica = TRUE
    )
)
SELECT
  c.ccaa,
  c.puesto_ccaa,
  c.provincia,
  c.medicos_por_1000_hab,
  c.puesto_nacional
FROM clasificacion c
WHERE c.puesto_ccaa <= 3
ORDER BY c.ccaa, c.puesto_ccaa;

-- Q11: Hospitales y camas por clase de centro (CNH): públicos vs privados,
--      % de camas públicas y tamaño medio; solo clases con 5+ centros.
SELECT
  cc.cod_clase,
  cc.nombre                                                            AS clase_centro,
  COUNT(*)                                                             AS num_hospitales,
  SUM(CASE WHEN d.es_publica = TRUE THEN 1 ELSE 0 END)                  AS hospitales_publicos,
  SUM(CASE WHEN d.es_publica = TRUE THEN 0 ELSE 1 END)                  AS hospitales_privados,
  SUM(h.camas)                                                         AS camas_totales,
  SUM(CASE WHEN d.es_publica = TRUE THEN h.camas ELSE 0 END)            AS camas_publicas,
  ROUND(100.0 * SUM(CASE WHEN d.es_publica = TRUE THEN h.camas ELSE 0 END)
        / NULLIF(SUM(h.camas), 0), 2)                                  AS pct_camas_publicas,
  ROUND(AVG(h.camas), 1)                                               AS camas_medias
FROM hospital h
JOIN clase_centro cc          ON cc.cod_clase       = h.cod_clase
JOIN dependencia_funcional d  ON d.cod_dependencia  = h.cod_dependencia
GROUP BY cc.cod_clase, cc.nombre
HAVING COUNT(*) >= 5
ORDER BY camas_totales DESC;

-- Q12: SCRAPING (capital) · Hospital más grande de cada provincia y si está
--      en la capital provincial (ROW_NUMBER + PARTITION BY + CASE).
WITH ranking_hospitales AS (
  SELECT
    p.cod_provincia,
    p.nombre                AS provincia,
    p.capital               AS capital_provincial,
    p.cod_municipio_capital AS cod_capital,
    h.cod_municipio         AS cod_municipio_hospital,
    m.nombre                AS municipio_hospital,
    h.cod_cnh,
    h.nombre                AS hospital,
    h.camas,
    d.nombre                AS dependencia,
    d.es_publica,
    ROW_NUMBER() OVER (PARTITION BY p.cod_provincia
                       ORDER BY h.camas DESC, h.nombre) AS orden_camas
  FROM hospital h
  JOIN municipio m             ON m.cod_municipio   = h.cod_municipio
  JOIN provincia p             ON p.cod_provincia   = m.cod_provincia
  JOIN dependencia_funcional d ON d.cod_dependencia = h.cod_dependencia
)
SELECT
  r.cod_provincia,
  r.provincia,
  r.capital_provincial,
  r.municipio_hospital,
  r.hospital,
  r.camas,
  r.dependencia,
  CASE
    WHEN r.capital_provincial IS NULL              THEN 'Sin dato de capital (scraping)'
    WHEN r.cod_municipio_hospital = r.cod_capital  THEN 'En la capital'
    ELSE 'Fuera de la capital'
  END AS ubicacion_vs_capital
FROM ranking_hospitales r
WHERE r.orden_camas = 1
ORDER BY r.camas DESC;

-- Q13: Provincias sin ningún hospital privado (NOT EXISTS) que sí tienen datos
--      de colegiación en 2025 (EXISTS), con su oferta de camas y ratio médico.
SELECT
  p.cod_provincia,
  p.nombre                       AS provincia,
  ca.nombre                      AS ccaa,
  vh.num_hospitales,
  vh.camas_totales,
  v.medicos_total,
  v.medicos_por_1000_hab
FROM provincia p
JOIN comunidad_autonoma ca       ON ca.cod_ccaa      = p.cod_ccaa
LEFT JOIN v_hospitales_provincia vh ON vh.cod_provincia = p.cod_provincia
LEFT JOIN v_medicos_provincia_anio v
       ON v.cod_provincia = p.cod_provincia AND v.anio = 2025
WHERE NOT EXISTS (
        SELECT 1
        FROM hospital h
        JOIN municipio m             ON m.cod_municipio   = h.cod_municipio
        JOIN dependencia_funcional d ON d.cod_dependencia = h.cod_dependencia
        WHERE m.cod_provincia = p.cod_provincia
          AND d.es_publica = FALSE
      )
  AND EXISTS (
        SELECT 1
        FROM colegiados_edad ce
        WHERE ce.cod_provincia = p.cod_provincia
          AND ce.anio = 2025
      )
ORDER BY p.nombre;

-- Q14: SCRAPING (colegio_medicos.web_url) · Cobertura del catálogo de colegios
--      por CCAA: colegios localizados, colegios con web y médicos por colegio;
--      solo CCAA pluriprovinciales (LEFT JOIN + CASE + HAVING).
SELECT
  ca.nombre                                                                 AS ccaa,
  COUNT(p.cod_provincia)                                                    AS provincias,
  COUNT(c.id_colegio)                                                       AS colegios_catalogados,
  SUM(CASE WHEN c.web_url IS NOT NULL THEN 1 ELSE 0 END)                     AS colegios_con_web,
  ROUND(100.0 * SUM(CASE WHEN c.web_url IS NOT NULL THEN 1 ELSE 0 END)
        / NULLIF(COUNT(c.id_colegio), 0), 2)                                AS pct_colegios_con_web,
  SUM(COALESCE(v.medicos_total, 0))                                         AS medicos_2025,
  ROUND(SUM(COALESCE(v.medicos_total, 0)) / NULLIF(COUNT(c.id_colegio), 0), 0) AS medicos_por_colegio
FROM comunidad_autonoma ca
JOIN provincia p ON p.cod_ccaa = ca.cod_ccaa
LEFT JOIN colegio_medicos c ON c.cod_provincia = p.cod_provincia
LEFT JOIN v_medicos_provincia_anio v
       ON v.cod_provincia = p.cod_provincia AND v.anio = 2025
GROUP BY ca.cod_ccaa, ca.nombre
HAVING COUNT(p.cod_provincia) > 1
ORDER BY medicos_2025 DESC;

-- Q15: SCRAPING (num_municipios + web_url) · Carga potencial de médicos por
--      municipio en 2025: 20 provincias con menos médicos por municipio.
SELECT
  p.cod_provincia,
  p.nombre                                                     AS provincia,
  p.capital                                                    AS capital_provincial,
  p.num_municipios,
  c.nombre                                                     AS colegio_provincial,
  c.web_url,
  v.medicos_total,
  ROUND(v.medicos_total / NULLIF(p.num_municipios, 0), 1)        AS medicos_por_municipio,
  ROUND(v.habitantes    / NULLIF(p.num_municipios, 0), 1)        AS habitantes_por_municipio
FROM provincia p
JOIN v_medicos_provincia_anio v ON v.cod_provincia = p.cod_provincia
LEFT JOIN colegio_medicos c     ON c.cod_provincia = p.cod_provincia
WHERE v.anio = 2025
  AND p.num_municipios IS NOT NULL
ORDER BY medicos_por_municipio ASC
LIMIT 20;

-- Q16: Variación interanual 2024→2025 por CCAA con DOS CTEs ENCADENADOS
--      (agregación → LAG → cálculo final de variación).
WITH medicos_ccaa AS (
  SELECT
    ca.cod_ccaa           AS cod_ccaa,
    ca.nombre             AS ccaa,
    ce.anio               AS anio,
    SUM(ce.num_medicos)   AS medicos
  FROM colegiados_edad ce
  JOIN provincia p           ON p.cod_provincia = ce.cod_provincia
  JOIN comunidad_autonoma ca ON ca.cod_ccaa     = p.cod_ccaa
  GROUP BY ca.cod_ccaa, ca.nombre, ce.anio
),
medicos_con_anterior AS (
  SELECT
    mc.cod_ccaa,
    mc.ccaa,
    mc.anio,
    mc.medicos,
    LAG(mc.medicos) OVER (PARTITION BY mc.cod_ccaa ORDER BY mc.anio) AS medicos_anio_anterior
  FROM medicos_ccaa mc
)
SELECT
  ma.ccaa,
  ma.anio,
  ma.medicos,
  ma.medicos_anio_anterior,
  ma.medicos - ma.medicos_anio_anterior                                   AS variacion_absoluta,
  ROUND(100.0 * (ma.medicos - ma.medicos_anio_anterior)
        / NULLIF(ma.medicos_anio_anterior, 0), 2)                         AS variacion_pct
FROM medicos_con_anterior ma
WHERE ma.anio = 2025
ORDER BY variacion_pct DESC;

-- Q17: Media móvil de 3 años del ratio nacional médicos/1.000 hab
--      (CTE + ventana AVG con marco ROWS BETWEEN 2 PRECEDING AND CURRENT ROW).
WITH nacional AS (
  SELECT
    v.anio                  AS anio,
    SUM(v.medicos_total)    AS medicos_total,
    SUM(v.habitantes)       AS habitantes
  FROM v_medicos_provincia_anio v
  GROUP BY v.anio
)
SELECT
  n.anio,
  n.medicos_total,
  n.habitantes,
  ROUND(1000.0 * n.medicos_total / NULLIF(n.habitantes, 0), 3) AS medicos_por_1000_hab,
  ROUND(AVG(1000.0 * n.medicos_total / NULLIF(n.habitantes, 0))
        OVER (ORDER BY n.anio ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 3) AS media_movil_3_anios
FROM nacional n
ORDER BY n.anio;

-- Q18: Cuartiles de envejecimiento (NTILE) de las provincias en 2025 según el
--      % de médicos de 65+, con estadísticos por cuartil (CTEs encadenados).
WITH envejecimiento_2025 AS (
  SELECT
    e.cod_provincia,
    e.provincia,
    e.ccaa,
    e.medicos_total,
    e.pct_65_mas
  FROM v_envejecimiento_provincia e
  WHERE e.anio = 2025
    AND e.pct_65_mas IS NOT NULL
),
cuartiles AS (
  SELECT
    e.cod_provincia,
    e.provincia,
    e.ccaa,
    e.medicos_total,
    e.pct_65_mas,
    NTILE(4) OVER (ORDER BY e.pct_65_mas DESC) AS cuartil_envejecimiento
  FROM envejecimiento_2025 e
)
SELECT
  c.cuartil_envejecimiento,
  COUNT(*)                                       AS num_provincias,
  ROUND(AVG(c.pct_65_mas), 2)                    AS pct_65_mas_medio,
  MIN(c.pct_65_mas)                              AS pct_65_mas_min,
  MAX(c.pct_65_mas)                              AS pct_65_mas_max,
  SUM(c.medicos_total)                           AS medicos_total,
  GROUP_CONCAT(c.provincia ORDER BY c.provincia SEPARATOR ', ') AS provincias
FROM cuartiles c
GROUP BY c.cuartil_envejecimiento
ORDER BY c.cuartil_envejecimiento;

-- Q19: Camas acumuladas por CCAA (SUM OVER con marco acumulado) y peso de cada
--      provincia sobre el total de camas de su comunidad.
SELECT
  ca.nombre                                                       AS ccaa,
  vh.provincia,
  vh.num_hospitales,
  vh.camas_totales,
  vh.camas_publicas,
  SUM(vh.camas_totales) OVER (
    PARTITION BY ca.cod_ccaa
    ORDER BY vh.camas_totales DESC, vh.provincia
    ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
  )                                                               AS camas_acumuladas_ccaa,
  SUM(vh.camas_totales) OVER (PARTITION BY ca.cod_ccaa)            AS camas_ccaa,
  ROUND(100.0 * vh.camas_totales
        / NULLIF(SUM(vh.camas_totales) OVER (PARTITION BY ca.cod_ccaa), 0), 2) AS pct_camas_ccaa
FROM v_hospitales_provincia vh
JOIN provincia p           ON p.cod_provincia = vh.cod_provincia
JOIN comunidad_autonoma ca ON ca.cod_ccaa     = p.cod_ccaa
ORDER BY ccaa, vh.camas_totales DESC;

-- Q20: SCRAPING (capital + num_municipios) · ¿La capital provincial concentra
--      hospitales? Conteo de hospitales en la capital y clasificación del caso.
WITH hospitales_capital AS (
  SELECT
    p.cod_provincia           AS cod_provincia,
    COUNT(h.cod_cnh)          AS hospitales_en_capital,
    COALESCE(SUM(h.camas), 0) AS camas_en_capital
  FROM provincia p
  LEFT JOIN hospital h
         ON h.cod_municipio = p.cod_municipio_capital   -- capital scrapeada resuelta como FK
  GROUP BY p.cod_provincia
)
SELECT
  p.cod_provincia,
  p.nombre                        AS provincia,
  p.capital                       AS capital_provincial,
  p.num_municipios,
  hc.hospitales_en_capital,
  hc.camas_en_capital,
  vh.num_hospitales               AS hospitales_provincia,
  vh.camas_totales                AS camas_provincia,
  ROUND(100.0 * hc.camas_en_capital / NULLIF(vh.camas_totales, 0), 2) AS pct_camas_en_capital,
  CASE
    WHEN p.capital IS NULL             THEN 'Sin capital informada (scraping)'
    WHEN hc.hospitales_en_capital = 0  THEN 'Capital sin hospital'
    WHEN hc.hospitales_en_capital = 1  THEN 'Capital con un hospital'
    ELSE 'Capital con varios hospitales'
  END                             AS situacion_capital
FROM provincia p
JOIN hospitales_capital hc          ON hc.cod_provincia = p.cod_provincia
LEFT JOIN v_hospitales_provincia vh ON vh.cod_provincia = p.cod_provincia
ORDER BY hc.hospitales_en_capital ASC, p.nombre;
