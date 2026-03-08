FROM python:3.11-slim

# 1. Use && to chain commands (single & is a background process in Linux)
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

RUN useradd -m -s /bin/bash model \
    && mkdir -p /workdir \
    && chown model:model /workdir

WORKDIR /workdir

# ------------ DO NOT CHANGE BELOW --------------
# These lines are fixed. They put your files into /tests/
COPY ./tests/ /tests/
COPY ./solution.sh /tests/
COPY ./grader.py /tests/
COPY ./data /workdir/data

# --- ADD THIS RIGHT HERE ---
# This gives the 'model' user permission and tells Docker to START the script
RUN chmod +x /tests/solution.sh && chown -R model:model /tests
USER model
ENTRYPOINT ["python3", "/tests/solution.sh"]