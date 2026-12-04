#######################
## Project settings ##
#######################

#   These variables configure central concepts of the project holding the state file.
#   They determine the behaviour of the module at a project level settings.


variable "project_name" {
  description = "The name of the project that is the holder of the terraform state."
  default     = "my-project"
}
variable "snowflake_dbt_enabled" {
  description = "Are you using DBT to manage the data platform, enabling this variable creates a project SYS_DBT user"
  type        = bool

  default = false
}

variable "snowflake_prefect_enabled" {
  description = "If you are using Prefect to perform grand orchestration, enabling this creates the system user for Prefect"
  type        = bool

  default = false
}

variable "snowflake_powerbi_enabled" {
  description = "If you need a system PowerBI user, enabling this variable creates this user for the given project"
  type        = bool

  default = false
}

################
## Monitoring ##
################

variable "project_credit_quota" {
  type    = number
  default = 3000
}

variable "project_dev_credit_quota" {
  type    = number
  default = 3000
}
variable "notify_user" {
  description = "The username of the user to receive notifications for resource monitoring"
  type        = list(string)
  default     = [""]
}

variable "monitor_start" {
  type    = string
  default = "2024-12-01 00:00"
}

###################### 
#  SSO Configuration # 
######################

variable "snowflake_sso_integration" {
  description = "If you are using a SSP integration set this variable to true, if it is false, additional roles and objects are created, that normally would be managed by the SSO integration."
  type        = bool
  default     = false
}
variable "snowflake_okta_sso_setup" {
  description = "set to true, if you are using OKTA as you IDP"
  type        = bool

  default = false
}

variable "snowflake_entra_sso_setup" {
  description = "set to true, if you are using EntraID as you IDP"
  type        = bool

  default = false
}

variable "allow_id_token" {
  description = "Enable SSO ID token caching at the account level, allowing clients to reuse tokens instead of re-authenticating each session"
  type        = bool
  default     = false
}
variable "sso_idp_entity_id" {
  sensitive   = true
  description = "The string containing the IdP EntityID / Issuer."
  type        = string
  default     = "foo"
}
variable "sso_url" {
  sensitive   = true
  description = "The string containing the IdP SSO URL, where the user should be redirected by Snowflake (the Service Provider) with a SAML AuthnRequest"
  type        = string
  default     = "foo"
}
variable "saml2_x509_cert" {
  sensitive   = true
  description = "path to SAML cert, must be pem formanted"
  type        = string
  default     = "adda/badda.pem"
}
variable "snowflake_acs_url" {
  sensitive   = true
  description = "The string containing the Snowflake Assertion Consumer Service URL to which the IdP will send its SAML authentication response back to Snowflake."
  type        = string
  default     = "https://example.snowflakecomputing.com/fed/login"
}
variable "snowflake_issuer_url" {
  sensitive   = true
  description = "The string containing the EntityID / Issuer for the Snowflake service provider."
  type        = string
  default     = "https://example.snowflakecomputing.com"
}




########################
## Admin configuration ##
#########################

#   This configuration is set only once per account.
#   The settings in this block relates to account wide settings that are needed for the
#   module to function correctly.
#   As such these variables need to be enabled on the first project to be configured on a given
#   account. Thus making it the admin project.


variable "snowflake_admin_setup" {
  description = "Is this the admin project for the snowflake account, holding the initial central objects"
  type        = bool

  default = false
}

variable "snowflake_central_internal_share_setup" {
  description = "Use a singel database to use as a internal sharing object"
  type        = bool

  default = false
}
variable "snowflake_project_internal_share_setup" {
  description = "Use a database per project used for internal sharing"
  type        = bool

  default = false
}

variable "snowflake_central_data_products_setup" {
  description = "Use a single database that acts as a presentation layer"
  type        = bool

  default = false
}
variable "snowflake_project_data_products_setup" {
  description = "Use a database per project as the presentation layer"
  type        = bool

  default = false
}
variable "snowflake_permifrost_enabled" {
  description = "Whether to create users roles and grants to manage permissions with Permifrost"
  type        = bool

  default = false
}
variable "PERMIFROST_KEY" {
  description = "The path to the public key assigned to the Permifrost user for access control. This is set as an environment variable"
  type        = string
  sensitive   = true

}
variable "snowflake_aws_s3_integration" {
  description = "Use a single database that acts as a presentation layer"
  type        = bool

  default = false
}
variable "snowflake_export_aws_s3_integration" {
  description = "Use a single database for all exports against S3"
  type        = bool

  default = false
}

##################
## Integrations ##
##################

variable "snowflake_aws_s3_integration_role" {
  type    = string
  default = ""
}

variable "snowflake_aws_s3_integration_external_id" {
  description = "Optional external ID Snowflake uses when assuming the AWS role for S3 storage integration. If unset, Snowflake generates one."
  type        = string
  default     = null
}

variable "snowflake_powerbi_oauth" {
  description = "whether to enable external oauth for PowerBi"
  type        = bool

  default = false
}
variable "snowflake_powerbi_issuer" {
  type        = string
  description = "This variable holds the issuer string for the entraId IdP"
  default     = ""
}
variable "snowflake_powerbi_allowed_roles" {
  description = "list of roles that can be used to access snowflake from PowerBI"
  type        = list(string)
  default     = []
}

variable "snowflake_custom_external_oauth_integration" {
type = list(object({
    name                 = string
external_oauth_audience_list = list(string)
external_oauth_issuer = string
external_oauth_rsa_public_key = string

  }))
  default = []

}

####################
## DBT CLOUD setuo ##
#####################

variable "snowflake_dbt_cloud_setup" {
  description = "Is this the admin project for the snowflake account, holding the initial central objects"
  type        = bool

  default = false
}
variable "dbt_cloud_uri" {
  sensitive = true
  type      = string
  default   = ""
}

variable "dbt_oauth_issue_refresh_tokens" {
  description = "The retention time for data within the default domain data store"
  type        = number
}

########################
## Database variables ##
########################

#   These variables govern the creation and settings related to databases within the data platform
#   The variables all take lists of objects each creating the databases, and all roles needed to create
#   the RBAC system as will.

variable "default_dds_retention_time" {
  description = "The retention time for data within the default domain data store"
  type        = number
}
variable "snowflake_prod_source_databases" {
  description = "Databases that only have an ingestion process to Production. This database will also be cloned to the DEV environment at the given frequency."
  type = list(object({
    name                 = string
    data_retention_days  = string
    project_tag          = string
  }))
  default = []
}

variable "snowflake_dev_source_databases" {
  description = "Databases where there exits a valid ingestion process both for the Prod and Dev data. Thus not needing a cloning step, and both prod and dev databases are created as native databases."
  type = list(object({
    name                = string
    data_retention_days = string
    project_tag         = string

  }))
  default = []
}

variable "snowflake_delivery_databases" {
  description = "Contains a list of additional Domain databases that are linked to the particular project. Here the full name needs to be given, as there is no automation on naming. This also creates both Dev and Pros databases."
  type = list(object({
    name                = string
    data_retention_days = string
    project_tag         = string

  }))
  default = []
}

variable "snowflake_extra_databases" {
  description = "Contains a list of additional Domain databases that are linked to the particular project. Here the full name needs to be given, as there is no automation on naming. This also creates both Dev and Pros databases."
  type = list(object({
    name                = string
    data_retention_days = string
    project_tag         = string

  }))
  default = []
}

#########################
## warehouse variables ##
#########################

# This block features configuration settings for warehouses.
# The Granularity here is greater than for other configurations,
# in order to support any possible future use cases.

variable "snowflake_data_loader" {
  description = "Settings for warehouse that are used for the data ingestion process. "
  type = list(object({
    source                = string
    size                  = string
    auto_suspend          = number
    max_cluster_count     = number
    min_cluster_count     = number
    max_concurrency_level = number
    quota                 = number
    project_tag           = string
  }))
  default = []
}

variable "snowflake_prod_transformer" {
  description = "If DBT is enabled, this is the default warehouse for DBT to create object in prod."
  type = list(object({
    name                  = string
    size                  = string
    auto_suspend          = number
    max_cluster_count     = number
    min_cluster_count     = number
    max_concurrency_level = number
  }))
  default = []
}

variable "snowflake_dev_transformer" {
  description = "The default warehouse used by data engineers during the development of transformations processes"
  type = list(object({
    name                  = string
    size                  = string
    auto_suspend          = number
    max_cluster_count     = number
    min_cluster_count     = number
    max_concurrency_level = number
  }))
  default = []
}


variable "snowflake_extra_warehouses" {
  description = "In the case one needs additional warehouses, these are configured here. No naming automation is employed here."
  type = list(object({
    name                  = string
    size                  = string
    auto_suspend          = number
    max_cluster_count     = number
    min_cluster_count     = number
    max_concurrency_level = number
    scaling_policy        = string

    project_tag = string
  }))
  default = []
}


#####################
## Roles variables ##
#####################

#   The wast majority of roles needed in the data platform creation is automated with this module.
#   However there is reason to assume that there will be necessary to create additional roles not
#   covered by automation. Thus this block supports the creation of new roles that are not created automatically.

variable "snowflake_schema_role_read" {
  description = "The creation of AR roles that contains the prefix denominating them as Schema only roles."
  type = list(object({
    name = string
  }))
  default = []
}

variable "snowflake_additional_roles" {
  description = "Creation of any roles that are not created automatically."
  type        = list(string)
  default     = []
}

############
## SHARES ## 
############

variable "snowflake_outgoing_share" {
  type = list(object({
    name              = string
    outgoing_accounts = list(string)
  }))
}


##################
## SYSTEM USERS ##
##################

variable "dbt_sys_pub_key" {
  type        = string
  sensitive   = true
  description = "String containing the public key for the DBT system user"
  default     = ""
}

variable "snowflake_sys_user" {
  description = "Dedicated system users that are not attached to dedicated processes."
  type = list(object({
    name    = string #must remain unchanged
    pub_key = string
  }))
  default = []
}

variable "snowflake_custom_sysuser" {
    type = list(object({
      name = string
      default_warehouse = string
      default_role = string
      pub_key = string
    }))
   default =   []
}


variable "snowflake_streamlit_spcs_apps" {
   description = "Streamlit apps hosted on Snowpark Container Services. Each app gets its own compute pool, image repository and service. Egress hosts are optional; an external access integration is only created when egress_hosts is non-empty."
   type = list(object({
     name              = string                # unique app name, used in resource names (STREAMLIT_<name>_...)
     database          = string                # database for image repo, service and network rule
     schema            = string                # schema for the same objects
     #image             = string                # image path inside repo: <image>:<tag>
     instance_family   = string                # compute pool instance family, e.g. CPU_X64_XS
     main_file         = string                # main file, e.g. app.py
     max_nodes         = optional(number, 1)
     auto_suspend_secs = optional(number, 300)
     query_warehouse   = string                # warehouse the service uses for queries
     port              = optional(number, 8501)
     egress_hosts      = optional(list(string), [])  # e.g. ["pypi.org:443"]
     usage_role        = optional(string)            # role (e.g. created by AAD_PROVISIONER) granted the APP_USER service role; 1:1 with the app
   }))
   default = []
}
