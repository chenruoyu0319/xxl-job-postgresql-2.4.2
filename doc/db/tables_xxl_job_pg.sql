--
-- XXL-JOB
-- Copyright (c) 2015-present, xuxueli.
--
-- PostgreSQL 初始化脚本：由 2.4.2 版本 doc/db/tables_xxl_job.sql（MySQL）等价转换而来
--
-- 使用说明：
--   1) 本脚本不含 create database / \c / search_path 等 psql 元命令，请先自行创建数据库，
--      再以目标库（如 xxl_job）身份执行本脚本；
--   2) 主键使用 serial / bigserial，脚本末尾统一通过 pg_get_serial_sequence 校正序列值，
--      避免显式插入 id=1 后新增数据主键冲突；
--   3) 已补齐 xxl_job_log_report.trigger_day 的唯一索引（MySQL 脚本中存在，PR #3218 遗漏）；
--   4) MySQL 的 tinyint 统一映射为 int2，Java 侧仍按 Integer 读取，语义不变。
--

-- ----------------------------
-- 1、任务信息表
-- ----------------------------
CREATE TABLE xxl_job_info (
  id                        serial       NOT NULL,
  job_group                 int4         NOT NULL,
  job_desc                  varchar(255) NOT NULL,
  add_time                  timestamp    DEFAULT NULL,
  update_time               timestamp    DEFAULT NULL,
  author                    varchar(64)  DEFAULT NULL,
  alarm_email               varchar(255) DEFAULT NULL,
  schedule_type             varchar(50)  NOT NULL DEFAULT 'NONE',
  schedule_conf             varchar(128) DEFAULT NULL,
  misfire_strategy          varchar(50)  NOT NULL DEFAULT 'DO_NOTHING',
  executor_route_strategy   varchar(50)  DEFAULT NULL,
  executor_handler          varchar(255) DEFAULT NULL,
  executor_param            varchar(512) DEFAULT NULL,
  executor_block_strategy   varchar(50)  DEFAULT NULL,
  executor_timeout          int4         NOT NULL DEFAULT 0,
  executor_fail_retry_count int4         NOT NULL DEFAULT 0,
  glue_type                 varchar(50)  NOT NULL,
  glue_source               text         DEFAULT NULL,
  glue_remark               varchar(128) DEFAULT NULL,
  glue_updatetime           timestamp    DEFAULT NULL,
  child_jobid               varchar(255) DEFAULT NULL,
  trigger_status            int2         NOT NULL DEFAULT 0,
  trigger_last_time         int8         NOT NULL DEFAULT 0,
  trigger_next_time         int8         NOT NULL DEFAULT 0,
  PRIMARY KEY (id)
);

COMMENT ON COLUMN xxl_job_info.job_group IS '执行器主键ID';
COMMENT ON COLUMN xxl_job_info.author IS '作者';
COMMENT ON COLUMN xxl_job_info.alarm_email IS '报警邮件';
COMMENT ON COLUMN xxl_job_info.schedule_type IS '调度类型';
COMMENT ON COLUMN xxl_job_info.schedule_conf IS '调度配置，值含义取决于调度类型';
COMMENT ON COLUMN xxl_job_info.misfire_strategy IS '调度过期策略';
COMMENT ON COLUMN xxl_job_info.executor_route_strategy IS '执行器路由策略';
COMMENT ON COLUMN xxl_job_info.executor_handler IS '执行器任务handler';
COMMENT ON COLUMN xxl_job_info.executor_param IS '执行器任务参数';
COMMENT ON COLUMN xxl_job_info.executor_block_strategy IS '阻塞处理策略';
COMMENT ON COLUMN xxl_job_info.executor_timeout IS '任务执行超时时间，单位秒';
COMMENT ON COLUMN xxl_job_info.executor_fail_retry_count IS '失败重试次数';
COMMENT ON COLUMN xxl_job_info.glue_type IS 'GLUE类型';
COMMENT ON COLUMN xxl_job_info.glue_source IS 'GLUE源代码';
COMMENT ON COLUMN xxl_job_info.glue_remark IS 'GLUE备注';
COMMENT ON COLUMN xxl_job_info.glue_updatetime IS 'GLUE更新时间';
COMMENT ON COLUMN xxl_job_info.child_jobid IS '子任务ID，多个逗号分隔';
COMMENT ON COLUMN xxl_job_info.trigger_status IS '调度状态：0-停止，1-运行';
COMMENT ON COLUMN xxl_job_info.trigger_last_time IS '上次调度时间';
COMMENT ON COLUMN xxl_job_info.trigger_next_time IS '下次调度时间';

-- ----------------------------
-- 2、任务日志表
-- ----------------------------
CREATE TABLE xxl_job_log (
  id                        bigserial    NOT NULL,
  job_group                 int4         NOT NULL,
  job_id                    int4         NOT NULL,
  executor_address          varchar(255) DEFAULT NULL,
  executor_handler          varchar(255) DEFAULT NULL,
  executor_param            varchar(512) DEFAULT NULL,
  executor_sharding_param   varchar(20)  DEFAULT NULL,
  executor_fail_retry_count int4         NOT NULL DEFAULT 0,
  trigger_time              timestamp    DEFAULT NULL,
  trigger_code              int4         NOT NULL,
  trigger_msg               text         DEFAULT NULL,
  handle_time               timestamp    DEFAULT NULL,
  handle_code               int4         NOT NULL,
  handle_msg                text         DEFAULT NULL,
  alarm_status              int2         NOT NULL DEFAULT 0,
  PRIMARY KEY (id)
);

COMMENT ON COLUMN xxl_job_log.job_group IS '执行器主键ID';
COMMENT ON COLUMN xxl_job_log.job_id IS '任务，主键ID';
COMMENT ON COLUMN xxl_job_log.executor_address IS '执行器地址，本次执行的地址';
COMMENT ON COLUMN xxl_job_log.executor_handler IS '执行器任务handler';
COMMENT ON COLUMN xxl_job_log.executor_param IS '执行器任务参数';
COMMENT ON COLUMN xxl_job_log.executor_sharding_param IS '执行器任务分片参数，格式如 1/2';
COMMENT ON COLUMN xxl_job_log.executor_fail_retry_count IS '失败重试次数';
COMMENT ON COLUMN xxl_job_log.trigger_time IS '调度-时间';
COMMENT ON COLUMN xxl_job_log.trigger_code IS '调度-结果';
COMMENT ON COLUMN xxl_job_log.trigger_msg IS '调度-日志';
COMMENT ON COLUMN xxl_job_log.handle_time IS '执行-时间';
COMMENT ON COLUMN xxl_job_log.handle_code IS '执行-状态';
COMMENT ON COLUMN xxl_job_log.handle_msg IS '执行-日志';
COMMENT ON COLUMN xxl_job_log.alarm_status IS '告警状态：0-默认、1-无需告警、2-告警成功、3-告警失败';

CREATE INDEX i_trigger_time ON xxl_job_log (trigger_time);
CREATE INDEX i_handle_code ON xxl_job_log (handle_code);

-- ----------------------------
-- 3、任务日志报表表
-- ----------------------------
CREATE TABLE xxl_job_log_report (
  id            serial      NOT NULL,
  trigger_day   timestamp   DEFAULT NULL,
  running_count int4        NOT NULL DEFAULT 0,
  suc_count     int4        NOT NULL DEFAULT 0,
  fail_count    int4        NOT NULL DEFAULT 0,
  update_time   timestamp   DEFAULT NULL,
  PRIMARY KEY (id)
);

COMMENT ON COLUMN xxl_job_log_report.trigger_day IS '调度-时间';
COMMENT ON COLUMN xxl_job_log_report.running_count IS '运行中-日志数量';
COMMENT ON COLUMN xxl_job_log_report.suc_count IS '执行成功-日志数量';
COMMENT ON COLUMN xxl_job_log_report.fail_count IS '执行失败-日志数量';

CREATE UNIQUE INDEX i_trigger_day ON xxl_job_log_report (trigger_day);

-- ----------------------------
-- 4、任务GLUE日志
-- ----------------------------
CREATE TABLE xxl_job_logglue (
  id          serial       NOT NULL,
  job_id      int4         NOT NULL,
  glue_type   varchar(50)  DEFAULT NULL,
  glue_source text         DEFAULT NULL,
  glue_remark varchar(128) NOT NULL,
  add_time    timestamp    DEFAULT NULL,
  update_time timestamp    DEFAULT NULL,
  PRIMARY KEY (id)
);

COMMENT ON COLUMN xxl_job_logglue.job_id IS '任务，主键ID';
COMMENT ON COLUMN xxl_job_logglue.glue_type IS 'GLUE类型';
COMMENT ON COLUMN xxl_job_logglue.glue_source IS 'GLUE源代码';
COMMENT ON COLUMN xxl_job_logglue.glue_remark IS 'GLUE备注';

-- ----------------------------
-- 5、执行器注册表
-- ----------------------------
CREATE TABLE xxl_job_registry (
  id             serial       NOT NULL,
  registry_group varchar(50)  NOT NULL,
  registry_key   varchar(255) NOT NULL,
  registry_value varchar(255) NOT NULL,
  update_time    timestamp    DEFAULT NULL,
  PRIMARY KEY (id)
);

CREATE INDEX i_g_k_v ON xxl_job_registry (registry_group, registry_key, registry_value);

-- ----------------------------
-- 6、执行器分组表
-- ----------------------------
CREATE TABLE xxl_job_group (
  id           serial      NOT NULL,
  app_name     varchar(64) NOT NULL,
  title        varchar(12) NOT NULL,
  address_type int2        NOT NULL DEFAULT 0,
  address_list text        DEFAULT NULL,
  update_time  timestamp   DEFAULT NULL,
  PRIMARY KEY (id)
);

COMMENT ON COLUMN xxl_job_group.app_name IS '执行器AppName';
COMMENT ON COLUMN xxl_job_group.title IS '执行器名称';
COMMENT ON COLUMN xxl_job_group.address_type IS '执行器地址类型：0=自动注册、1=手动录入';
COMMENT ON COLUMN xxl_job_group.address_list IS '执行器地址列表，多地址逗号分隔';

-- ----------------------------
-- 7、用户表
-- ----------------------------
CREATE TABLE xxl_job_user (
  id         serial       NOT NULL,
  username   varchar(50)  NOT NULL,
  password   varchar(50)  NOT NULL,
  role       int2         NOT NULL,
  permission varchar(255) DEFAULT NULL,
  PRIMARY KEY (id)
);

COMMENT ON COLUMN xxl_job_user.username IS '账号';
COMMENT ON COLUMN xxl_job_user.password IS '密码';
COMMENT ON COLUMN xxl_job_user.role IS '角色：0-普通用户、1-管理员';
COMMENT ON COLUMN xxl_job_user.permission IS '权限：执行器ID列表，多个逗号分割';

CREATE UNIQUE INDEX i_username ON xxl_job_user (username);

-- ----------------------------
-- 8、锁表
-- ----------------------------
CREATE TABLE xxl_job_lock (
  lock_name varchar(50) NOT NULL,
  PRIMARY KEY (lock_name)
);

COMMENT ON COLUMN xxl_job_lock.lock_name IS '锁名称';

-- ----------------------------
-- 9、初始化数据
-- ----------------------------
INSERT INTO xxl_job_group(id, app_name, title, address_type, address_list, update_time)
VALUES (1, 'xxl-job-executor-sample', '示例执行器', 0, NULL, '2018-11-03 22:21:31');

INSERT INTO xxl_job_info(id, job_group, job_desc, add_time, update_time, author, alarm_email, schedule_type, schedule_conf, misfire_strategy, executor_route_strategy, executor_handler, executor_param, executor_block_strategy, executor_timeout, executor_fail_retry_count, glue_type, glue_source, glue_remark, glue_updatetime, child_jobid)
VALUES (1, 1, '测试任务1', '2018-11-03 22:21:31', '2018-11-03 22:21:31', 'XXL', '', 'CRON', '0 0 0 * * ? *', 'DO_NOTHING', 'FIRST', 'demoJobHandler', '', 'SERIAL_EXECUTION', 0, 0, 'BEAN', '', 'GLUE代码初始化', '2018-11-03 22:21:31', '');

INSERT INTO xxl_job_user(id, username, password, role, permission)
VALUES (1, 'admin', 'e10adc3949ba59abbe56e057f20f883e', 1, NULL);

INSERT INTO xxl_job_lock (lock_name)
VALUES ('schedule_lock');

-- ----------------------------
-- 10、校正自增序列（显式插入 id 后必须执行，否则后续新增会主键冲突）
-- ----------------------------
SELECT setval(pg_get_serial_sequence('xxl_job_group', 'id'), COALESCE((SELECT MAX(id) FROM xxl_job_group), 1));
SELECT setval(pg_get_serial_sequence('xxl_job_info', 'id'), COALESCE((SELECT MAX(id) FROM xxl_job_info), 1));
SELECT setval(pg_get_serial_sequence('xxl_job_user', 'id'), COALESCE((SELECT MAX(id) FROM xxl_job_user), 1));
