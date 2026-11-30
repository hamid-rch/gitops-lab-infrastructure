FROM nginx:1.30.8

ARG APP_VERSION=0.0.0
ARG COMMIT_SHA=local
ARG PIPELINE_ID=local
ARG BUILD_TIME=local

COPY site/index.html.template /tmp/index.html.template

RUN envsubst '${APP_VERSION} ${COMMIT_SHA} ${PIPELINE_ID} ${BUILD_TIME}' \
    < /tmp/index.html.template \
    > /usr/share/nginx/html/index.html \
    && rm /tmp/index.html.template \
    && nginx -t

EXPOSE 80
