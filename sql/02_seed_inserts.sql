-- =====================================================================
-- 02_seed_inserts.sql  ·  Datos de prueba (una o dos filas por tabla)
-- Ejecutar sobre una BD recién creada con 01_schema.sql:
--     python src/db.py sql/01_schema.sql
--     python src/db.py sql/02_seed_inserts.sql medicos_es
-- Orden de inserción respetando las claves foráneas.
-- NOTA: son datos de ejemplo coherentes (Comunidad de Madrid). Los datos
-- reales se cargan con notebooks/etl_medicos.ipynb (que vacía antes las tablas).
-- =====================================================================
USE medicos_es;

-- 1) Trazabilidad
INSERT INTO fuente (id_fuente, nombre, organismo, url, tipo, fecha_extraccion, licencia) VALUES
 (1, 'INE - Estadística de Profesionales Sanitarios Colegiados (EPS)', 'INE',
     'https://www.ine.es/dyngs/INEbase/operacion.htm?c=Estadistica_C&cid=1254736176781&menu=resultados&idp=1254735573175',
     'dataset', '2026-11-26', 'Reutilización INE (CC BY 4.0)'),
 (2, 'Wikipedia - Provincia (España)', 'Wikipedia',
     'https://es.wikipedia.org/wiki/Provincia_(Espa%C3%B1a)', 'scraping', '2026-11-26', 'CC BY-SA 4.0'),
 (3, 'CGCOM - Colegios oficiales de médicos (mapa)', 'Consejo General de Colegios Oficiales de Médicos',
     'https://www.cgcom.es/colegios-mapa', 'scraping', '2026-11-26', 'Web pública (uso académico)'),
 (4, 'Catálogo Nacional de Hospitales 2025', 'Ministerio de Sanidad',
     'https://www.sanidad.gob.es/ciudadanos/prestaciones/centrosServiciosSNS/hospitales/docs/CNH_2025.xlsx',
     'dataset', '2026-11-26', 'Reutilización de información del sector público'),
 (5, 'INE - Estadística Continua de Población (ECP)', 'INE',
     'https://servicios.ine.es/wstempus/js/ES/DATOS_TABLA/2852', 'api', '2026-11-26', 'Reutilización INE (CC BY 4.0)');

-- 2) Geografía
INSERT INTO comunidad_autonoma (cod_ccaa, nombre) VALUES
 ('13', 'Comunidad de Madrid');

INSERT INTO provincia (cod_provincia, nombre, nombre_normalizado, cod_ccaa, capital, num_municipios, superficie_km2, id_fuente_scraping) VALUES
 ('28', 'Madrid', 'madrid', '13', 'Madrid', 179, 8028.00, 2);

INSERT INTO municipio (cod_municipio, nombre, cod_provincia) VALUES
 ('28079', 'Madrid', '28'),
 ('28005', 'Alcalá de Henares', '28');

INSERT INTO colegio_medicos (id_colegio, cod_provincia, nombre, web_url, id_fuente) VALUES
 (28, '28', 'Colegio Oficial de Médicos de Madrid', 'https://www.icomem.es/', 3);

-- 3) Catálogos
INSERT INTO grupo_edad (id_grupo_edad, etiqueta, edad_min, edad_max, orden) VALUES
 (1, 'Menores de 35 años', NULL, 34, 1),
 (2, 'De 35 a 44 años', 35, 44, 2),
 (7, 'No consta', NULL, NULL, 7);

INSERT INTO situacion_laboral (id_situacion, nombre) VALUES
 (1, 'No jubilado'),
 (2, 'Jubilado');

INSERT INTO clase_centro (cod_clase, nombre) VALUES
 (11, 'Hospitales Generales');

INSERT INTO dependencia_funcional (cod_dependencia, nombre, es_publica) VALUES
 (2, 'Servicios e Institutos de Salud de Las Comunidades Autónomas', TRUE),
 (20, 'Privados', FALSE);

-- 4) Hechos (cifras ficticias de prueba)
INSERT INTO colegiados_edad (cod_provincia, anio, sexo, id_grupo_edad, num_medicos, id_fuente) VALUES
 ('28', 2025, 'H', 1, 1500, 1),
 ('28', 2025, 'M', 1, 2100, 1),
 ('28', 2025, 'H', 2, 2600, 1);

INSERT INTO colegiados_situacion (cod_provincia, anio, sexo, id_situacion, num_medicos, id_fuente) VALUES
 ('28', 2025, 'H', 1, 9000, 1),
 ('28', 2025, 'M', 1, 11000, 1),
 ('28', 2025, 'H', 2, 3000, 1);

INSERT INTO poblacion (cod_provincia, anio, sexo, habitantes, id_fuente) VALUES
 ('28', 2025, 'H', 3300000, 5),
 ('28', 2025, 'M', 3600000, 5);

INSERT INTO hospital (cod_cnh, nombre, direccion, codigo_postal, cod_municipio, cod_clase, cod_dependencia, camas, forma_complejo, anio_catalogo, id_fuente) VALUES
 (280001, 'Hospital de Ejemplo La Paz', 'Paseo de la Castellana 261', '28046', '28079', 11, 2, 1200, TRUE, 2025, 4),
 (280002, 'Clínica Privada de Ejemplo', 'Calle de Alcalá 100', '28009', '28079', 11, 20, 80, FALSE, 2025, 4);
