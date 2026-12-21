ARG BUILD_ENV=development
ARG PROD_ASSETS
FROM node:26 AS node_base
FROM python:3.11

# ARGs declared before the first FROM are only in scope for FROM lines
# themselves; they must be redeclared here to be visible to RUN.
ARG BUILD_ENV=development
ARG PROD_ASSETS

# Node, npm, and yarn (matching production: heroku-26 runs Python 3.11 + Node 26)
COPY --from=node_base /usr/local/lib/node_modules /usr/local/lib/node_modules
COPY --from=node_base /usr/local/bin/node /usr/local/bin/node
RUN ln -s /usr/local/lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm
RUN ln -s /usr/local/lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx
# Node 26 images no longer bundle Yarn 1 or corepack, so install the Yarn 1 launcher
# from npm instead (.dockerignore keeps .yarnrc and .yarn/ out of the image).
RUN npm install --global yarn@1.22.22
RUN node --version && npm --version && yarn --version

# System setup:
RUN apt-get update \
  && apt-get install -y gettext redis-tools --no-install-recommends \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Env setup:
ENV PYTHONPATH=/app
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1
ENV DJANGO_SETTINGS_MODULE=config.settings.production

# Salesforce CLI, pinned in sfcli/ and run on this image's Node. It lives
# outside /app because docker-compose bind-mounts the checkout over /app.
COPY ./sfcli/package.json ./sfcli/package-lock.json /opt/sfcli/
RUN npm ci --prefix /opt/sfcli --omit=dev --no-audit --no-fund
ENV PATH="/opt/sfcli/node_modules/.bin:${PATH}"

# Python requirements:
COPY ./requirements requirements
RUN pip install --no-cache-dir --upgrade pip pip-tools \
    && pip install --no-cache-dir -r requirements/prod.txt
RUN if [ "${BUILD_ENV}" = "development" ] ; then \
    pip install --no-cache-dir -r requirements/dev.txt; \
    fi

# JS client setup:
COPY ./package.json package.json
COPY ./yarn.lock yarn.lock
RUN yarn install --check-files

COPY . /app

# Avoid building prod assets in development
RUN if [ "${BUILD_ENV}" = "production" ] || [ -n "${PROD_ASSETS}" ] ; then yarn prod ; else mkdir -p dist/prod ; fi

# This is not a real key! It is present because we need a key
# that matches the structure of the real value to launch the application.
RUN \
  DB_ENCRYPTION_KEY="Ul-OySkEawSxUc7Ck13Twu2109IzIFh54C1WXO9KAFE=" \
  GITHUB_TOKEN="sample token" \
  SFDX_CLIENT_SECRET="sample secret" \
  SFDX_CLIENT_CALLBACK_URL="sample callback" \
  SFDX_CLIENT_ID="sample id" \
  python manage.py collectstatic --noinput

CMD /app/start-server.sh
