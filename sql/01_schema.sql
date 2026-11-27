-- =====================================================================
-- 01_schema.sql  ·  Médicos colegiados y hospitales en España
-- MySQL 8.0  ·  Modelo en 3FN (dimensiones + hechos)
-- Ejecutar con el usuario etl_medicos (ver sql/00_crear_usuario.sql)
-- =====================================================================

DROP DATABASE IF EXISTS medicos_es;
CREATE DATABASE medicos_es
  DEFAULT CHARACTER SET utf8mb4
  DEFAULT COLLATE utf8mb4_spanish_ci;
USE medicos_es;

-- ---------------------------------------------------------------------
-- Trazabilidad: de dónde viene cada dato (dataset, API o scraping)
-- ---------------------------------------------------------------------
CREATE TABLE fuente (
  id_fuente        SMALLINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  nombre           VARCHAR(120)  NOT NULL,
  organismo        VARCHAR(120)  NOT NULL,
  url              VARCHAR(500)  NOT NULL,
  tipo             ENUM('dataset','api','scraping') NOT NULL,
  fecha_extraccion DATE          NOT NULL,
  licencia         VARCHAR(120)  NULL,
  CONSTRAINT uq_fuente_url UNIQUE (url(255))
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- DIMENSIONES GEOGRÁFICAS
-- ---------------------------------------------------------------------
CREATE TABLE comunidad_autonoma (
  cod_ccaa  CHAR(2)      NOT NULL PRIMARY KEY,       -- código INE (01..19)
  nombre    VARCHAR(60)  NOT NULL,
  CONSTRAINT uq_ccaa_nombre UNIQUE (nombre),
  CONSTRAINT ck_ccaa_cod CHECK (cod_ccaa REGEXP '^[0-9]{2}$')
) ENGINE=InnoDB;

CREATE TABLE provincia (
  cod_provincia      CHAR(2)       NOT NULL PRIMARY KEY,   -- código INE (01..52)
  nombre             VARCHAR(60)   NOT NULL,
  nombre_normalizado VARCHAR(60)   NOT NULL,               -- clave de emparejamiento del scraping
  cod_ccaa           CHAR(2)       NOT NULL,
  -- Atributos enriquecidos por web scraping (Wikipedia)
  capital            VARCHAR(60)   NULL,
  num_municipios     SMALLINT UNSIGNED NULL,
  superficie_km2     DECIMAL(9,2)  NULL,
  cod_municipio_capital CHAR(5)    NULL,                  -- capital scrapeada resuelta contra municipio (FK, se añade tras crear municipio)
  id_fuente_scraping SMALLINT UNSIGNED NULL,
  CONSTRAINT uq_provincia_norm UNIQUE (nombre_normalizado),
  CONSTRAINT fk_prov_ccaa   FOREIGN KEY (cod_ccaa) REFERENCES comunidad_autonoma(cod_ccaa)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_prov_fuente FOREIGN KEY (id_fuente_scraping) REFERENCES fuente(id_fuente)
    ON UPDATE CASCADE ON DELETE SET NULL,
  CONSTRAINT ck_prov_cod  CHECK (cod_provincia REGEXP '^[0-9]{2}$'),
  CONSTRAINT ck_prov_sup  CHECK (superficie_km2 IS NULL OR superficie_km2 > 0)
) ENGINE=InnoDB;

CREATE TABLE municipio (
  cod_municipio  CHAR(5)      NOT NULL PRIMARY KEY,      -- código INE (provincia + 3 dígitos)
  nombre         VARCHAR(100) NOT NULL,
  cod_provincia  CHAR(2)      NOT NULL,
  CONSTRAINT fk_mun_prov FOREIGN KEY (cod_provincia) REFERENCES provincia(cod_provincia)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT ck_mun_cod CHECK (cod_municipio REGEXP '^[0-9]{5}$'),
  INDEX ix_mun_prov (cod_provincia)
) ENGINE=InnoDB;

-- FK circular provincia <-> municipio: la capital se añade después de crear municipio
ALTER TABLE provincia
  ADD CONSTRAINT fk_prov_capital FOREIGN KEY (cod_municipio_capital) REFERENCES municipio(cod_municipio)
    ON UPDATE CASCADE ON DELETE SET NULL;

-- Colegio Oficial de Médicos provincial (catálogo obtenido por scraping del CGCOM)
-- Relación 1:1 con provincia (un colegio por provincia).
CREATE TABLE colegio_medicos (
  id_colegio     TINYINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
  cod_provincia  CHAR(2)       NOT NULL,
  nombre         VARCHAR(150)  NOT NULL,
  web_url        VARCHAR(255)  NULL,
  id_fuente      SMALLINT UNSIGNED NOT NULL,
  CONSTRAINT uq_colegio_prov UNIQUE (cod_provincia),
  CONSTRAINT fk_col_prov   FOREIGN KEY (cod_provincia) REFERENCES provincia(cod_provincia)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_col_fuente FOREIGN KEY (id_fuente) REFERENCES fuente(id_fuente)
    ON UPDATE CASCADE ON DELETE RESTRICT
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- DIMENSIONES DE CLASIFICACIÓN (catálogos)
-- ---------------------------------------------------------------------
CREATE TABLE grupo_edad (
  id_grupo_edad  TINYINT UNSIGNED PRIMARY KEY,
  etiqueta       VARCHAR(30)  NOT NULL,          -- p.ej. 'De 35 a 44 años'
  edad_min       TINYINT UNSIGNED NULL,          -- NULL = sin límite / no consta
  edad_max       TINYINT UNSIGNED NULL,
  orden          TINYINT UNSIGNED NOT NULL,
  CONSTRAINT uq_grupo_edad UNIQUE (etiqueta),
  CONSTRAINT ck_grupo_rango CHECK (edad_min IS NULL OR edad_max IS NULL OR edad_min <= edad_max)
) ENGINE=InnoDB;

CREATE TABLE situacion_laboral (
  id_situacion  TINYINT UNSIGNED PRIMARY KEY,
  nombre        VARCHAR(40) NOT NULL,            -- 'No jubilado' / 'Jubilado'
  CONSTRAINT uq_situacion UNIQUE (nombre)
) ENGINE=InnoDB;

CREATE TABLE clase_centro (
  cod_clase  SMALLINT UNSIGNED PRIMARY KEY,      -- finalidad asistencial (CNH)
  nombre     VARCHAR(120) NOT NULL,
  CONSTRAINT uq_clase UNIQUE (nombre)
) ENGINE=InnoDB;

CREATE TABLE dependencia_funcional (
  cod_dependencia  SMALLINT UNSIGNED PRIMARY KEY,
  nombre           VARCHAR(150) NOT NULL,
  es_publica       BOOLEAN NOT NULL,             -- derivado en ETL: SNS / organismos públicos
  CONSTRAINT uq_dependencia UNIQUE (nombre)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- HECHOS
-- ---------------------------------------------------------------------
-- Médicos colegiados por provincia, año, sexo y grupo de edad (INE EPS)
-- Solo se guardan categorías hoja (sin 'Total'): los totales se obtienen con SUM
-- para no almacenar datos derivados (3FN).
CREATE TABLE colegiados_edad (
  cod_provincia  CHAR(2)          NOT NULL,
  anio           SMALLINT UNSIGNED NOT NULL,
  sexo           CHAR(1)          NOT NULL,       -- 'H' / 'M'
  id_grupo_edad  TINYINT UNSIGNED NOT NULL,
  num_medicos    INT UNSIGNED     NOT NULL,
  id_fuente      SMALLINT UNSIGNED NOT NULL,
  PRIMARY KEY (cod_provincia, anio, sexo, id_grupo_edad),
  CONSTRAINT fk_ce_prov   FOREIGN KEY (cod_provincia) REFERENCES provincia(cod_provincia)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_ce_edad   FOREIGN KEY (id_grupo_edad) REFERENCES grupo_edad(id_grupo_edad)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_ce_fuente FOREIGN KEY (id_fuente) REFERENCES fuente(id_fuente),
  CONSTRAINT ck_ce_sexo CHECK (sexo IN ('H','M')),
  CONSTRAINT ck_ce_anio CHECK (anio BETWEEN 1990 AND 2100),
  INDEX ix_ce_anio (anio),
  INDEX ix_ce_edad (id_grupo_edad)
) ENGINE=InnoDB;

-- Médicos colegiados por provincia, año, sexo y situación laboral (INE EPS)
CREATE TABLE colegiados_situacion (
  cod_provincia  CHAR(2)          NOT NULL,
  anio           SMALLINT UNSIGNED NOT NULL,
  sexo           CHAR(1)          NOT NULL,
  id_situacion   TINYINT UNSIGNED NOT NULL,
  num_medicos    INT UNSIGNED     NOT NULL,
  id_fuente      SMALLINT UNSIGNED NOT NULL,
  PRIMARY KEY (cod_provincia, anio, sexo, id_situacion),
  CONSTRAINT fk_cs_prov   FOREIGN KEY (cod_provincia) REFERENCES provincia(cod_provincia)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_cs_sit    FOREIGN KEY (id_situacion) REFERENCES situacion_laboral(id_situacion)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_cs_fuente FOREIGN KEY (id_fuente) REFERENCES fuente(id_fuente),
  CONSTRAINT ck_cs_sexo CHECK (sexo IN ('H','M')),
  CONSTRAINT ck_cs_anio CHECK (anio BETWEEN 1990 AND 2100),
  INDEX ix_cs_anio (anio)
) ENGINE=InnoDB;

-- Población residente a 1 de enero (INE, Estadística Continua de Población)
CREATE TABLE poblacion (
  cod_provincia  CHAR(2)           NOT NULL,
  anio           SMALLINT UNSIGNED NOT NULL,
  sexo           CHAR(1)           NOT NULL,
  habitantes     INT UNSIGNED      NOT NULL,
  id_fuente      SMALLINT UNSIGNED NOT NULL,
  PRIMARY KEY (cod_provincia, anio, sexo),
  CONSTRAINT fk_pob_prov   FOREIGN KEY (cod_provincia) REFERENCES provincia(cod_provincia)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_pob_fuente FOREIGN KEY (id_fuente) REFERENCES fuente(id_fuente),
  CONSTRAINT ck_pob_sexo CHECK (sexo IN ('H','M')),
  INDEX ix_pob_anio (anio)
) ENGINE=InnoDB;

-- Hospitales del Catálogo Nacional de Hospitales (Ministerio de Sanidad)
CREATE TABLE hospital (
  cod_cnh          INT UNSIGNED      NOT NULL PRIMARY KEY,
  nombre           VARCHAR(200)      NOT NULL,
  direccion        VARCHAR(200)      NULL,
  codigo_postal    CHAR(5)           NULL,
  cod_municipio    CHAR(5)           NOT NULL,
  cod_clase        SMALLINT UNSIGNED NOT NULL,
  cod_dependencia  SMALLINT UNSIGNED NOT NULL,
  camas            SMALLINT UNSIGNED NOT NULL,
  forma_complejo   BOOLEAN           NOT NULL DEFAULT FALSE,
  anio_catalogo    SMALLINT UNSIGNED NOT NULL,
  id_fuente        SMALLINT UNSIGNED NOT NULL,
  CONSTRAINT fk_hosp_mun    FOREIGN KEY (cod_municipio)   REFERENCES municipio(cod_municipio)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_hosp_clase  FOREIGN KEY (cod_clase)       REFERENCES clase_centro(cod_clase)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_hosp_dep    FOREIGN KEY (cod_dependencia) REFERENCES dependencia_funcional(cod_dependencia)
    ON UPDATE CASCADE ON DELETE RESTRICT,
  CONSTRAINT fk_hosp_fuente FOREIGN KEY (id_fuente) REFERENCES fuente(id_fuente),
  CONSTRAINT ck_hosp_cp CHECK (codigo_postal IS NULL OR codigo_postal REGEXP '^[0-9]{5}$'),
  INDEX ix_hosp_mun   (cod_municipio),
  INDEX ix_hosp_clase (cod_clase),
  INDEX ix_hosp_dep   (cod_dependencia)
) ENGINE=InnoDB;

-- ---------------------------------------------------------------------
-- BASE DE STAGING (cargas en bruto, sin restricciones; ver ETL)
-- ---------------------------------------------------------------------
CREATE DATABASE IF NOT EXISTS medicos_es_staging
  DEFAULT CHARACTER SET utf8mb4 DEFAULT COLLATE utf8mb4_spanish_ci;
