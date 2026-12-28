FROM postgres:17-trixie AS db
RUN apt-get update && apt-get install -y --no-install-recommends postgresql-17-postgis-3 \
    && rm -rf /var/lib/apt/lists/*
COPY docker/init-db.sh /docker-entrypoint-initdb.d/

FROM debian:trixie-slim AS renderer
RUN apt-get update && apt-get install -y --no-install-recommends python3-mapscript gunicorn curl \
    && rm -rf /var/lib/apt/lists/* \
    && python3 -c 'import gunicorn, mapscript'
WORKDIR /app
COPY lib/mapserver/ lib/mapserver/
COPY bin/mapwarper-renderer bin/
RUN install -d -m 700 -o 10001 -g 10001 /run/mapwarper \
    && install -d -o 10001 -g 10001 public/mapimages public/mapimages/src \
       public/mapimages/dst public/mapimages/dst/png db/maptileindex
USER 10001:10001
CMD ["bin/mapwarper-renderer"]

FROM ruby:4.1.0-slim-trixie AS base
WORKDIR /app
ENV RAILS_ENV=production BUNDLE_FROZEN=true BUNDLE_WITHOUT=development:test:doc

FROM base AS gems
RUN apt-get update && apt-get install -y --no-install-recommends build-essential pkg-config libpq-dev libgeos-dev libyaml-dev libffi-dev libssl-dev
COPY Gemfile Gemfile.lock ./
RUN bundle install --jobs 3

FROM gems AS test-gems
ENV BUNDLE_WITHOUT=development:production:doc
RUN bundle install --jobs 3

FROM base AS runtime
RUN apt-get update && apt-get install -y --no-install-recommends gdal-bin imagemagick file nodejs libpq5 curl \
    && rm -rf /var/lib/apt/lists/*
COPY docker/application.yml docker/database.yml config/
RUN useradd --uid 10001 --user-group --create-home mapwarper \
    && install -d -o 10001 -g 10001 tmp log log/imports db/imports public/uploads public/mapimages \
       public/mapimages/src public/mapimages/dst public/mapimages/dst/png db/maptileindex \
       storage storage/imports storage/failed_uploads public/assets \
    && install -d -m 700 -o 10001 -g 10001 /run/mapwarper

FROM runtime AS test
RUN apt-get update && apt-get install -y --no-install-recommends chromium chromium-driver fonts-liberation \
    && rm -rf /var/lib/apt/lists/*
COPY --from=test-gems /usr/local/bundle /usr/local/bundle
ENV RAILS_ENV=test BUNDLE_WITHOUT=development:production:doc
COPY . .
USER mapwarper

FROM runtime AS web
COPY --from=gems /usr/local/bundle /usr/local/bundle
COPY . .
USER mapwarper
RUN SECRET_KEY_BASE_DUMMY=1 bundle exec rails assets:precompile && rm -rf tmp/cache tmp/local_secret.txt
CMD ["bundle", "exec", "puma", "-b", "tcp://0.0.0.0:3000", "-t", "1:5"]
