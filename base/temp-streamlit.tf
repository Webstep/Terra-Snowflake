#######################################
## Streamlit: allowed user interfaces ##
#######################################
# Scheduled task that sets ALLOWED_INTERFACES = (STREAMLIT) on every user that holds one of the
# target roles (except excluded users, optionally limited to users owned by owner_role).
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
  streamlit_task_enabled = (
    local.streamlit_task_cfg.enabled && length(local.spcs_apps) > 0 && length(local.streamlit_task_cfg.target_roles) > 0
  )
  streamlit_task_first_app = length(local.spcs_apps) > 0 ? values(local.spcs_apps)[0] : null
  streamlit_task_database  = local.streamlit_task_enabled ? coalesce(local.streamlit_task_cfg.database, local.streamlit_task_first_app.database) : null
  streamlit_task_schema    = local.streamlit_task_enabled ? coalesce(local.streamlit_task_cfg.schema, local.streamlit_task_first_app.schema) : null

  # SQL string literal values (single quotes escaped)
  streamlit_task_target_roles   = replace(join(",", local.streamlit_task_cfg.target_roles), "'", "''")
  streamlit_task_excluded_users = replace(join(",", local.streamlit_task_cfg.excluded_users), "'", "''")
  streamlit_task_owner_role     = replace(local.streamlit_task_cfg.owner_role, "'", "''")
}

resource "snowflake_grant_privileges_to_account_role" "streamlit_task_execute" {
  provider          = snowflake.accountadmin
  count             = local.streamlit_task_enabled ? 1 : 0
  privileges        = ["EXECUTE TASK"]
  account_role_name = "SECURITYADMIN"
  on_account        = true
}

resource "snowflake_grant_privileges_to_account_role" "streamlit_task_warehouse" {
  provider          = snowflake.accountadmin
  count             = local.streamlit_task_enabled ? 1 : 0
  privileges        = ["USAGE"]
  account_role_name = "SECURITYADMIN"
  on_account_object {
    object_type = "WAREHOUSE"
    object_name = snowflake_warehouse.sys_warehouse.name
  }
}

resource "snowflake_grant_privileges_to_account_role" "streamlit_task_database" {
  provider          = snowflake.accountadmin
  count             = local.streamlit_task_enabled ? 1 : 0
  privileges        = ["USAGE"]
  account_role_name = "SECURITYADMIN"
  on_account_object {
    object_type = "DATABASE"
    object_name = local.streamlit_task_database
  }
}

resource "snowflake_grant_privileges_to_account_role" "streamlit_task_schema" {
  provider          = snowflake.accountadmin
  count             = local.streamlit_task_enabled ? 1 : 0
  privileges        = ["USAGE", "CREATE TASK"]
  account_role_name = "SECURITYADMIN"
  on_schema {
    schema_name = "\"${local.streamlit_task_database}\".\"${local.streamlit_task_schema}\""
  }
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
      dry_run   BOOLEAN DEFAULT ${upper(tostring(local.streamlit_task_cfg.dry_run))};
      stmt      STRING;
      uname     STRING;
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

      res := (SELECT * FROM tmp_actions ORDER BY status, user_name);
      RETURN TABLE(res);
    END;
    $$
  SQL

  comment = "Sets ALLOWED_INTERFACES = (STREAMLIT) for users holding the configured roles"

  depends_on = [
    snowflake_grant_privileges_to_account_role.streamlit_task_execute,
    snowflake_grant_privileges_to_account_role.streamlit_task_warehouse,
    snowflake_grant_privileges_to_account_role.streamlit_task_database,
    snowflake_grant_privileges_to_account_role.streamlit_task_schema,
  ]
}

output "streamlit_interfaces_task" {
  description = "Fully qualified name of the task that sets ALLOWED_INTERFACES for Streamlit users"
  value       = local.streamlit_task_enabled ? snowflake_task.streamlit_interfaces[0].fully_qualified_name : null
}
