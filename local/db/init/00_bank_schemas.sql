-- 모의 은행 DB의 빈 스키마. 표는 bank-service가 은행마다(프로필 bank-a · bank-b) 켜질 때 Flyway가 만든다
CREATE DATABASE IF NOT EXISTS mockbank_a_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE DATABASE IF NOT EXISTS mockbank_b_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
