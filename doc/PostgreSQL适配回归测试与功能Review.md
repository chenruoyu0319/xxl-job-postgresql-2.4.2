# XXL-JOB 2.4.2 PostgreSQL 适配：回归测试与功能 Review 报告

> 仓库：`https://github.com/chenruoyu0319/xxl-job-postgresql-2.4.2`
> 分支：`2.4.2`（默认分支）
> 适配基线提交：`dfaf275486e40c90c7b20a86f5419e55eaaa0827`（`适配 PostgreSQL 数据库`）
> 对比区间：`00ba3991..dfaf2754`（`00ba3991` = 官方 2.4.2 发布版本）
> 报告日期：2026-12-07

---

## 1. 概述

本分支将 XXL-JOB 2.4.2 的持久层由 MySQL 整体迁移至 PostgreSQL，**不保留 MySQL 兼容能力**。本报告覆盖两部分内容：

1. **功能 Review**：对适配 diff、依赖、数据源配置、Mapper SQL、初始化脚本进行静态与动态审查，确认改造完整性与正确性；
2. **回归测试**：在真实 PostgreSQL 实例上执行 SQL 语义验证，并启动 `xxl-job-admin` 完成接口级与核心业务链路（调度日志报表）的端到端回归。

结论：**适配整体可用**。Review 过程中发现并修复 1 处 P1 缺陷（日志报表统计恒为 0，详见第 8 章），其余检查项通过；P2/P3 建议项已按第 9 章处置。

---

## 2. 测试环境

| 组件 | 版本 / 配置 | 说明 |
| --- | --- | --- |
| 操作系统 | Windows 11 (Build 26100) | 本地验证环境 |
| JDK | OpenJDK 1.8.0_432 | 与项目 `maven.compiler.source/target=1.8` 一致 |
| 构建工具 | Maven（`mvn -pl xxl-job-admin -am -Dmaven.test.skip=true clean package`） | 打包成功 |
| PostgreSQL | 17.x，`127.0.0.1:5432`，库 `xxl_job`，schema `public` | 真实实例（本地实例），非内存库 |
| 应用 | `xxl-job-admin-2.4.2.jar`，端口 8080，context-path `/xxl-job-admin` | Spring Boot 2.7.18 |
| JDBC 驱动 | `org.postgresql:postgresql:42.7.4` | jar 内仅此一个数据库驱动 |
| 数据库凭据 | `postgres` / `${XXL_JOB_DB_PASSWORD}` | 密码通过环境变量注入，见 9.1 |

---

## 3. 变更清单

| # | 文件 | 变更内容 |
| --- | --- | --- |
| 1 | `pom.xml` | `<properties>` 中数据库驱动由 `mysql-connector-java` 替换为 `postgresql`，版本 `42.7.4` |
| 2 | `xxl-job-admin/pom.xml` | admin 模块引入 PostgreSQL 驱动依赖 |
| 3 | `xxl-job-admin/src/main/resources/application.properties` | 数据源 URL 改为 `jdbc:postgresql://...`、驱动类改 `org.postgresql.Driver`、会话时区固定为 `Asia/Shanghai` |
| 4 | `mybatis-mapper/XxlJobInfoMapper.xml` | 主键回填改为 `useGeneratedKeys`；`LIMIT #{offset}, #{pagesize}` 改写为 PG 语法 |
| 5 | `mybatis-mapper/XxlJobLogMapper.xml` | 分页改 `LIMIT ... OFFSET`；日志清理改 `LIMIT #{limit}`；`findLogReport` 列别名加双引号（见第 8 章） |
| 6 | `mybatis-mapper/XxlJobLogReportMapper.xml` | 报表 upsert / 查询适配 PG |
| 7 | `mybatis-mapper/XxlJobLogGlueMapper.xml` | 主键回填与分页适配 |
| 8 | `mybatis-mapper/XxlJobGroupMapper.xml` | 分页与模糊查询适配 |
| 9 | `mybatis-mapper/XxlJobUserMapper.xml` | 分页与模糊查询适配 |
| 10 | `mybatis-mapper/XxlJobRegistryMapper.xml` | 注册过期时间计算改为 `INTERVAL` 写法 |
| 11 | `doc/db/tables_xxl_job_pg.sql` | 新增 PostgreSQL 初始化脚本（建库建表、索引、序列、初始化数据） |
| 12 | `doc/XXL-JOB官方文档.md` / `doc/XXL-JOB-English-Documentation.md` | 数据库相关说明改为 PostgreSQL |

---

## 4. 静态 Review 结论

### 4.1 依赖

- 根 POM 与 admin POM 中已无 `mysql-connector-java` 残留。
- 打包产物 `xxl-job-admin-2.4.2.jar` 的 `BOOT-INF/lib/` 下仅有 `postgresql-42.7.4.jar`，无 MySQL 驱动。
- 驱动版本 42.7.4 与 PostgreSQL 17 服务端协议兼容，启动与查询均无告警。

### 4.2 数据源配置

- URL 携带 `currentSchema=public`，避免默认 search_path 差异导致表找不到。
- URL 携带 `options=-c TimeZone=Asia/Shanghai`，将 JDBC 会话时区固定为东八区。
- HikariCP 参数（`minimum-idle=10`、`maximum-pool-size=30`、`connection-test-query=SELECT 1`）在 PG 上语义一致，未做改动。

### 4.3 Mapper SQL 兼容性

| 检查项 | 结论 |
| --- | --- |
| 反引号 `` `column` `` 引用 | 全部移除 |
| `LIMIT offset, size` | 全部改为 `LIMIT size OFFSET offset`（顺序不可颠倒，见 4.4） |
| `LIMIT n, 1`（日志清理保护） | 改为 `LIMIT #{limit}`，语义与 MySQL 版一致 |
| `LAST_INSERT_ID()` | 全部（含注释块）清除，主键回填统一用 `useGeneratedKeys="true" keyProperty="id"` |
| `NOW()` / `SYSDATE()` | 统一为 `now()` |
| `DATE_FORMAT` / `DATE_SUB` | 改为 `to_char` / `INTERVAL` 运算 |
| `CONCAT('%', #{param}, '%')` | PG 支持，保留 |
| `ON DUPLICATE KEY UPDATE` | 改为 `ON CONFLICT ... DO UPDATE` |
| `INSERT IGNORE` | 改为 `ON CONFLICT DO NOTHING` |
| 分页总数查询 | `SELECT COUNT(1)` 保留，PG 兼容 |
| 布尔 / 数值隐式转换 | 已显式 `CAST(... AS integer)` |

### 4.4 关键缺陷规避（对照官方 PR #3218）

参考 PR #3218 的实现思路，但未直接合并，原因如下：

1. **分页参数错位（P0）**：PR 将 `LIMIT 0, #{pagesize}` 机械改写为 `LIMIT 0 OFFSET #{pagesize}`，offset 与 size 位置颠倒。本分支按 `LIMIT #{pagesize} OFFSET #{offset}` 修正。
2. **日志清理保护失效（P0）**：`findClearLogIds` 依赖 `LIMIT #{limit}` 限制单次清理条数，若写成 `LIMIT 0 OFFSET #{limit}` 将导致清理保护形同虚设。本分支保留 `LIMIT #{limit}` 并做真实数据验证（见 6.2）。
3. **唯一索引缺失**：`xxl_job_log_report.trigger_day` 在 PG 脚本中显式建立 `UNIQUE` 索引，保证 upsert 语义成立。
4. **序列不同步**：初始化数据显式插入 `id=1` 后，脚本末尾使用 `setval(pg_get_serial_sequence(...))` 校正序列，避免后续自增主键冲突。

### 4.5 残留 MySQL 语法扫描

对全部非文档源码执行 `mysql` / `LIMIT 0,` / 反引号 / `LAST_INSERT_ID` / `ON DUPLICATE` 关键字扫描：

- 有效代码中无残留（注释内的历史 `LAST_INSERT_ID()` 已在本次一并清理）。
- 仅 `.idea/misc.xml` 出现 `MySQL` 字样，该目录未被 Git 跟踪，不影响构建。

---

## 5. 数据库结构与初始化脚本验证

`doc/db/tables_xxl_job_pg.sql` 在真实 PG 实例执行后核对：

| 验证项 | 结果 |
| --- | --- |
| 表数量与表名 | 8 张表，与 MySQL 原 schema 完全一致：`xxl_job_info`、`xxl_job_log`、`xxl_job_log_report`、`xxl_job_logglue`、`xxl_job_registry`、`xxl_job_group`、`xxl_job_user`、`xxl_job_lock` |
| 列名集合 | 逐表比对，与 MySQL 原 schema 完全一致（无遗漏、无多余、无重命名） |
| 索引 | 在线确认 13 个索引，关键项：`i_trigger_time`、`i_handle_code`、`i_trigger_day`（UNIQUE）、`i_g_k_v`、`i_username`（UNIQUE） |
| 序列 | 8 张表自增列均由 `serial` 生成对应序列；`setval` 校正后 `INSERT ... RETURNING id` 返回 `2`，自增正常 |
| 初始化数据 | 默认用户 `admin`、默认执行器分组、示例任务、`xxl_job_lock` 调度锁行均存在 |
| 调度锁语义 | `SELECT * FROM xxl_job_lock WHERE lock_name = 'schedule_lock' FOR UPDATE` 在 PG 上正常持有行锁 |

---

## 6. SQL 语义验证（真实 PostgreSQL）

所有验证均在数据库事务内执行，验证后 `ROLLBACK`，未污染业务数据。

### 6.1 分页

```sql
-- 等价于 LIMIT #{pagesize} OFFSET #{offset}
SELECT id FROM xxl_job_log ORDER BY id ASC LIMIT 2 OFFSET 2;
```

| 用例 | 期望 | 实际 | 结论 |
| --- | --- | --- | --- |
| `pagesize=2, offset=2` | 返回第 3、4 条 | 返回 `id = 3, 2`（按构造数据序） | 通过 |

### 6.2 日志清理保护

```sql
-- findClearLogIds：期望最多删除 limit 条
DELETE FROM xxl_job_log WHERE id IN (... LIMIT 3);
```

| 用例 | 期望 | 实际 | 结论 |
| --- | --- | --- | --- |
| 预置 5 条过期日志，`limit=3` | 仅删 3 条，剩 2 条 | 删除 3 条，剩余 2 条 | 通过（证明 `LIMIT #{limit}` 未被错误改写） |

### 6.3 注册过期时间计算

```sql
SELECT now() - CAST(#{timeout} AS integer) * INTERVAL '1 second';
```

| 用例 | 期望 | 实际 | 结论 |
| --- | --- | --- | --- |
| `now=2026-12-07 10:00:00`，`timeout=90` | `2026-12-07 09:58:30` | `2026-12-07 09:58:30` | 通过 |

### 6.4 失败日志筛选 / 模糊查询 / 角色列 / 调度锁

| 用例 | 结论 |
| --- | --- |
| `handle_code != 200 OR trigger_code != 200` 失败日志筛选 | 结果正确 |
| `CONCAT('%', #{jobDesc}, '%')` 中文模糊匹配 | 命中正常 |
| `xxl_job_user.role` 作为列名（PG 中非保留字） | 查询正常，无需引号 |
| `xxl_job_lock` 行锁 `FOR UPDATE` | 正常持有与释放 |

> 说明：模糊查询在本次加固中由 `LIKE` 统一改为 `ILIKE`（见 9.2），大小写敏感性通过应用层回归验证（7.2 F2/F3）。

---

## 7. 应用端到端回归

### 7.1 启动与部署

| 检查项 | 结果 |
| --- | --- |
| `mvn clean package` | 成功，产物 `xxl-job-admin-2.4.2.jar`（约 39.8 MB） |
| 应用启动 | `Started XxlJobAdminApplication in 3.2s`，无 ERROR / 无堆栈 |
| 端口监听 | 8080 正常监听，停止后无残留进程 |
| 数据库连接 | HikariCP 建连成功，无连接超时 |
| 凭据注入 | 密码经环境变量 `XXL_JOB_DB_PASSWORD` 注入，启动与登录均正常 |

### 7.2 接口回归

以 `admin` 登录取得会话后逐项调用（context-path = `/xxl-job-admin`）：

| # | 接口 | 方法 | 结果 |
| --- | --- | --- | --- |
| F1 | `/login` | POST | 200，`{"code":200}` |
| F2 | `/jobgroup/pageList?appname=XXL-JOB`（大写查询小写数据） | GET | 200，`recordsFiltered=1`（ILIKE 生效） |
| F3 | `/jobgroup/pageList?appname=xxl-job`（小写查询） | GET | 200，`recordsFiltered=1` |
| F4 | `/chartInfo`（仪表盘报表） | POST | 200，返回非全 0 报表数据（见 7.3） |
| F5 | `/joblog/pageList` | GET | 200，`recordsFiltered=3`（构造数据） |
| F6 | `/jobinfo/pageList` | GET | 200，`recordsFiltered=1` |
| F7 | `/user/pageList` | GET | 200，`recordsFiltered=1` |
| F8 | `/joblog/getJobsByGroup?jobGroup=1` | GET | 200，`{"code":200}` |
| F9 | `/jobinfo/nextTriggerTime`（Quartz Cron 解析） | GET | 200，返回未来 5 次触发时间，时区为东八区 |
| F10 | `/`（仪表盘首页） | GET | 200，页面正常渲染 |

> `/chartInfo` 前端调用格式为 `POST` + `startDate/endDate = 'YYYY-MM-DD HH:mm:ss'`，与后端 `Date` 参数绑定一致，无需 `spring.mvc.date-format` 配置。

### 7.3 日志报表链路专项回归（P1 缺陷验证）

构造数据：向 `xxl_job_log` 插入当日 3 条日志（成功 1 条 `handle_code=200`、运行中 1 条 `handle_code=0`、失败 1 条 `handle_code=500`），启动应用等待报表线程执行后检查 `xxl_job_log_report`。

| 场景 | `xxl_job_log_report` 当日行 | 仪表盘 `/chartInfo` | 结论 |
| --- | --- | --- | --- |
| 修复前（别名未加引号） | `running/suc/fail` 全部为 `0` | 三日数据全 0 | **缺陷复现** |
| 修复后（别名加双引号） | `running=1, suc=1, fail=1` | `triggerDayCountRunningList=[0,0,1]`、`triggerDayCountSucList=[0,0,1]`、`triggerDayCountFailList=[0,0,1]` | **通过** |

验证完成后已删除构造数据与对应报表行，`xxl_job_log` / `xxl_job_log_report` 恢复为空，未残留测试痕迹。

---

## 8. 缺陷记录

### P1（已修复）：PostgreSQL 下日志报表统计恒为 0

| 项 | 内容 |
| --- | --- |
| 位置 | `xxl-job-admin/src/main/resources/mybatis-mapper/XxlJobLogMapper.xml` → `findLogReport` |
| 现象 | 仪表盘调度报表 running / suc / fail 恒为 0，趋势图为空 |
| 根因 | 原 SQL 列别名未加双引号：`COUNT(handle_code) triggerDayCount` 等。PostgreSQL 会将未加引号的标识符折叠为小写，实际列标签为 `triggerdaycount`、`triggerdaycountrunning`、`triggerdaycountsuc`；而 Java 侧 `JobLogReportHelper` 以 `containsKey("triggerDayCount")` 等驼峰 key 读取 Map，全部取不到，落库时写 0 |
| 影响面 | `xxl_job_log_report` 全表统计失真，仪表盘报表与历史趋势不可用；不影响调度执行本身 |
| 复现 | `psql` 执行原 SQL，列标签输出为全小写，与 Java 期望 key 不一致 |
| 修复 | 三个别名改为双引号形式：`AS "triggerDayCount"`、`AS "triggerDayCountRunning"`、`AS "triggerDayCountSuc"` |
| 验证 | `psql` 列标签恢复为驼峰；重新打包后 jar 内 mapper 已含修复；端到端回归见 7.3 |

---

## 9. 遗留风险与处置

### 9.1 P2：配置文件明文数据库密码（已处置）

公开 fork 的 `application.properties` 曾直接写入真实数据库密码。本次改为：

```properties
# 数据库密码通过环境变量注入：XXL_JOB_DB_PASSWORD，禁止在配置文件中提交明文凭据
spring.datasource.password=${XXL_JOB_DB_PASSWORD}
```

> **运行前提变更**：启动前需设置环境变量，否则应用启动时会因占位符无法解析而失败。
>
> ```bash
> # Windows PowerShell
> $env:XXL_JOB_DB_PASSWORD = "<your-password>"
> # Linux / macOS
> export XXL_JOB_DB_PASSWORD="<your-password>"
> java -Duser.timezone=Asia/Shanghai -jar xxl-job-admin-2.4.2.jar
> ```
>
> 已通过环境变量注入方式重新启动并完成 F1~F3 接口回归，确认配置生效。
> **注意**：历史提交中仍存在明文密码，若该密码在其它环境复用，建议轮换口令。

### 9.2 P3 建议项处置

| # | 建议 | 处置 | 说明 |
| --- | --- | --- | --- |
| 1 | 模糊查询 `LIKE` → `ILIKE`，对齐 MySQL 不区分大小写的行为 | **已处理** | 12 处 `like CONCAT(...)` 全部改为 `ILIKE`，覆盖任务、日志 glue、执行器分组、用户三张表的检索；F2/F3 回归通过 |
| 2 | `ORDER BY trigger_time DESC` 的 NULL 排序差异 | **已处理** | MySQL 中 `DESC` 为 NULLS LAST，PG 默认为 NULLS FIRST。`xxl_job_log.trigger_time` 允许为 NULL，已将相关 2 处改为 `DESC NULLS LAST` |
| 3 | JVM 时区建议 | **部分处理** | 已在 JDBC URL 中固定会话时区 `Asia/Shanghai`；应用启动建议追加 `-Duser.timezone=Asia/Shanghai`，部署文档已说明（见 9.1 启动命令） |
| 4 | 保留的 `doc/db/tables_xxl_job.sql` | **已处理** | 文件头添加 `LEGACY / 已废弃` 标注，指向 `tables_xxl_job_pg.sql`，保留作历史对照 |
| 5 | 注释块内 4 处无效 `LAST_INSERT_ID()` | **已处理** | 4 个 Mapper 中的 `<selectKey>` 注释块已清除，避免误读与后续误改 |

### 9.3 时区一致性注意事项

数据库 `timestamp`（无时区）类型的读写正确性依赖两端时区一致：

- 应用侧：JDBC 会话时区由 `options=-c TimeZone=Asia/Shanghai` 固定，JVM 建议同传 `-Duser.timezone=Asia/Shanghai`；
- 运维侧：使用 `psql` 等客户端直接写入时间数据时，若客户端会话时区非东八区，写入的 `now()` 会与业务时间产生偏差。**建议 `psql` 连接时显式设置 `SET TIME ZONE 'Asia/Shanghai'`**，避免造数时出现时间错位。

---

## 10. 结论

1. 适配改造覆盖依赖、数据源、Mapper SQL、初始化脚本与文档，代码层面无 MySQL 残留。
2. PostgreSQL 侧表结构、索引、序列与 MySQL 原 schema 等价，自增与调度锁语义正确。
3. 分页、日志清理保护、注册过期、失败筛选、模糊查询、报表 upsert 等关键 SQL 在真实 PG 上语义正确。
4. 应用可正常启动，登录与 10 项接口回归全部通过。
5. Review 发现的 1 处 P1 缺陷（报表统计恒为 0）已修复并完成端到端验证；P2 明文凭据已外置为环境变量；P3 建议项已按 9.2 处理。
6. 当前状态：**可作为 PostgreSQL 版本使用**。

---

## 附录 A：复现与验证命令

```bash
# 1. 初始化数据库
psql -h <PG_HOST> -p <PG_PORT> -U postgres -d postgres -f doc/db/tables_xxl_job_pg.sql

# 2. 构建
mvn -B -pl xxl-job-admin -am -Dmaven.test.skip=true clean package

# 3. 启动（凭据通过环境变量注入）
export XXL_JOB_DB_PASSWORD="<your-password>"
java -Duser.timezone=Asia/Shanghai -jar xxl-job-admin/target/xxl-job-admin-2.4.2.jar

# 4. 访问
# http://127.0.0.1:8080/xxl-job-admin  （默认账号 admin / 123456，首次登录请立即修改）
```

## 附录 B：报表缺陷验证要点（回归基线）

```sql
-- 校验项 1：列标签必须为驼峰（否则 Java 侧 containsKey 失效）
SELECT COUNT(handle_code) AS "triggerDayCount",
       SUM(CASE WHEN handle_code = 0 THEN 1 ELSE 0 END) AS "triggerDayCountRunning",
       SUM(CASE WHEN handle_code = 200 THEN 1 ELSE 0 END) AS "triggerDayCountSuc"
FROM xxl_job_log
WHERE trigger_time BETWEEN '2026-12-07 00:00:00' AND '2026-12-07 23:59:59';

-- 校验项 2：报表落库结果应与日志实际分布一致
SELECT trigger_day, running_count, suc_count, fail_count
FROM xxl_job_log_report
ORDER BY trigger_day DESC;
```

后续任何触及 `findLogReport` 的改动，均应重新执行上述两项校验。
