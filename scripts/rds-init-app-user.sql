-- Bootstrap IAM app role for RDS Postgres (idempotent).
-- Run manually as master (lms_admin) via psql on EC2 (RDS is private).
-- App user authenticates with IAM tokens (rds_iam); do not grant rds_iam to lms_admin.
--   psql "host=... dbname=lms_dev_db user=lms_admin sslmode=require" -f scripts/rds-init-app-user.sql


DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lms_app') THEN
    CREATE USER lms_app WITH LOGIN;
  END IF;
END
$$;

GRANT rds_iam TO lms_app;

GRANT CONNECT ON DATABASE lms_dev_db TO lms_app;

GRANT USAGE, CREATE ON SCHEMA public TO lms_app;

GRANT ALL ON ALL TABLES IN SCHEMA public TO lms_app;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO lms_app;

ALTER DEFAULT PRIVILEGES IN SCHEMA public
  GRANT ALL ON TABLES TO lms_app;
ALTER DEFAULT PRIVILEGES IN SCHEMA public
  GRANT ALL ON SEQUENCES TO lms_app;
