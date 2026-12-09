-- open77_civjobs Phase 0 Schema (SQLite / MySQL / MariaDB compatible)

CREATE TABLE IF NOT EXISTS civjobs_profiles (
    character_key       VARCHAR(128) PRIMARY KEY,
    standalone_cash     BIGINT NOT NULL DEFAULT 0,
    standalone_bank     BIGINT NOT NULL DEFAULT 0,
    total_shifts        INT NOT NULL DEFAULT 0,
    total_earned        BIGINT NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_job_reputation (
    character_key       VARCHAR(128) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    completed_jobs      INT NOT NULL DEFAULT 0,
    cancelled_jobs      INT NOT NULL DEFAULT 0,
    rating_sum          INT NOT NULL DEFAULT 0,
    rating_count        INT NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (character_key, job_id)
);

CREATE TABLE IF NOT EXISTS civjobs_shifts (
    shift_id            VARCHAR(64) PRIMARY KEY,
    character_key       VARCHAR(128) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    work_epoch          INT NOT NULL,
    clock_in_at         TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    clock_out_at        TIMESTAMP NULL,
    paycheck_earned     BIGINT NOT NULL DEFAULT 0,
    task_earned         BIGINT NOT NULL DEFAULT 0,
    tips_earned         BIGINT NOT NULL DEFAULT 0,
    status              VARCHAR(16) NOT NULL DEFAULT 'active'
);

CREATE INDEX IF NOT EXISTS idx_civjobs_shifts_char ON civjobs_shifts (character_key, status);

CREATE TABLE IF NOT EXISTS civjobs_stalls (
    stall_id            VARCHAR(64) PRIMARY KEY,
    owner_key           VARCHAR(128) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    mode                VARCHAR(16) NOT NULL,
    zone_id             VARCHAR(64) NULL,
    shop_name           VARCHAR(64) NOT NULL,
    pos_x               DOUBLE NOT NULL DEFAULT 0,
    pos_y               DOUBLE NOT NULL DEFAULT 0,
    pos_z               DOUBLE NOT NULL DEFAULT 0,
    yaw                 DOUBLE NOT NULL DEFAULT 0,
    is_deployed         TINYINT(1) NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_civjobs_stalls_owner ON civjobs_stalls (owner_key, job_id);

CREATE TABLE IF NOT EXISTS civjobs_stall_inventory (
    stall_id            VARCHAR(64) NOT NULL,
    item_type           VARCHAR(16) NOT NULL,
    item_record         VARCHAR(128) NOT NULL,
    quantity            INT NOT NULL DEFAULT 0,
    retail_price        BIGINT NOT NULL DEFAULT 0,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (stall_id, item_type, item_record)
);

CREATE TABLE IF NOT EXISTS civjobs_supply_orders (
    order_id            VARCHAR(64) PRIMARY KEY,
    stall_id            VARCHAR(64) NOT NULL,
    merchant_key        VARCHAR(128) NOT NULL,
    category            VARCHAR(16) NOT NULL,
    items_json          TEXT NOT NULL,
    wholesale_cost      BIGINT NOT NULL,
    delivery_fee        BIGINT NOT NULL,
    status              VARCHAR(24) NOT NULL,
    depot_id            VARCHAR(64) NULL,
    retriever_key       VARCHAR(128) NULL,
    courier_key         VARCHAR(128) NULL,
    drop_pos_json       TEXT NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_civjobs_supply_status ON civjobs_supply_orders (status, merchant_key);

CREATE TABLE IF NOT EXISTS civjobs_transactions (
    op_id               VARCHAR(64) PRIMARY KEY,
    kind                VARCHAR(32) NOT NULL,
    job_id              VARCHAR(32) NOT NULL,
    actor_key           VARCHAR(128) NOT NULL,
    counterparty_key    VARCHAR(128) NULL,
    amount              BIGINT NOT NULL,
    tip_amount          BIGINT NOT NULL DEFAULT 0,
    society_cut         BIGINT NOT NULL DEFAULT 0,
    payload_json        TEXT NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_wardrobe_purchases (
    purchase_id         VARCHAR(64) PRIMARY KEY,
    character_key       VARCHAR(128) NOT NULL,
    stylist_key         VARCHAR(128) NULL,
    slot_name           VARCHAR(32) NOT NULL,
    item_record         VARCHAR(128) NOT NULL,
    price_paid          BIGINT NOT NULL,
    purchased_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS civjobs_ratings (
    rating_id           VARCHAR(64) PRIMARY KEY,
    job_id              VARCHAR(32) NOT NULL,
    target_key          VARCHAR(128) NOT NULL,
    rater_key           VARCHAR(128) NOT NULL,
    score               TINYINT NOT NULL,
    op_id               VARCHAR(64) NOT NULL UNIQUE,
    tag                 VARCHAR(32) NULL,
    created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);
