-- Ejecutar UNA vez como root (MySQL Workbench o: mysql -u root -p < sql/00_crear_usuario.sql)
-- Crea el usuario de la aplicación con permisos solo sobre la BD del proyecto.
CREATE USER IF NOT EXISTS 'etl_medicos'@'localhost' IDENTIFIED BY '__PASSWORD__';
GRANT ALL PRIVILEGES ON medicos_es.* TO 'etl_medicos'@'localhost';
GRANT ALL PRIVILEGES ON medicos_es_staging.* TO 'etl_medicos'@'localhost';
FLUSH PRIVILEGES;
