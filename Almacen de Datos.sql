CREATE DATABASE IF NOT EXISTS dwh_fin CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE dwh_fin;

CREATE TABLE Clientes (
  ID_Cliente VARCHAR(64) NOT NULL,
  Nombre VARCHAR(120) NOT NULL,
  Apellido VARCHAR(120) NOT NULL,
  DNI VARCHAR(32),
  Email VARCHAR(256),
  Telefono VARCHAR(40),
  PRIMARY KEY (ID_Cliente)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Sucursales (
  ID_Sucursal VARCHAR(64) NOT NULL,
  Nombre_Sucursal VARCHAR(200) NOT NULL,
  Ciudad VARCHAR(120),
  Direccion VARCHAR(255),
  PRIMARY KEY (ID_Sucursal)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Prestamos (
  ID_Prestamo VARCHAR(64) NOT NULL,
  ID_Cliente  VARCHAR(64) NOT NULL,
  ID_Sucursal VARCHAR(64) NOT NULL,
  Monto DECIMAL(14,2) NOT NULL,
  Tipo VARCHAR(50),
  Estado VARCHAR(30),
  PRIMARY KEY (ID_Prestamo),
  CONSTRAINT fk_prestamos_cliente  FOREIGN KEY (ID_Cliente)  REFERENCES Clientes(ID_Cliente),
  CONSTRAINT fk_prestamos_sucursal FOREIGN KEY (ID_Sucursal) REFERENCES Sucursales(ID_Sucursal)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Pagos (
  ID_Pago     VARCHAR(64) NOT NULL,
  ID_Prestamo VARCHAR(64) NOT NULL,
  Fecha_Pago  DATE NOT NULL,
  Monto       DECIMAL(14,2) NOT NULL,
  PRIMARY KEY (ID_Pago),
  CONSTRAINT fk_pagos_prestamo FOREIGN KEY (ID_Prestamo) REFERENCES Prestamos(ID_Prestamo)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Dim_Clientes (
  SK_Cliente INT AUTO_INCREMENT PRIMARY KEY,
  BK_ID_Cliente VARCHAR(64) NOT NULL,
  UNIQUE KEY uk_dim_clientes_bk (BK_ID_Cliente)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Dim_Sucursales (
  SK_Sucursal INT AUTO_INCREMENT PRIMARY KEY,
  BK_ID_Sucursal VARCHAR(64) NOT NULL,
  UNIQUE KEY uk_dim_sucursales_bk (BK_ID_Sucursal)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Dim_Tiempo (
  Date_Key INT NOT NULL,
  PRIMARY KEY (Date_Key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Dim_Tipo_Prestamo (
  SK_Tipo_Prestamo INT AUTO_INCREMENT PRIMARY KEY
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

CREATE TABLE Fact_Prestamos (
  Fact_ID BIGINT AUTO_INCREMENT PRIMARY KEY,
  SK_Cliente INT NOT NULL,
  SK_Sucursal INT NOT NULL,
  Date_Key INT NOT NULL,
  SK_Tipo_Prestamo INT NOT NULL,
  Monto_Total_Prestamo DECIMAL(14,2) NOT NULL,
  Monto_Total_Pagado DECIMAL(14,2) NOT NULL,
  CONSTRAINT fk_fact_cliente       FOREIGN KEY (SK_Cliente)       REFERENCES Dim_Clientes(SK_Cliente),
  CONSTRAINT fk_fact_sucursal      FOREIGN KEY (SK_Sucursal)      REFERENCES Dim_Sucursales(SK_Sucursal),
  CONSTRAINT fk_fact_tiempo        FOREIGN KEY (Date_Key)         REFERENCES Dim_Tiempo(Date_Key),
  CONSTRAINT fk_fact_tipo_prestamo FOREIGN KEY (SK_Tipo_Prestamo) REFERENCES Dim_Tipo_Prestamo(SK_Tipo_Prestamo)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4;

ALTER TABLE Dim_Tipo_Prestamo
  ADD COLUMN Tipo VARCHAR(50) NOT NULL UNIQUE;

INSERT IGNORE INTO Dim_Clientes (BK_ID_Cliente)
SELECT ID_Cliente FROM Clientes;

INSERT IGNORE INTO Dim_Sucursales (BK_ID_Sucursal)
SELECT ID_Sucursal FROM Sucursales;

INSERT IGNORE INTO Dim_Tipo_Prestamo (Tipo)
SELECT DISTINCT Tipo FROM Prestamos WHERE Tipo IS NOT NULL;

-- 2) Dim_Tiempo con rango de pagos
SET SESSION cte_max_recursion_depth = 1000000;
WITH RECURSIVE fechas AS (
  SELECT MIN(Fecha_Pago) AS f FROM Pagos
  UNION ALL
  SELECT DATE_ADD(f, INTERVAL 1 DAY) FROM fechas
  WHERE f < (SELECT MAX(Fecha_Pago) FROM Pagos)
)

-- 1) Pobla Dim_Tiempo a partir de las fechas reales de Pagos
INSERT IGNORE INTO Dim_Tiempo (Date_Key)
SELECT DISTINCT DATE_FORMAT(Fecha_Pago,'%Y%m%d') + 0
FROM Pagos
WHERE Fecha_Pago IS NOT NULL;

-- 2) Inserta en la tabla de hechos usando un agregado previo de Pagos
INSERT INTO Fact_Prestamos
  (SK_Cliente, SK_Sucursal, Date_Key, SK_Tipo_Prestamo,
   Monto_Total_Prestamo, Monto_Total_Pagado)
SELECT
  dc.SK_Cliente,
  ds.SK_Sucursal,
  dt.Date_Key,
  dtp.SK_Tipo_Prestamo,
  pr.Monto                                AS Monto_Total_Prestamo,
  pa.total_pagado                         AS Monto_Total_Pagado
FROM Prestamos pr
JOIN (
  SELECT ID_Prestamo,
         MIN(Fecha_Pago) AS primera_fecha,
         SUM(Monto)      AS total_pagado
  FROM Pagos
  GROUP BY ID_Prestamo
) pa                      ON pa.ID_Prestamo = pr.ID_Prestamo
JOIN Dim_Clientes   dc    ON dc.BK_ID_Cliente  = pr.ID_Cliente
JOIN Dim_Sucursales ds    ON ds.BK_ID_Sucursal = pr.ID_Sucursal
JOIN Dim_Tipo_Prestamo dtp ON dtp.Tipo = pr.Tipo
JOIN Dim_Tiempo dt         ON dt.Date_Key = DATE_FORMAT(pa.primera_fecha,'%Y%m%d') + 0;

SELECT 'Dim_Tiempo' tabla, COUNT(*) FROM Dim_Tiempo
UNION ALL SELECT 'Fact_Prestamos', COUNT(*) FROM Fact_Prestamos;

-- Total de préstamos por sucursal y año
SELECT
  FLOOR(dt.Date_Key/10000) AS `Año`,
  ds.BK_ID_Sucursal        AS Sucursal,
  SUM(f.Monto_Total_Prestamo) AS Total_Prestamos
FROM Fact_Prestamos f
JOIN Dim_Tiempo     dt ON dt.Date_Key = f.Date_Key
JOIN Dim_Sucursales ds ON ds.SK_Sucursal = f.SK_Sucursal
GROUP BY FLOOR(dt.Date_Key/10000), ds.BK_ID_Sucursal
ORDER BY `Año`, Sucursal;

-- Total de préstamos por año y tipo de préstamo
SELECT
  FLOOR(dt.Date_Key/10000) AS Año,
  f.SK_Tipo_Prestamo       AS Tipo_Prestamo,
  SUM(f.Monto_Total_Prestamo) AS Total_Prestamos
FROM Fact_Prestamos f
JOIN Dim_Tiempo dt ON dt.Date_Key = f.Date_Key
GROUP BY Año, Tipo_Prestamo
ORDER BY Año, Tipo_Prestamo;

-- Reporte con total anual y total acumulado por año
WITH totales AS (
  SELECT
    FLOOR(dt.Date_Key/10000) AS Año,
    SUM(f.Monto_Total_Prestamo) AS Total_Anual
  FROM Fact_Prestamos f
  JOIN Dim_Tiempo dt ON dt.Date_Key = f.Date_Key
  GROUP BY Año
)
SELECT
  Año,
  Total_Anual,
  SUM(Total_Anual) OVER (ORDER BY Año) AS Total_Acumulado
FROM totales
ORDER BY Año;

