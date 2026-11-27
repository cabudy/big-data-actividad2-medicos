# Reglas de calidad y decisiones de limpieza

Implementadas y ejecutadas automáticamente en `notebooks/etl_medicos.ipynb` (sección 3, con `assert`).

## Decisiones de limpieza
| Tema | Decisión |
|---|---|
| Códigos INE | Provincia a 2 dígitos (`4.0` → `04`); municipio a 5 dígitos: el CNH usa 6 (con dígito de control), se conservan los 5 primeros. |
| Nombres de provincia | Clave `nombre_normalizado` (minúsculas, sin tildes ni artículos, con alias: araba/álava, bizkaia/vizcaya, alacant, castelló, a coruña, illes balears, orense...). Emparejamiento CNH / INE / Wikipedia / CGCOM verificado: 0 no emparejados sobre 52. |
| Comunidades | Nombres abreviados del CNH normalizados («Ppdo. de Asturias», «C. Foral de Navarra», «Madrid»). |
| Sexo | `Hombres`/`Varones` (2011) → `H`; `Mujeres` → `M`. Todos los años 2011-2025 tienen desglose por sexo. |
| Categorías INE | Solo categorías hoja y sexo H/M: se descartan las filas `Total` (se recalculan con `SUM`, 3FN). |
| «No consta» | Se conserva en edad (`edad_min`/`edad_max` NULL) y en situación laboral (44 casos): sin ellas las sumas no cuadrarían con el INE. |
| Grupos de edad | `Menores de 35` → min NULL, max 34; `70 y más` → min 70, max NULL. |
| Clase de centro | `C11`…`C190` → entero (11…190). |
| `es_publica` | TRUE para dependencias 1-8 (Ingesa, servicios de salud de CCAA, otros públicos estatales/autonómicos, diputación/cabildo, municipio, Defensa, otros organismos públicos); FALSE para 20 (privados), 21 (mutuas) y 22 (ONG, donde se engloban Cruz Roja/Iglesia, que el CNH no distingue). |
| Hospital | CP con `zfill(5)`; dirección sin espacios sobrantes ni guion final (`"Calle X 22 -"`); `S/N` → booleano; erratas corregidas (`u o rganismos`). |
| Scraping | Se elimina texto oculto de ordenación (`display:none`, `&&&&07113886`), notas `[1]`, `nbsp` y separadores de miles. `robots.txt` respetado, pausa de 2 s, reintentos con backoff, HTML guardado con fecha. |
| Ceuta y Melilla | No están en la tabla de provincias de Wikipedia: `capital` y `num_municipios` = NULL (documentado); `superficie_km2` sí (anexo de superficies). |
| Capital → FK | El texto de la capital scrapeado se resuelve contra `municipio` (`provincia.cod_municipio_capital`): coincidencia exacta primero y, si no, variantes (cooficiales `X/Y`, artículo pospuesto `Coruña, A`, guiones) más un diccionario de exónimos (Gerona→Girona, Lérida→Lleida, Orense→Ourense, La Coruña→A Coruña, Palma de Mallorca→Palma, Castellón→Castelló de la Plana). 50/50 resueltas. |
| Nº de municipios | Se cuenta en cada anexo provincial de Wikipedia; se contrasta con el CNH (3 provincias difieren: Málaga -1, Navarra +3, Vizcaya +1; informativo). |

## Reglas automáticas (todas deben cumplirse)
1. **Conteos**: 52 provincias, 19 CCAA, 52 colegios, 7 grupos de edad, 52×15×2×7 filas de `colegiados_edad`, 52×15×2×3 de `colegiados_situacion`, 52×16×2 de `poblacion`, filas de hospital = filas del CNH.
2. **Nulos**: ninguna columna `NOT NULL` con valores nulos.
3. **Unicidad**: claves primarias sin duplicados; `nombre_normalizado` único; un colegio por provincia.
4. **Integridad referencial**: 0 huérfanos en las 18 claves foráneas.
5. **Cobertura**: las 52 provincias en colegiados, población y hospitales; las 50 capitales scrapeadas resueltas a un municipio.
6. **Rangos**: `camas >= 0` (máx. razonable 3000), CP de 5 dígitos, sexo H/M, años 2011-2025 (colegiados) y 2011-2026 (población), habitantes y superficie > 0.
7. **Coherencia con el INE**: la suma de hojas por provincia/año/sexo = total publicado (edad y situación laboral: 0 discrepancias sobre 4.680 comparaciones); total por edad = total por situación laboral. Población: H+M difiere del Total en ±1 habitante en 34 casos de 2011-2012 (redondeo del INE); se registran y se toleran (|dif| ≤ 1).
8. **Hospitales**: `es_publica` coherente con el código, provincia del municipio = provincia del CNH.
