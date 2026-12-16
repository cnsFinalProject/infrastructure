-- 모의 오픈뱅킹 DB의 빈 스키마. 표는 open-banking-service가 켜질 때 Flyway(서비스 저장소 src/main/resources/db/migration)가 만든다
CREATE DATABASE IF NOT EXISTS openbank_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
