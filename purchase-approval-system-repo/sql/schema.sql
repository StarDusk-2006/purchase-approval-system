-- Purchase Request & Approval System: schema (PostgreSQL 14+)
-- Run once on an empty database.

BEGIN;

-- ---------- Reference / config ----------

CREATE TABLE employees (
    id           BIGSERIAL PRIMARY KEY,
    telegram_id  BIGINT      NOT NULL UNIQUE,
    name         TEXT        NOT NULL,
    department   TEXT        NOT NULL,
    role         TEXT        NOT NULL DEFAULT 'employee'
                 CHECK (role IN ('employee','team_lead','dept_manager','finance_director')),
    is_active    BOOLEAN     NOT NULL DEFAULT TRUE,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Who may approve what. department NULL = all departments (e.g. finance).
CREATE TABLE approvers (
    id              BIGSERIAL PRIMARY KEY,
    employee_id     BIGINT      NOT NULL REFERENCES employees(id),
    level           SMALLINT    NOT NULL CHECK (level BETWEEN 1 AND 3),
    department      TEXT,
    approval_limit  NUMERIC(12,2),            -- NULL = no upper limit
    is_active       BOOLEAN     NOT NULL DEFAULT TRUE,
    UNIQUE (employee_id, level, department)
);

-- Thresholds and rules live here, never hard-coded in workflows.
CREATE TABLE policy_config (
    rule_name    TEXT PRIMARY KEY,
    value        TEXT NOT NULL,
    description  TEXT
);

CREATE TABLE department_budgets (
    department     TEXT PRIMARY KEY,
    monthly_limit  NUMERIC(12,2) NOT NULL
);

-- ---------- Core data ----------

CREATE TABLE purchase_requests (
    id                    BIGSERIAL PRIMARY KEY,
    employee_id           BIGINT      NOT NULL REFERENCES employees(id),
    telegram_chat_id      BIGINT      NOT NULL,
    telegram_update_id    BIGINT      UNIQUE,   -- idempotency: webhook retries cannot create duplicates
    raw_message           TEXT        NOT NULL,

    item                  TEXT,
    category              TEXT,
    quantity              INTEGER     CHECK (quantity IS NULL OR quantity > 0),
    unit_cost             NUMERIC(12,2),
    total_cost            NUMERIC(12,2) CHECK (total_cost IS NULL OR total_cost >= 0),
    currency              CHAR(3)     NOT NULL DEFAULT 'EGP',
    department            TEXT,
    reason                TEXT,
    delivery_date         DATE,

    confidence            NUMERIC(3,2) CHECK (confidence IS NULL OR confidence BETWEEN 0 AND 1),
    flags                 JSONB       NOT NULL DEFAULT '{}'::jsonb,  -- duplicate, over_budget, suspicious_text...
    clarification_rounds  SMALLINT    NOT NULL DEFAULT 0,

    status                TEXT        NOT NULL DEFAULT 'received'
                          CHECK (status IN ('received','extracted','needs_clarification','validated',
                                            'pending_approval','clarification_requested',
                                            'approved','rejected','executed','cancelled','expired')),
    approval_level        SMALLINT    CHECK (approval_level BETWEEN 1 AND 3),
    assigned_approver_id  BIGINT      REFERENCES approvers(id),

    created_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at            TIMESTAMPTZ NOT NULL DEFAULT now(),
    pending_since         TIMESTAMPTZ,           -- set when sent to approver (approval-time metrics)
    decided_at            TIMESTAMPTZ
);

CREATE INDEX idx_pr_status           ON purchase_requests (status);
CREATE INDEX idx_pr_employee_created ON purchase_requests (employee_id, created_at DESC);
CREATE INDEX idx_pr_dept_created     ON purchase_requests (department, created_at DESC);

CREATE TABLE approvals (
    id           BIGSERIAL PRIMARY KEY,
    request_id   BIGINT      NOT NULL REFERENCES purchase_requests(id),
    approver_id  BIGINT      NOT NULL REFERENCES approvers(id),
    decision     TEXT        NOT NULL CHECK (decision IN ('approved','rejected','clarification')),
    comment      TEXT,
    decided_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- One final decision per request: blocks double-clicks and late duplicate callbacks.
CREATE UNIQUE INDEX uq_approvals_final_decision
    ON approvals (request_id) WHERE decision IN ('approved','rejected');

CREATE TABLE audit_log (
    id          BIGSERIAL PRIMARY KEY,
    request_id  BIGINT REFERENCES purchase_requests(id),   -- NULL for events before a request exists
    event       TEXT        NOT NULL,
    actor_type  TEXT        NOT NULL CHECK (actor_type IN ('employee','approver','system','llm')),
    actor_id    BIGINT,
    details     JSONB       NOT NULL DEFAULT '{}'::jsonb,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_audit_request ON audit_log (request_id, created_at);

-- ---------- Housekeeping ----------

CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_pr_updated_at
    BEFORE UPDATE ON purchase_requests
    FOR EACH ROW EXECUTE FUNCTION set_updated_at();

COMMIT;
