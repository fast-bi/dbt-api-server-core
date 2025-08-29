#!/bin/bash

# Color and icon definitions
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly GRAY='\033[0;90m'
readonly NC='\033[0m' # No Color

# Icons
readonly ICON_INFO="ℹ️"
readonly ICON_SUCCESS="✅"
readonly ICON_ERROR="❌"
readonly ICON_WARNING="⚠️"
readonly ICON_LOADING="🔄"
readonly ICON_DATABASE="🗄️"
readonly ICON_SERVER="🌐"
readonly ICON_GIT="📦"
readonly ICON_CONFIG="⚙️"

# Log file paths
readonly LOG_FILE="error.log"
readonly CELERY_LOG_DIR="/var/log/celery"
readonly CELERY_LOG="${CELERY_LOG_DIR}/celery-all.log"

# Server configuration
readonly DBT_SERVER_ENABLE_DDTRACE="${DBT_SERVER_ENABLE_DDTRACE-false}"
readonly DBT_SERVER_WORKER="${DBT_SERVER_WORKER_NUM-10}"
readonly DBT_SERVER_PORT="${DBT_SERVER_WORKER_PORT-8585}"
readonly DBT_SERVER_MAX_REQUESTS="${DBT_SERVER_MAX_REQUESTS-35}"
readonly DBT_SERVER_MAX_REQUESTS_JITTER="${DBT_SERVER_MAX_REQUESTS_JITTER-15}"
readonly DBT_SERVER_USER="${DBT_SERVER_USER-root}"

# Initialize logging
mkdir -p "${CELERY_LOG_DIR}"
touch "${CELERY_LOG}"
chown -R celery:celery "${CELERY_LOG_DIR}"
chmod 755 "${CELERY_LOG_DIR}"
chmod 644 "${CELERY_LOG}"

# Function to log messages with different levels
log() {
    local level="$1"
    local message="$2"
    local icon="$3"
    local color="$4"
    
    # Log to console with color and icon (added extra spaces after icon)
    echo -e "${color}${icon}  ${message}${NC}"
    
    # Log to file without color and icon
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [${level}] ${message}" >> "${CELERY_LOG}"
}

log_info() {
    log "INFO" "$1" "${ICON_INFO}" "${GRAY}"
}

log_success() {
    log "SUCCESS" "$1" "${ICON_SUCCESS}" "${GREEN}"
}

log_error() {
    log "ERROR" "$1" "${ICON_ERROR}" "${RED}"
    echo "$1" >> "${LOG_FILE}"
}

log_warning() {
    log "WARNING" "$1" "${ICON_WARNING}" "${YELLOW}"
}

# Function to safely read secret files
read_secret() {
    local secret_path="$1"
    if [ -f "$secret_path" ]; then
        cat "$secret_path"
    else
        log_error "Secret file not found: $secret_path"
        return 1
    fi
}

# Function to check if a command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to handle errors
handle_error() {
    local exit_code=$?
    log_error "An error occurred. Exit code: $exit_code"
    exit "$exit_code"
}

# Set up error handling
trap 'handle_error' ERR EXIT

# Function to setup logging
setup_logging() {
    log_info "Setting up logging directories"
    log_success "Logging setup completed"
}

# Function to start services
start_services() {
    log_info "Starting required services..."
    
    if ! service redis-server start; then
        log_error "Failed to start Redis server"
        exit 1
    fi
    
    if ! service celeryd start; then
        log_error "Failed to start Celery"
        exit 1
    fi
    
    log_success "Services started successfully"
}

# Function to configure environment
configure_environment() {
    log_info "Configuring environment variables..."
    
    # Export env vars to be sourced in celeryd script
    env_vars=$(printenv)
    while IFS= read -r line; do
        value=$(echo "$line" | cut -d= -f2-)
        echo "export ${line%=*}=\"$value\"" >> ~/.bashrc
    done <<< "$env_vars"
    
    log_success "Environment configured"
}

# Function to setup data directory
setup_data_directory() {
    local directory="/data"
    
    if [ ! -d "$directory" ]; then
        mkdir -p "$directory"
        log_info "Created directory $directory"
    else
        log_info "Directory $directory already exists"
    fi
}

# Function to configure data warehouse
configure_data_warehouse() {
    if [ "${DATA_WAREHOUSE_SECRET:-}" = "" ] && [ "${DATA_WAREHOUSE_PLATFORM:-}" = "" ]; then
        log_warning "No data warehouse configuration provided"
        return
    fi
    
    if [ ! -d "/fastbi/secrets" ]; then
        log_warning "Secrets directory /fastbi/secrets not found - skipping Data Warehouse configuration"
        return
    fi
    
    local WAREHOUSE_TYPE="${DATA_WAREHOUSE_SECRET:-${DATA_WAREHOUSE_PLATFORM}}"
    
    case "${WAREHOUSE_TYPE}" in
        "1"|"bigquery")
            configure_bigquery
            ;;
        "2"|"snowflake")
            configure_snowflake
            ;;
        "3"|"redshift")
            configure_redshift
            ;;
        "4"|"fabric")
            configure_fabric
            ;;
        *)
            log_error "Invalid warehouse type: ${WAREHOUSE_TYPE}"
            exit 1
            ;;
    esac
}

# Function to configure BigQuery
configure_bigquery() {
    log_info "${ICON_DATABASE} Configuring BigQuery"
    mkdir -p /usr/src/secrets/ || { log_error "Failed to create secret directory"; exit 1; }
    
    if [ -f "/fastbi/secrets/DBT_DEPLOY_GCP_SA_SECRET" ]; then
        read_secret "/fastbi/secrets/DBT_DEPLOY_GCP_SA_SECRET" | base64 --decode > /usr/src/secrets/sa.json || {
            log_error "Failed to decode service account secret"
            exit 1
        }
        gcloud auth activate-service-account --key-file /usr/src/secrets/sa.json || {
            log_error "Failed to activate service account"
            exit 1
        }
        export GOOGLE_APPLICATION_CREDENTIALS=/usr/src/secrets/sa.json
        log_success "BigQuery service account configured"
    else
        log_error "Service account secret not found"
        exit 1
    fi
    
    # Configure additional BigQuery settings
    [ -f "/fastbi/secrets/BIGQUERY_PROJECT_ID" ] && export BIGQUERY_PROJECT_ID=$(read_secret "/fastbi/secrets/BIGQUERY_PROJECT_ID")
    [ -f "/fastbi/secrets/BIGQUERY_REGION" ] && export BIGQUERY_REGION=$(read_secret "/fastbi/secrets/BIGQUERY_REGION")
    [ -f "/fastbi/secrets/DBT_DEPLOY_GCP_SA_EMAIL" ] && export DBT_DEPLOY_GCP_SA_EMAIL=$(read_secret "/fastbi/secrets/DBT_DEPLOY_GCP_SA_EMAIL")
}

# Function to configure Snowflake
configure_snowflake() {
    log_info "${ICON_DATABASE} Configuring Snowflake"
    mkdir -p /snowsql/secrets/
    read_secret "/fastbi/secrets/SNOWFLAKE_PRIVATE_KEY" > /snowsql/secrets/rsa_key.p8 || {
        log_error "Failed to read Snowflake private key"
        exit 1
    }
    chmod 600 /snowsql/secrets/rsa_key.p8
    export SNOWSQL_PRIVATE_KEY_PASSPHRASE=$(read_secret "/fastbi/secrets/SNOWFLAKE_PASSPHRASE")
    log_success "Snowflake configured"
}

# Function to configure Redshift
configure_redshift() {
    log_info "${ICON_DATABASE} Configuring Redshift"
    export REDSHIFT_PASSWORD=$(read_secret "/fastbi/secrets/REDSHIFT_PASSWORD")
    export REDSHIFT_USER=$(read_secret "/fastbi/secrets/REDSHIFT_USER")
    export REDSHIFT_HOST=$(read_secret "/fastbi/secrets/REDSHIFT_HOST")
    export REDSHIFT_PORT=$(read_secret "/fastbi/secrets/REDSHIFT_PORT")
    log_success "Redshift configured"
}

# Function to configure Fabric
configure_fabric() {
    log_info "${ICON_DATABASE} Configuring Fabric"
    export FABRIC_USER=$(read_secret "/fastbi/secrets/FABRIC_USER")
    export FABRIC_PASSWORD=$(read_secret "/fastbi/secrets/FABRIC_PASSWORD")
    export FABRIC_SERVER=$(read_secret "/fastbi/secrets/FABRIC_SERVER")
    export FABRIC_DATABASE=$(read_secret "/fastbi/secrets/FABRIC_DATABASE")
    export FABRIC_PORT=$(read_secret "/fastbi/secrets/FABRIC_PORT")
    export FABRIC_AUTHENTICATION=$(read_secret "/fastbi/secrets/FABRIC_AUTHENTICATION")
    log_success "Fabric configured"
}

# Function to create .env file with warehouse credentials
create_env_file() {
    log_info "Creating .env file for Celery workers"
    
    # Create .env file
    ENV_FILE="/usr/src/app/.env"
    
    # Start with empty file
    echo "# Environment variables for Celery workers" > $ENV_FILE
    
    # Add warehouse specific variables based on warehouse type
    if [ "${DATA_WAREHOUSE_SECRET:-}" != "" ] || [ "${DATA_WAREHOUSE_PLATFORM:-}" != "" ]; then
        local WAREHOUSE_TYPE="${DATA_WAREHOUSE_SECRET:-${DATA_WAREHOUSE_PLATFORM}}"
        
        case "${WAREHOUSE_TYPE}" in
            "1"|"bigquery")
                echo "GOOGLE_APPLICATION_CREDENTIALS=/usr/src/secrets/sa.json" >> $ENV_FILE
                [ -f "/fastbi/secrets/BIGQUERY_PROJECT_ID" ] && echo "BIGQUERY_PROJECT_ID=$(read_secret "/fastbi/secrets/BIGQUERY_PROJECT_ID")" >> $ENV_FILE
                [ -f "/fastbi/secrets/BIGQUERY_REGION" ] && echo "BIGQUERY_REGION=$(read_secret "/fastbi/secrets/BIGQUERY_REGION")" >> $ENV_FILE
                [ -f "/fastbi/secrets/DBT_DEPLOY_GCP_SA_EMAIL" ] && echo "DBT_DEPLOY_GCP_SA_EMAIL=$(read_secret "/fastbi/secrets/DBT_DEPLOY_GCP_SA_EMAIL")" >> $ENV_FILE
                ;;
            "2"|"snowflake")
                echo "SNOWSQL_PRIVATE_KEY_PATH=/snowsql/secrets/rsa_key.p8" >> $ENV_FILE
                echo "SNOWSQL_PRIVATE_KEY_PASSPHRASE=$(read_secret "/fastbi/secrets/SNOWFLAKE_PASSPHRASE")" >> $ENV_FILE
                ;;
            "3"|"redshift")
                echo "REDSHIFT_PASSWORD=$(read_secret "/fastbi/secrets/REDSHIFT_PASSWORD")" >> $ENV_FILE
                echo "REDSHIFT_USER=$(read_secret "/fastbi/secrets/REDSHIFT_USER")" >> $ENV_FILE
                echo "REDSHIFT_HOST=$(read_secret "/fastbi/secrets/REDSHIFT_HOST")" >> $ENV_FILE
                echo "REDSHIFT_PORT=$(read_secret "/fastbi/secrets/REDSHIFT_PORT")" >> $ENV_FILE
                ;;
            "4"|"fabric")
                echo "FABRIC_USER=$(read_secret "/fastbi/secrets/FABRIC_USER")" >> $ENV_FILE
                echo "FABRIC_PASSWORD=$(read_secret "/fastbi/secrets/FABRIC_PASSWORD")" >> $ENV_FILE
                echo "FABRIC_SERVER=$(read_secret "/fastbi/secrets/FABRIC_SERVER")" >> $ENV_FILE
                echo "FABRIC_DATABASE=$(read_secret "/fastbi/secrets/FABRIC_DATABASE")" >> $ENV_FILE
                echo "FABRIC_PORT=$(read_secret "/fastbi/secrets/FABRIC_PORT")" >> $ENV_FILE
                echo "FABRIC_AUTHENTICATION=$(read_secret "/fastbi/secrets/FABRIC_AUTHENTICATION")" >> $ENV_FILE
                ;;
        esac
    fi

    # Add git branch to .env file
    if [[ -n "${GIT_BRANCH}" ]]; then
        echo "GIT_BRANCH=${GIT_BRANCH}" >> $ENV_FILE
    fi
    
    # Set secure permissions
    chmod 600 $ENV_FILE
    chown celery:celery $ENV_FILE
    
    log_success ".env file created for Celery workers"
}

# Function to setup dbt project
setup_dbt_project() {
    local dbt_project_dir="/data/dbt_projects/"
    
    if [[ -d "$dbt_project_dir" ]]; then
        log_info "${ICON_GIT} Updating existing dbt project"
        log_info "DBT Project Directory: $dbt_project_dir"
        log_info "Project List: $(ls -l $dbt_project_dir | grep '^d' | awk '{print $6, $7, $8, $NF}')"
        log_info 'Fetching latest changes from dbt project repository.'
        
        # If specific branch is provided, switch to it
        if [[ -n "${GIT_BRANCH}" ]]; then
            log_info "Switching to branch: ${GIT_BRANCH}"
            (cd "$dbt_project_dir" || exit && \
             git config pull.rebase true && \
             git reset --hard && \
             git checkout "${GIT_BRANCH}" && \
             git pull origin "${GIT_BRANCH}")
        else
            (cd "$dbt_project_dir" || exit && \
             git config pull.rebase true && \
             git reset --hard && \
             git pull)
        fi
        (cd /usr/src/app || exit)
    else
        log_info "${ICON_GIT} Cloning new dbt project"
        if [[ -n "${GIT_BRANCH}" ]]; then
            log_info "Cloning DBT Project repository branch ${GIT_BRANCH}"
            git clone -b "${GIT_BRANCH}" "${GITLINK_SECRET}" /data/dbt_projects/ || {
                log_error "Failed to clone dbt project"
                exit 1
            }
        elif [[ -n "${GITLINK_SECRET}" ]]; then
            log_info 'Cloning DBT Project repository default branch'
            git clone "${GITLINK_SECRET}" /data/dbt_projects/ || {
                log_error "Failed to clone dbt project"
                exit 1
            }
        else
            log_error "DBT Project repository URL not provided"
            exit 1
        fi
    fi
    
    log_success "DBT project setup completed"
}

# Function to prepare dbt project
prepare_dbt_project() {
    log_info "${ICON_CONFIG} Preparing dbt project"
    
    log_info "Choosing the dbt project to run"
    log_info "Dbt project set: ${DBT_REPO_NAME}"
    
    log_info "Copying profiles from dbt project to root"
    mkdir -p /root/.dbt
    cp -r /data/dbt_projects/"${DBT_REPO_NAME}"/profiles.yml /root/.dbt/profiles.yml || {
        log_error "Failed to copy profiles.yml"
        exit 1
    }
    
    log_info "Checking dependencies"
    log_info "Download & Update dbt packages"
    /usr/local/bin/dbt deps --profiles-dir /data/dbt_projects/"${DBT_REPO_NAME}"/ --project-dir /data/dbt_projects/"${DBT_REPO_NAME}"/ || {
        log_error "Failed to install dbt dependencies"
        exit 1
    }
    
    if [ "${DEBUG}" = "true" ]; then
        log_info "Running dbt debug"
        /usr/local/bin/dbt debug --profiles-dir /data/dbt_projects/"${DBT_REPO_NAME}"/ --project-dir /data/dbt_projects/"${DBT_REPO_NAME}"/ || {
            log_error "dbt debug failed"
            exit 1
        }
    else
        log_info "dbt debug is disabled"
    fi
    
    if [ "${DBT_PARSE}" = "true" ]; then
        log_info "Parsing dbt project"
        /usr/local/bin/dbt parse --profiles-dir /data/dbt_projects/"${DBT_REPO_NAME}"/ --project-dir /data/dbt_projects/"${DBT_REPO_NAME}"/ || {
            log_error "dbt parse failed"
            exit 1
        }
    else
        log_info "dbt parse is disabled"
    fi
    
    log_success "DBT project prepared successfully"
}

# Function to start dbt server
start_dbt_server() {
    log_info "${ICON_SERVER} Starting DBT API Server"
    
    local gunicorn="gunicorn"
    if [ "${DBT_SERVER_ENABLE_DDTRACE}" = "true" ]; then
        gunicorn="ddtrace-run gunicorn"
    fi
    
    exec "${gunicorn}" dbt_server.server:app --timeout 600 \
        --worker-class uvicorn.workers.UvicornH11Worker \
        --workers ${DBT_SERVER_WORKER} \
        --bind 0.0.0.0:${DBT_SERVER_PORT} \
        --max-requests ${DBT_SERVER_MAX_REQUESTS} \
        --max-requests-jitter ${DBT_SERVER_MAX_REQUESTS_JITTER}
}

# Main execution
main() {
    log_info "Starting DBT API Server setup"
    
    setup_logging
    configure_environment
    setup_data_directory
    configure_data_warehouse
    create_env_file
    start_services
    setup_dbt_project
    prepare_dbt_project
    start_dbt_server
    
    log_success "DBT API Server setup completed"
}

# Run main function
main

# Keep the script running
tail -f "${CELERY_LOG}" &