-- TravEx-clone dummy schema (Postgres)

CREATE TABLE IF NOT EXISTS employees (
    employee_id    TEXT PRIMARY KEY,        -- AD sAMAccountName, e.g. "dhilip.s"
    full_name      TEXT NOT NULL,
    email          TEXT NOT NULL UNIQUE,
    designation    TEXT,
    department     TEXT,
    manager_id     TEXT REFERENCES employees(employee_id),
    region         TEXT DEFAULT 'South',
    is_active      BOOLEAN DEFAULT TRUE,
    photo          BYTEA,
    phone          TEXT,
    -- Program/Function/Practice Group are AD-sourced per employee (company/
    -- division/physicalDeliveryOfficeName respectively — see ldap_client.py),
    -- not fixed org-wide defaults. NULL until that employee has logged in once.
    program        TEXT,
    function       TEXT,
    practice_group TEXT,
    chat_session_id UUID,             -- unused now that chat_agent.py uses AnthropicClient (API key) instead of
                                       -- ClaudeAgent (Claude Code SDK) — kept for schema compatibility, superseded
                                       -- by model_history below
    model_history   JSONB DEFAULT '[]'::jsonb  -- full raw conversation the model sees (role+content pairs), since
                                       -- the raw Anthropic API is stateless and has no server-side session memory
                                       -- like Claude Code CLI's own on-disk session store did — see chat_agent.py
);
ALTER TABLE employees ADD COLUMN IF NOT EXISTS phone TEXT;
ALTER TABLE employees ADD COLUMN IF NOT EXISTS program TEXT;
ALTER TABLE employees ALTER COLUMN function DROP DEFAULT;
ALTER TABLE employees ALTER COLUMN practice_group DROP DEFAULT;
ALTER TABLE employees ADD COLUMN IF NOT EXISTS function TEXT;
ALTER TABLE employees ADD COLUMN IF NOT EXISTS practice_group TEXT;
ALTER TABLE employees ADD COLUMN IF NOT EXISTS chat_session_id UUID;
ALTER TABLE employees ADD COLUMN IF NOT EXISTS model_history JSONB DEFAULT '[]'::jsonb;
-- Set when a bill file is uploaded through chat, consumed (attached + cleared)
-- the next time create_expense actually creates a row — see chat_agent.py.
ALTER TABLE employees ADD COLUMN IF NOT EXISTS pending_bill_path TEXT;
ALTER TABLE employees ADD COLUMN IF NOT EXISTS pending_bill_name TEXT;
-- One-shot: True only for the single ask_stream turn immediately after a
-- bill upload, then always cleared regardless of outcome — bounds the
-- create_expense verification safety net (chat_agent.py's expects_creation)
-- to that one turn so a bill left unattached (e.g. user abandons the flow)
-- can't keep flagging every unrelated future message forever.
ALTER TABLE employees ADD COLUMN IF NOT EXISTS pending_bill_awaiting_confirm BOOLEAN DEFAULT FALSE;
-- Real bug found live: pending_bill_awaiting_confirm's one-shot consumption
-- meant a SECOND "yes" retry (after the safety net already caught and
-- reported one failed attempt) had zero protection — the flag was already
-- spent, so the model was free to fabricate a fake expense number on the
-- retry with nothing to catch it (confirmed: EXP-2018 claimed, never
-- created). Fixed with a bounded one-time re-arm: when the honest-failure
-- message fires, this flag tracks whether that re-arm has already been
-- used once, capping the safety net at "one retry gets checked too" rather
-- than either 0 (original one-shot bug) or infinite (the earlier
-- persistent-flag bug this one-shot design was built to fix).
ALTER TABLE employees ADD COLUMN IF NOT EXISTS pending_bill_retry_used BOOLEAN DEFAULT FALSE;

-- Itinerary segments staged one at a time as the user confirms each one in
-- chat (see stage_itinerary_segment in chat_agent.py), so create_trip_request
-- reads already-saved segments from here instead of relying on the model to
-- correctly reproduce the full JSON from conversation memory in one big final
-- tool call — that was found to silently drop segments in practice.
ALTER TABLE employees ADD COLUMN IF NOT EXISTS pending_trip_itinerary JSONB;

-- PII masking (pii_mask.py) — accumulated across the whole ongoing
-- conversation, not per-turn only. pii_token_index tracks the running
-- per-entity-type counter (e.g. {"LOCATION": 5}) so a later turn's
-- mask() call never reissues an already-used token; pii_mapping
-- accumulates every token->real-value pair minted so far, so a later
-- turn's reply (which may echo a token minted several turns earlier,
-- e.g. confirming a staged itinerary) can still be unmasked correctly.
-- Both reset alongside model_history on logout (see main.py).
ALTER TABLE employees ADD COLUMN IF NOT EXISTS pii_token_index JSONB DEFAULT '{}'::jsonb;
ALTER TABLE employees ADD COLUMN IF NOT EXISTS pii_mapping JSONB DEFAULT '{}'::jsonb;

-- Visible chat transcript, separate from Claude Code's own session memory
-- (chat_session_id above) — only used so the UI bubble can redraw prior
-- messages after a page refresh.
CREATE TABLE IF NOT EXISTS chat_messages (
    id          SERIAL PRIMARY KEY,
    employee_id TEXT NOT NULL REFERENCES employees(employee_id),
    role        TEXT NOT NULL CHECK (role IN ('user','assistant')),
    content     TEXT NOT NULL,
    created_at  TIMESTAMP DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_chat_messages_emp ON chat_messages(employee_id, created_at);

-- Session boundary is back to being a real wipe on logout (manual or the
-- 5-minute idle auto-logout — same /api/logout call either way) — but the
-- conversation itself is never actually lost: every row gets copied here
-- first, so nothing is thrown away, it's just not shown in the live widget
-- on the next login.
CREATE TABLE IF NOT EXISTS chat_messages_archive (
    id           SERIAL PRIMARY KEY,
    employee_id  TEXT NOT NULL REFERENCES employees(employee_id),
    role         TEXT NOT NULL,
    content      TEXT NOT NULL,
    created_at   TIMESTAMP NOT NULL,
    archived_at  TIMESTAMP DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_chat_messages_archive_emp ON chat_messages_archive(employee_id, archived_at);

-- Master department/program list for the New Trip form's "Program" dropdown
-- (admin-maintained code+name pairs, e.g. "99901 - PSG") — NOT a per-row
-- approver mapping: the same department code maps to different individual
-- managers in the real org data, so Approver stays on the employee's own
-- AD manager-chain-to-Director (db.find_director), not a department lookup.
CREATE TABLE IF NOT EXISTS programs (
    code TEXT PRIMARY KEY,
    name TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS projects (
    id            SERIAL PRIMARY KEY,
    program_code  TEXT NOT NULL REFERENCES programs(code),
    name          TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sub_projects (
    id          SERIAL PRIMARY KEY,
    project_id  INTEGER NOT NULL REFERENCES projects(id),
    name        TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS trips (
    id              SERIAL PRIMARY KEY,
    trip_number     TEXT NOT NULL UNIQUE,     -- e.g. T102868
    trip_name       TEXT NOT NULL,
    employee_id     TEXT NOT NULL REFERENCES employees(employee_id),
    traveller_name  TEXT NOT NULL,
    arrival_city    TEXT,
    departure_date  DATE,
    request_date    DATE DEFAULT CURRENT_DATE,
    status          TEXT NOT NULL DEFAULT 'ONGOING'
                    CHECK (status IN ('ONGOING','COMPLETED','CANCELLED','RESCHEDULED','DRAFT','AWAITING_BUDGET','AWAITING_APPROVAL')),
    region          TEXT,
    -- New Trip form fields (all optional except what the form itself requires client-side)
    purpose         TEXT,
    program         TEXT,
    duration        TEXT,
    project         TEXT,
    sub_project     TEXT,
    notes           TEXT,
    practice_group  TEXT,
    function        TEXT,
    approver_id     TEXT REFERENCES employees(employee_id),
    approver_name   TEXT,
    additional_approvers TEXT,
    itinerary       JSONB,                    -- traveller + flight/hotel/cab/bus/train/visa/attachment segments
    created_at      TIMESTAMP DEFAULT now()
);
ALTER TABLE trips ADD COLUMN IF NOT EXISTS purpose TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS program TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS duration TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS project TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS sub_project TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS notes TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS practice_group TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS function TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS approver_id TEXT REFERENCES employees(employee_id);
ALTER TABLE trips ADD COLUMN IF NOT EXISTS approver_name TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS additional_approvers TEXT;
ALTER TABLE trips ADD COLUMN IF NOT EXISTS itinerary JSONB;
ALTER TABLE trips DROP CONSTRAINT IF EXISTS trips_status_check;
ALTER TABLE trips ADD CONSTRAINT trips_status_check
    CHECK (status IN ('ONGOING','COMPLETED','CANCELLED','RESCHEDULED','DRAFT','AWAITING_BUDGET','AWAITING_APPROVAL'));

CREATE TABLE IF NOT EXISTS trip_approvals (
    id          SERIAL PRIMARY KEY,
    trip_id     INTEGER NOT NULL REFERENCES trips(id),
    kind        TEXT NOT NULL
                CHECK (kind IN ('TRIP_REQUEST','FLIGHT','HOTEL','PER_DIEM','RESCHEDULE','EXPENSE')),
    status      TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
    requested_by TEXT NOT NULL REFERENCES employees(employee_id),
    decided_by  TEXT REFERENCES employees(employee_id),
    decided_at  TIMESTAMP,
    created_at  TIMESTAMP DEFAULT now()
);

CREATE TABLE IF NOT EXISTS expenses (
    id           SERIAL PRIMARY KEY,
    expense_no   TEXT NOT NULL UNIQUE,        -- e.g. EXP-1001
    employee_id  TEXT NOT NULL REFERENCES employees(employee_id),
    trip_id      INTEGER REFERENCES trips(id),
    expense_date DATE NOT NULL DEFAULT CURRENT_DATE,
    pl_category  TEXT,
    category     TEXT,
    currency     TEXT DEFAULT 'INR',
    amount       NUMERIC(12,2) NOT NULL DEFAULT 0,
    status       TEXT NOT NULL DEFAULT 'UNTAGGED'
                CHECK (status IN ('UNTAGGED','MY_REPORT','PENDING_APPROVAL','AWAITING_BUDGET','APPROVED')),
    program        TEXT,
    practice_group TEXT,
    function       TEXT,
    project        TEXT,
    sub_project    TEXT,
    region         TEXT,
    country        TEXT,
    description    TEXT,
    bill_number    TEXT,
    merchant       TEXT,
    client         TEXT,
    no_of_persons  INTEGER,
    payment_method TEXT,
    bill_file_name TEXT,
    bill_file_path TEXT,               -- actual stored path under backend/uploads/, real file (not just name)
    created_at   TIMESTAMP DEFAULT now()
);
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS program TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS practice_group TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS function TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS project TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS sub_project TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS region TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS country TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS description TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS bill_number TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS merchant TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS client TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS no_of_persons INTEGER;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS payment_method TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS bill_file_name TEXT;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS bill_file_path TEXT;

-- Sentiment Agent: one row per chat turn where the assistant read the
-- employee's tone, piggybacked on that same turn's LLM call (chat_agent.py's
-- log_sentiment tool) — never a separate API call. Feeds the Reports
-- page's sentiment-trend view; never blocks or gates the actual
-- trip/expense-filing/approval tools. Same shape as talentx-clone's.
CREATE TABLE IF NOT EXISTS sentiment_log (
    id          SERIAL PRIMARY KEY,
    employee_id TEXT NOT NULL REFERENCES employees(employee_id),
    sentiment   TEXT NOT NULL CHECK (sentiment IN ('positive','neutral','negative')),
    urgency     TEXT NOT NULL DEFAULT 'normal' CHECK (urgency IN ('normal','high')),
    note        TEXT,          -- short context only, never the full raw message
    created_at  TIMESTAMP DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_sentiment_log_emp ON sentiment_log(employee_id, created_at);

CREATE TABLE IF NOT EXISTS perdiem (
    id             SERIAL PRIMARY KEY,
    trip_id        INTEGER NOT NULL REFERENCES trips(id),
    perdiem_number TEXT NOT NULL UNIQUE,      -- e.g. PD2454
    city           TEXT NOT NULL,
    travel_from    DATE NOT NULL,
    travel_to      DATE NOT NULL,
    amount         NUMERIC(12,2) NOT NULL,
    currency       TEXT DEFAULT 'INR',
    approved_date  DATE,
    payment_mode   TEXT,                       -- NULL until submitted
    created_at     TIMESTAMP DEFAULT now()
);
