#######################################
## Streamlit: allowed user interfaces ##
#######################################
# Scheduled task that sets ALLOWED_INTERFACES = (STREAMLIT) on every user that holds one of the
# target roles (except excluded users, optionally limited to users owned by owner_role).
# It also grants each app's APP_USER service role to the app's usage_role (see snowflake_streamlit_spcs_apps),
# a role provisioned outside Terraform (SCIM), so the grant happens in the task once the role exists.
# The task is only created when Streamlit SPCS apps exist (see streamlit_spcs.tf) and it is enabled.
# Runs on the system warehouse and is owned by SECURITYADMIN so it is allowed to ALTER USER.
# Note: users owned by another role (e.g. AAD_PROVISIONER) may require additional rights for SECURITYADMIN.

variable "snowflake_streamlit_interfaces_task" {
  description = "Scheduled task that sets ALLOWED_INTERFACES = (STREAMLIT) for users holding the target roles. database/schema default to those of the first Streamlit SPCS app."
  type = object({
    enabled        = optional(bool, false)
    name           = optional(string, "STREAMLIT_INTERFACES_TASK")
    database       = optional(string)                         # defaults to first snowflake_streamlit_spcs_apps database
    schema         = optional(string)                         # defaults to first snowflake_streamlit_spcs_apps schema
    schedule_cron  = optional(string, "0 6 * * * Europe/Oslo") # cron expression incl. time zone
    target_roles   = optional(list(string), [])               # case-sensitive role names
    excluded_users = optional(list(string), [])               # user names to skip
    owner_role     = optional(string, "")                     # only touch users owned by this role; empty = all owners
    dry_run        = optional(bool, false)                    # true = only list what would be done
  })
  default = {}
}

locals {
  streamlit_task_cfg = var.snowflake_streamlit_interfaces_task
  streamlit_task_enabled = local.streamlit_task_cfg.enabled && length(local.spcs_apps) > 0
  streamlit_task_first_app = length(local.spcs_apps) > 0 ? values(local.spcs_apps)[0] : null
  streamlit_task_database  = local.streamlit_task_enabled ? coalesce(local.streamlit_task_cfg.database, local.streamlit_task_first_app.database) : null
  streamlit_task_schema    = local.streamlit_task_enabled ? coalesce(local.streamlit_task_cfg.schema, local.streamlit_task_first_app.schema) : null

  # SQL string literal values (single quotes escaped)
  streamlit_task_target_roles   = replace(join(",", local.streamlit_task_cfg.target_roles), "'", "''")
  streamlit_task_excluded_users = replace(join(",", local.streamlit_task_cfg.excluded_users), "'", "''")
  streamlit_task_owner_role     = replace(local.streamlit_task_cfg.owner_role, "'", "''")

  # App -> role pairs for GRANT SERVICE ROLE, encoded as "<service>|<role>" and joined with commas
  streamlit_task_app_grants = replace(join(",", [
    for k, app in local.spcs_apps :
    "\"${app.database}\".\"${app.schema}\".\"STREAMLIT_${k}\"|${app.usage_role}"
    if app.usage_role != null
  ]), "'", "''")
}
resource "snowflake_task" "streamlit_interfaces" {
  provider = snowflake.securityadmin
  count    = local.streamlit_task_enabled ? 1 : 0

  name      = local.streamlit_task_cfg.name
  database  = local.streamlit_task_database
  schema    = local.streamlit_task_schema
  warehouse = snowflake_warehouse.sys_warehouse.name
  started   = true

  schedule {
    using_cron = local.streamlit_task_cfg.schedule_cron
  }

  sql_statement = <<-SQL
    EXECUTE IMMEDIATE $$
    DECLARE
      target_roles_str STRING DEFAULT '${local.streamlit_task_target_roles}';
      excluded  STRING  DEFAULT '${local.streamlit_task_excluded_users}';
      owner     STRING  DEFAULT '${local.streamlit_task_owner_role}';
      app_grants_str STRING DEFAULT '${local.streamlit_task_app_grants}';
      dry_run   BOOLEAN DEFAULT ${upper(tostring(local.streamlit_task_cfg.dry_run))};
      stmt      STRING;
      uname     STRING;
      svc_name  STRING;
      role_name STRING;
      role_cnt  INTEGER;
      res       RESULTSET;
    BEGIN
      CREATE OR REPLACE TEMPORARY TABLE tmp_role_users (user_name STRING);
      CREATE OR REPLACE TEMPORARY TABLE tmp_actions (user_name STRING, status STRING, statement STRING);

      -- 1) Collect users that have any of the target roles
      LET role_rs RESULTSET := (
        SELECT TRIM(value::STRING) AS role_name
        FROM TABLE(FLATTEN(input => SPLIT(:target_roles_str, ',')))
        WHERE TRIM(value::STRING) <> '');
      LET role_cur CURSOR FOR role_rs;

      FOR r IN role_cur DO
        stmt := 'SHOW GRANTS OF ROLE "' || r.role_name || '"';
        EXECUTE IMMEDIATE :stmt;
        INSERT INTO tmp_role_users
          SELECT "grantee_name"
          FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()))
          WHERE "granted_to" = 'USER';
      END FOR;

      -- 2) Owners of all users (for the optional owner filter)
      SHOW USERS;
      CREATE OR REPLACE TEMPORARY TABLE tmp_all_users AS
        SELECT "name" AS user_name, "owner" AS owner_name
        FROM TABLE(RESULT_SCAN(LAST_QUERY_ID()));

      -- 3) Record excluded users (for the summary)
      INSERT INTO tmp_actions
        SELECT DISTINCT ru.user_name, 'EXCLUDED', NULL
        FROM tmp_role_users ru
        WHERE UPPER(ru.user_name) IN (
          SELECT UPPER(TRIM(value::STRING))
          FROM TABLE(FLATTEN(input => SPLIT(:excluded, ',')))
        );

      -- 4) Apply to the remaining users
      LET user_rs RESULTSET := (
        SELECT DISTINCT ru.user_name
        FROM tmp_role_users ru
        JOIN tmp_all_users au ON au.user_name = ru.user_name
        WHERE (:owner = '' OR au.owner_name = :owner)
          AND UPPER(ru.user_name) NOT IN (
            SELECT UPPER(TRIM(value::STRING))
            FROM TABLE(FLATTEN(input => SPLIT(:excluded, ',')))
          )
        ORDER BY ru.user_name);
      LET user_cur CURSOR FOR user_rs;

      FOR u IN user_cur DO
        uname := u.user_name;
        stmt := 'ALTER USER "' || REPLACE(uname, '"', '""') || '" SET ALLOWED_INTERFACES = (STREAMLIT)';
        IF (dry_run) THEN
          INSERT INTO tmp_actions SELECT :uname, 'DRY RUN', :stmt;
        ELSE
          EXECUTE IMMEDIATE :stmt;
          INSERT INTO tmp_actions SELECT :uname, 'UPDATED', :stmt;
        END IF;
      END FOR;

      -- 5) Grant each Streamlit app's APP_USER service role to its (SCIM-provisioned) role
      LET grant_rs RESULTSET := (
        SELECT SPLIT_PART(TRIM(value::STRING), '|', 1) AS svc, SPLIT_PART(TRIM(value::STRING), '|', 2) AS role_name
        FROM TABLE(FLATTEN(input => SPLIT(:app_grants_str, ',')))
        WHERE TRIM(value::STRING) <> '');
      LET grant_cur CURSOR FOR grant_rs;

      FOR g IN grant_cur DO
        svc_name := g.svc;
        role_name := g.role_name;
        stmt := 'GRANT SERVICE ROLE ' || svc_name || '!APP_USER TO ROLE "' || REPLACE(role_name, '"', '""') || '"';
        -- SHOW ROLES is real-time (ACCOUNT_USAGE.ROLES lags by up to a couple of hours)
        SHOW ROLES;
        SELECT COUNT(*) INTO :role_cnt FROM TABLE(RESULT_SCAN(LAST_QUERY_ID())) WHERE "name" = :role_name;
        IF (role_cnt = 0) THEN
          INSERT INTO tmp_actions SELECT :role_name, 'SKIPPED (role missing)', :stmt;
        ELSEIF (dry_run) THEN
          INSERT INTO tmp_actions SELECT :role_name, 'DRY RUN', :stmt;
        ELSE
          EXECUTE IMMEDIATE :stmt;
          INSERT INTO tmp_actions SELECT :role_name, 'GRANTED', :stmt;
        END IF;
      END FOR;

      res := (SELECT * FROM tmp_actions ORDER BY status, user_name);
      RETURN TABLE(res);
    END;
    $$
  SQL

  comment = "Sets ALLOWED_INTERFACES = (STREAMLIT) for users holding the configured roles"

}


