# Top level build args
ARG build_for=linux/amd64
ARG BASE_IMAGE=python:3.11.11-slim-bullseye

# Stage 1: Base system setup
FROM --platform=$build_for $BASE_IMAGE as base
LABEL maintainer=support@fast.bi

# Set environment variables
ENV ALLOW_ORCHESTRATED_SHUTDOWN=on \
    MEMORY_LIMIT=2Gi \
    EPHEMERAL_STORAGE_LIMIT=4Gi \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

# Install system dependencies in a single layer
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        software-properties-common \
        curl \
        ca-certificates \
        apt-transport-https \
        gnupg \
        cl-base64 \
        iputils-ping \
        git \
        libpq-dev \
        openssh-client \
        openssl \
        libexpat1 \
        libgstreamer1.0-0 \
        python3.9-minimal \
        python3.9 \
        libpython3.9-minimal \
        libpython3.9-stdlib \
        linux-libc-dev \
        gcc && \
    # Setup Google Cloud SDK
    echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" | tee /etc/apt/sources.list.d/google-cloud-sdk.list && \
    curl https://packages.cloud.google.com/apt/doc/apt-key.gpg | apt-key --keyring /usr/share/keyrings/cloud.google.gpg add - && \
    apt-get update && \
    apt-get install -y google-cloud-sdk && \
    # Clean up
    apt-get clean && \
    rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/* && \
    apt-get autoremove -y

# Stage 2: Python dependencies
FROM base as python-deps

WORKDIR /usr/src/app

# Copy only requirements file first to leverage cache
COPY requirements.txt .

# Install Python dependencies
RUN pip install --upgrade pip && \
    pip install --no-cache-dir --upgrade -r requirements.txt && \
    pip install --force-reinstall MarkupSafe==2.0.1

# Stage 3: Application setup
FROM python-deps as app

# Create non-root user
RUN groupadd -g 999 restricted && \
    useradd -s /bin/sh -m -d /home/restricted -r -u 999 -g restricted restricted

# Copy configuration files
COPY ./configs/celeryd /etc/default/celeryd
COPY ./bash/celeryd.sh /etc/init.d/celeryd

# Create celery worker user and set permissions
RUN groupadd celery && \
    useradd celery -g celery && \
    chmod 640 '/etc/default/celeryd'

# Install redis server
COPY ./bash/ubuntu-setup-redis.sh /usr/src/app/bash/
RUN /usr/src/app/bash/ubuntu-setup-redis.sh

# Copy application code and scripts
COPY ./bash /usr/src/app/bash
COPY ./dbt_server /usr/src/app/dbt_server
COPY ./dbt_worker /usr/src/app/dbt_worker

# Make scripts executable and set permissions
RUN chmod +x /usr/src/app/bash/ubuntu-run.sh && \
    chown -R restricted:restricted /usr/src/app

# Expose port
EXPOSE 8585

# Switch to non-root user
USER restricted

# Define the command to run your script
CMD ["/usr/src/app/bash/ubuntu-run.sh"]