FROM node:22-bookworm-slim
ARG ANT_VERSION=2.16.0
RUN apt-get update && apt-get install -y --no-install-recommends git curl ca-certificates jq bash && rm -rf /var/lib/apt/lists/* \
 && curl -fsSL "https://github.com/anthropics/anthropic-cli/releases/download/v${ANT_VERSION}/ant_${ANT_VERSION}_linux_amd64.tar.gz" | tar -xz -C /usr/local/bin ant \
 && git config --system credential.helper '!f() { test "$1" = get && echo username=x-access-token && echo "password=$GH_TOKEN"; }; f' \
 && git config --system user.name "cma-selfhosted-agent" && git config --system user.email "cma-selfhosted-agent@users.noreply.github.com"
USER node
WORKDIR /workspace
ENTRYPOINT ["ant", "beta:worker", "run", "--workdir", "/workspace", "--max-idle", "120s"]
