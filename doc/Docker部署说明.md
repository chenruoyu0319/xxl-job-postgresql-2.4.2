# XXL-JOB（PostgreSQL 版）Docker 部署说明

本目录配套提供一套可直接使用的容器化脚本，用于快速验证或部署 PostgreSQL 版本的调度中心（`xxl-job-admin`）：

| 文件 | 说明 |
| --- | --- |
| `Dockerfile` | 多阶段构建：Maven + JDK 8 编译打包，仅将 JRE 与可执行 jar 打入运行镜像 |
| `docker-compose.yml` | `postgres` + `xxl-job-admin` 一键编排，首次启动自动执行 `doc/db/tables_xxl_job_pg.sql` 初始化 |
| `.dockerignore` | 构建上下文过滤，排除 `.git`、`target`、日志与本地环境文件 |
| `.env.example` | 环境变量示例（数据库密码、端口、accessToken 等），复制为 `.env` 后使用 |

> 说明：`xxl-job-admin/Dockerfile`、`xxl-job-executor-samples/.../Dockerfile` 为上游官方保留的单体镜像脚本（依赖本机已执行 `mvn package`）；根目录 `Dockerfile` 为本次新增的自包含构建脚本，无需在宿主机安装 JDK 与 Maven。

---

## 1. 前置条件

- Docker Engine 20.10+（或 Docker Desktop）
- Docker Compose v2（`docker compose` 子命令）
- 可访问镜像仓库与 Maven 中央仓库；国内网络可在 `.env` 中设置 `MAVEN_MIRROR_URL`

构建镜像的基础镜像：`maven:3.8-openjdk-8`（构建阶段）、`eclipse-temurin:8-jre-jammy`（运行阶段），与项目 `maven.compiler.source/target=1.8` 保持一致。

---

## 2. 方式一：docker compose 一键启动（推荐，自带 PostgreSQL）

```bash
# 1) 准备环境变量，务必修改 POSTGRES_PASSWORD
cp .env.example .env

# 2) 构建并启动（首次会编译打包，耗时取决于网络）
docker compose up -d --build

# 3) 查看状态与日志
docker compose ps
docker compose logs -f xxl-job-admin
```

启动完成后访问：`http://127.0.0.1:8080/xxl-job-admin`，默认账号 `admin / 123456`，**登录后请立即修改密码**。

编排拓扑：

```
┌──────────────────────┐        服务名 postgres        ┌───────────────────────┐
│  xxl-job-admin:8080  │ ───────────────────────────▶ │  postgres:5432         │
│  (Spring Boot 2.7)   │   jdbc:postgresql://postgres │  db=xxl_job            │
└──────────────────────┘                              │  首次启动执行建表脚本  │
                                                      └───────────────────────┘
```

- 调度中心通过 **服务名 `postgres`** 连接数据库，容器内不能使用 `127.0.0.1` 指向数据库容器；
- `postgres` 服务带 `pg_isready` 健康检查，调度中心在数据库就绪后才启动，避免首次启动因建表未完成而失败；
- 建表脚本通过 `/docker-entrypoint-initdb.d/01_tables_xxl_job_pg.sql` 挂载，**仅在数据卷为空时执行一次**。

---

## 3. 方式二：只构建镜像，连接已有 PostgreSQL

```bash
# 构建（可选 --build-arg MAVEN_MIRROR_URL 加速依赖下载）
docker build -t xxl-job-postgresql-admin:2.4.2 \
  --build-arg MAVEN_MIRROR_URL=https://maven.aliyun.com/repository/public .

# 运行：数据库连接信息通过 PARAMS 覆盖，密码通过 XXL_JOB_DB_PASSWORD 注入
docker run -d --name xxl-job-admin \
  -p 8080:8080 \
  -e XXL_JOB_DB_PASSWORD='<你的数据库密码>' \
  -e PARAMS="--spring.datasource.url=jdbc:postgresql://<数据库地址>:5432/xxl_job?currentSchema=public&ssl=false&options=-c%20TimeZone%3DAsia%2FShanghai \
             --spring.datasource.username=<数据库用户名> \
             --xxl.job.accessToken=<自定义token>" \
  -v "$(pwd)/logs:/data/applogs" \
  xxl-job-postgresql-admin:2.4.2
```

### 3.1 数据库地址怎么填（易错点）

| 数据库所在位置 | 应填写的地址 |
| --- | --- |
| compose 中的 `postgres` 服务 | `postgres`（服务名，推荐） |
| 宿主机本机 PostgreSQL（Docker Desktop / Windows / macOS） | `host.docker.internal` |
| 宿主机本机 PostgreSQL（Linux） | `host.docker.internal`（需 `--add-host=host.docker.internal:host-gateway`）或 `172.17.0.1` |
| 独立数据库服务器 | 该服务器的内网/公网地址 |

容器内的 `127.0.0.1` 永远指向容器自身，因此仓库 `application.properties` 中的 `127.0.0.1:5432` 只是**本地直接运行 jar 时的默认示例值**，容器部署时需按上表覆盖。

---

## 4. 环境变量说明

| 变量 | 作用 | 默认值 |
| --- | --- | --- |
| `POSTGRES_DB` | 初始化数据库名 | `xxl_job` |
| `POSTGRES_USER` | 数据库用户名 | `postgres` |
| `POSTGRES_PASSWORD` | 数据库密码，同时作为调度中心数据源密码注入 | 必填，无默认值 |
| `POSTGRES_VERSION` | PostgreSQL 镜像版本 | `17-alpine` |
| `POSTGRES_PORT` | 宿主机数据库端口映射 | `5432` |
| `ADMIN_PORT` | 宿主机调度中心端口映射 | `8080` |
| `XXL_JOB_VERSION` | 镜像 tag | `2.4.2` |
| `XXL_JOB_ACCESS_TOKEN` | 调度中心与执行器通信令牌 | `default_token` |
| `TZ` | 时区 | `Asia/Shanghai` |
| `MAVEN_MIRROR_URL` | Maven 仓库镜像（构建加速） | 空 |

调度中心内部配置项（`JAVA_OPTS`、`PARAMS`）沿用镜像默认值，如需调整可在 `docker-compose.yml` 的 `environment` 中追加。

---

## 5. 数据与日志

- 数据卷：`xxl-job-pgdata`（由 compose 命名卷管理），执行 `docker compose down` 不会删除；需重置请用 `docker compose down -v`；
- 应用日志：宿主机 `./logs` 挂载到容器 `/data/applogs`，对应 `xxl-job-admin.log` 与归档文件；
- 修改建表脚本后需清空数据卷重新初始化，否则脚本不会再次执行。

---

## 6. 常见问题

| 现象 | 原因与处理 |
| --- | --- |
| 启动报 `POSTGRES_PASSWORD is required` | 未创建 `.env`，执行 `cp .env.example .env` 并设置密码 |
| 启动报 `Connection refused` / `UnknownHostException` | 数据库地址填写错误，容器内不要用 `127.0.0.1`，见 3.1 |
| 报表统计数字为 0 | 旧镜像问题，本分支已在 `XxlJobLogMapper.xml` 修复（别名加引号），确认使用最新构建 |
| 登录后页面报错、提示表不存在 | 数据卷非空导致初始化脚本未执行，清空卷（`docker compose down -v`）后重启 |
| 容器时间与宿主机不一致 | 检查 `TZ=Asia/Shanghai` 是否被覆盖，JDBC 连接串中 `options=-c TimeZone=Asia/Shanghai` 需与之一致 |
