> [!WARNING]
> ## This project is no longer maintained
> fast.bi was archived in December 2026. There will be no further development, bug fixes or security updates.
>
> **Do not use it for new deployments.** The platform bundles third-party services whose versions are out of date and contain known, unpatched security vulnerabilities.
>
> **If you are running fast.bi today:** plan a migration, or fork the code and take over patching and upgrading the bundled services yourself. Until then, do not expose it to the public internet.
>
> The code remains available under its existing licence, and you are welcome to fork it. Thank you to everyone who used and contributed to fast.bi.

# DBT API Server Core

A high-performance dbt-core API server image that runs dedicated, pre-warmed servers per dbt project for executing dbt workloads. Optimized for Fast.BI and used with Airflow's DbtApiOperator.

## Overview

This image provides a production-grade dbt-core API server built on FastAPI and Gunicorn. For each dbt project, a dedicated server is created and pre-warmed to minimize cold starts and deliver consistent, low-latency execution of dbt commands. It is the recommended and best-performing way to run dbt workloads in Fast.BI and integrates seamlessly with Airflow via DbtApiOperator.

## Architecture

### Core Components

- **dbt API Server**: FastAPI-based service exposing endpoints to execute and monitor dbt workloads.
- **Pre-warming Engine**: Prepares the project context and dependencies on startup for minimal task latency.
- **Adapter Support**: Includes dbt adapters for BigQuery, Snowflake, Redshift, and Fabric.
- **Worker Orchestration**: Optional Celery/Redis integration for async/background workload handling.
- **Observability**: Structured logging and health endpoints for runtime diagnostics.

## Docker Image

### Base Image
- **Base**: Python 3.11.11-slim-bullseye

### Build

```bash
# Build the image
docker build -t dbt-api-server-core .
```

### Environment Variables

- `DBT_PROJECT_ROOT` - Absolute path to the dbt project (mounted inside the container)
- `DBT_PROFILES_DIR` - Path to dbt profiles directory
- `DBT_ENV` - Environment label (e.g., dev, prod)
- `GIT_REPO_URL` - Optional Git URL to clone the dbt project
- `GIT_BRANCH` - Optional branch to checkout for the project
- `PORT` - Service port (default: 8080)
- `WORKERS` - Gunicorn workers (default: 4)
- `TIMEOUT` - Gunicorn timeout seconds (default: 120)
- `ENABLE_CELERY` - Enable Celery-based background execution (true/false)

## Main Functionality

- **Dedicated per-project server**: One server per dbt project ensures isolation and stable performance.
- **Pre-warmed runtime**: Models, packages, and environment are initialized at startup to reduce execution latency.
- **API endpoints**: Execute, track, and fetch dbt run/test/seed/build results programmatically.
- **Airflow integration**: Designed for Airflow DbtApiOperator to submit tasks and poll status.
- **Multi-warehouse support**: BigQuery, Snowflake, Redshift, and Fabric adapters are included.

## Usage with Airflow (DbtApiOperator)

- Point the operator to the service URL of this container
- Provide project-specific environment and authorization
- Submit dbt commands (run/test/seed/build) and poll for completion

## Health Checks

```bash
# Check container health
docker inspect --format='{{.State.Health.Status}}' dbt-api-server-core

# View health check logs
docker inspect --format='{{range .State.Health.Log}}{{.Output}}{{end}}' dbt-api-server-core
```

## Troubleshooting

- **Project not found**: Ensure `DBT_PROJECT_ROOT` is mounted and readable
- **Profiles missing**: Set `DBT_PROFILES_DIR` correctly or mount `.dbt/profiles.yml`
- **Adapter errors**: Confirm the target warehouse adapter and credentials are configured
- **Slow first run**: Pre-warming occurs on startup; subsequent runs are faster

## Getting Help

- **Documentation**: https://wiki.fast.bi
- **Issues**: https://github.com/fast-bi/dbt-api-server-core/issues
- **Email**: support@fast.bi

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Add tests if applicable
5. Submit a pull request

## License

This project is licensed under the MIT License - see the LICENSE file for details.

