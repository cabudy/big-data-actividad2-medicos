# Modelo E/R – Médicos colegiados y hospitales en España (medicos_es)

Modelo relacional derivado de `sql/01_schema.sql` (13 tablas, 18 claves foráneas).
Los atributos marcados con `*` (cursiva en el PNG) proceden del web scraping.

```mermaid
erDiagram
    fuente {
        smallint id_fuente PK
        varchar nombre
        varchar organismo
        varchar url
        enum tipo
        date fecha_extraccion
        varchar licencia
    }
    comunidad_autonoma {
        char cod_ccaa PK
        varchar nombre
    }
    provincia {
        char cod_provincia PK
        varchar nombre
        varchar nombre_normalizado
        char cod_ccaa FK
        varchar capital "scraping"
        smallint num_municipios "scraping"
        decimal superficie_km2 "scraping"
        char cod_municipio_capital FK "scraping resuelto"
        smallint id_fuente_scraping FK "scraping"
    }
    municipio {
        char cod_municipio PK
        varchar nombre
        char cod_provincia FK
    }
    colegio_medicos {
        tinyint id_colegio PK "scraping"
        char cod_provincia FK "scraping, UNIQUE"
        varchar nombre "scraping"
        varchar web_url "scraping"
        smallint id_fuente FK "scraping"
    }
    grupo_edad {
        tinyint id_grupo_edad PK
        varchar etiqueta
        tinyint edad_min
        tinyint edad_max
        tinyint orden
    }
    situacion_laboral {
        tinyint id_situacion PK
        varchar nombre
    }
    clase_centro {
        smallint cod_clase PK
        varchar nombre
    }
    dependencia_funcional {
        smallint cod_dependencia PK
        varchar nombre
        boolean es_publica
    }
    colegiados_edad {
        char cod_provincia PK, FK
        smallint anio PK
        char sexo PK
        tinyint id_grupo_edad PK, FK
        int num_medicos
        smallint id_fuente FK
    }
    colegiados_situacion {
        char cod_provincia PK, FK
        smallint anio PK
        char sexo PK
        tinyint id_situacion PK, FK
        int num_medicos
        smallint id_fuente FK
    }
    poblacion {
        char cod_provincia PK, FK
        smallint anio PK
        char sexo PK
        int habitantes
        smallint id_fuente FK
    }
    hospital {
        int cod_cnh PK
        varchar nombre
        varchar direccion
        char codigo_postal
        char cod_municipio FK
        smallint cod_clase FK
        smallint cod_dependencia FK
        smallint camas
        boolean forma_complejo
        smallint anio_catalogo
        smallint id_fuente FK
    }

    comunidad_autonoma ||--o{ provincia : "contiene"
    provincia ||--o{ municipio : "contiene"
    municipio |o--o| provincia : "es capital de"
    provincia ||--|| colegio_medicos : "1:1 (UNIQUE)"
    provincia ||--o{ colegiados_edad : ""
    grupo_edad ||--o{ colegiados_edad : ""
    provincia ||--o{ colegiados_situacion : ""
    situacion_laboral ||--o{ colegiados_situacion : ""
    provincia ||--o{ poblacion : ""
    municipio ||--o{ hospital : ""
    clase_centro ||--o{ hospital : ""
    dependencia_funcional ||--o{ hospital : ""
    fuente ||--o{ provincia : "id_fuente_scraping (opcional)"
    fuente ||--o{ colegio_medicos : "trazabilidad"
    fuente ||--o{ colegiados_edad : "trazabilidad"
    fuente ||--o{ colegiados_situacion : "trazabilidad"
    fuente ||--o{ poblacion : "trazabilidad"
    fuente ||--o{ hospital : "trazabilidad"
```

Notas de cardinalidad: en `A ||--o{ B`, un registro de A se relaciona con cero o más de B (B referencia a A). `colegio_medicos` tiene `UNIQUE (cod_provincia)`, por lo que la relación con `provincia` es 1:1. Las FK hacia `fuente` se modelan como relaciones de trazabilidad.
