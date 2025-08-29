#!/bin/bash
#

set -o errexit
catch() {
    echo 'catching!'
    if [ "$1" != "0" ]; then
    # error handling goes here
    echo "Error $1 occurred on $2"
    fi
}
trap 'catch $? $LINENO' EXIT

tsb_dbt_core_api_server_version='v0.0.7.1'

docker buildx build . \
  --pull \
  --tag europe-central2-docker.pkg.dev/fast-bi-common/bi-platform/tsb-dbt-core-api-server:${tsb_dbt_core_api_server_version} \
  --platform linux/amd64 \
  --push

#docker run -p 8085:8085 docker.io/library/dbt-fastbi-server:latest
#docker run -it -p 8085:8085 -it docker.io/library/dbt-fastbi-server:latest /bin/bash

# curl -X 'POST' \
#   'http://127.0.0.1:8586/invocations' \
#   -H 'accept: application/json' \
#   -H 'Content-Type: application/json' \
#   -d '{
#   "command": [
#     "--log-level", "info", "build", "--exclude", "package:re_data", "--profiles-dir", "/data/tsb_example_dbt_elt"
#   ],
#   "task_id": "7",
#   "project_dir": "/data/tsb_example_dbt_elt"
# }'

# curl -X 'GET' \
#   'http://127.0.0.1:8586/invocations/7' \
#   -H 'accept: application/json'