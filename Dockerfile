# syntax=docker/dockerfile:1
#
# XXL-JOB Admin - PostgreSQL edition
# Multi-stage build: compile with Maven (JDK 8), ship a slim JRE runtime image.
#
# Build:  docker build -t xxl-job-postgresql-admin:2.4.2 .
# Run:    docker run -e XXL_JOB_DB_PASSWORD=*** -p 8080:8080 xxl-job-postgresql-admin:2.4.2
# Doc:    doc/Docker部署说明.md

# ------------------------------------------------------------------ build stage
FROM maven:3.8-openjdk-8 AS build

WORKDIR /build

# Optional Maven mirror, e.g. https://maven.aliyun.com/repository/public
ARG MAVEN_MIRROR_URL=""
RUN if [ -n "${MAVEN_MIRROR_URL}" ]; then \
        mkdir -p /root/.m2 && \
        printf '<settings><mirrors><mirror><id>build-mirror</id><mirrorOf>*</mirrorOf><url>%s</url></mirror></mirrors></settings>' \
            "${MAVEN_MIRROR_URL}" > /root/.m2/settings.xml; \
    fi

# Resolve dependencies first, so source changes do not invalidate this layer.
COPY pom.xml ./
COPY xxl-job-core/pom.xml xxl-job-core/pom.xml
COPY xxl-job-admin/pom.xml xxl-job-admin/pom.xml
COPY xxl-job-executor-samples/pom.xml xxl-job-executor-samples/pom.xml
COPY xxl-job-executor-samples/xxl-job-executor-sample-springboot/pom.xml xxl-job-executor-samples/xxl-job-executor-sample-springboot/pom.xml
COPY xxl-job-executor-samples/xxl-job-executor-sample-frameless/pom.xml xxl-job-executor-samples/xxl-job-executor-sample-frameless/pom.xml
RUN mvn -B -pl xxl-job-admin -am -Dmaven.test.skip=true dependency:go-offline || true

COPY . .
RUN mvn -B -pl xxl-job-admin -am -Dmaven.test.skip=true \
        -Dmaven.source.skip=true -Dmaven.javadoc.skip=true clean package \
 && ls xxl-job-admin/target/xxl-job-admin-*.jar | grep -v -e sources -e javadoc | head -n 1 | xargs -I{} cp {} /build/app.jar

# ---------------------------------------------------------------- runtime stage
FROM eclipse-temurin:8-jre-jammy

LABEL org.opencontainers.image.title="xxl-job-admin-postgresql" \
      org.opencontainers.image.description="XXL-JOB 2.4.2 admin console, adapted for PostgreSQL" \
      org.opencontainers.image.licenses="GPL-3.0"

ENV TZ=Asia/Shanghai \
    PARAMS="" \
    JAVA_OPTS="-Xms512m -Xmx512m -Duser.timezone=Asia/Shanghai -Dfile.encoding=UTF-8"

WORKDIR /app
COPY --from=build /build/app.jar /app/app.jar

# application logs are written to /data/applogs/xxl-job, mount a volume to persist them
RUN mkdir -p /data/applogs
VOLUME ["/data/applogs"]

EXPOSE 8080

# PARAMS accepts standard Spring Boot CLI arguments, e.g.
#   PARAMS="--spring.datasource.url=jdbc:postgresql://postgres:5432/xxl_job?currentSchema=public&ssl=false"
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar $PARAMS"]
