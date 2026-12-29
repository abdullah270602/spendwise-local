CREATE TABLE accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        currency TEXT NOT NULL,
        source_package TEXT UNIQUE,
        archived INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      , institution_name TEXT, account_suffix TEXT, opening_balance_minor INTEGER NOT NULL DEFAULT 0, updated_at INTEGER);
CREATE TABLE raw_observations (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        external_id TEXT NOT NULL,
        source_package TEXT,
        account_id TEXT REFERENCES accounts(id),
        observed_at INTEGER NOT NULL,
        title TEXT,
        body TEXT NOT NULL,
        parse_status TEXT NOT NULL,
        parse_error TEXT, source_id TEXT REFERENCES sources(id), content_hash TEXT, import_batch_id TEXT REFERENCES import_batches(id), import_row_number INTEGER, payload_json TEXT NOT NULL DEFAULT '{}',
        UNIQUE(kind, external_id)
      );
CREATE TABLE event_candidates (
        id TEXT PRIMARY KEY,
        observation_id TEXT NOT NULL UNIQUE REFERENCES raw_observations(id) ON DELETE CASCADE,
        account_id TEXT NOT NULL REFERENCES accounts(id),
        direction TEXT NOT NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        currency TEXT NOT NULL,
        occurred_at INTEGER NOT NULL,
        counterparty TEXT,
        reference TEXT,
        description TEXT,
        confidence REAL NOT NULL
      , candidate_type TEXT NOT NULL DEFAULT 'unknown', parser_id TEXT NOT NULL DEFAULT 'legacy', parser_version INTEGER NOT NULL DEFAULT 1, reasons_json TEXT NOT NULL DEFAULT '[]');
CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        currency TEXT NOT NULL,
        occurred_at INTEGER NOT NULL,
        account_id TEXT REFERENCES accounts(id),
        from_account_id TEXT REFERENCES accounts(id),
        to_account_id TEXT REFERENCES accounts(id),
        description TEXT,
        needs_review INTEGER NOT NULL,
        locked INTEGER NOT NULL,
        origin TEXT NOT NULL,
        category TEXT,
        deleted_at INTEGER
      , category_id TEXT REFERENCES categories(id), confidence INTEGER NOT NULL DEFAULT 100, reconcile_state TEXT NOT NULL DEFAULT 'confirmed', match_reasons_json TEXT NOT NULL DEFAULT '[]', updated_at INTEGER, category_rule_id TEXT, note TEXT, other_amount_minor INTEGER, other_currency TEXT, debt_id TEXT REFERENCES debts(id) ON DELETE SET NULL);
CREATE TABLE deleted_transactions (
        id TEXT PRIMARY KEY,
        fingerprint TEXT,
        deleted_at INTEGER NOT NULL
      );
CREATE TABLE transaction_evidence (
        transaction_id TEXT NOT NULL REFERENCES transactions(id) ON DELETE CASCADE,
        observation_id TEXT NOT NULL UNIQUE REFERENCES raw_observations(id),
        PRIMARY KEY(transaction_id, observation_id)
      );
CREATE TABLE debts (
        id TEXT PRIMARY KEY,
        direction TEXT NOT NULL CHECK(direction IN ('lent','borrowed')),
        counterparty TEXT NOT NULL,
        principal_minor INTEGER NOT NULL CHECK(principal_minor > 0),
        currency TEXT NOT NULL,
        opened_at INTEGER NOT NULL,
        opening_transaction_id TEXT REFERENCES transactions(id) ON DELETE SET NULL,
        note TEXT,
        closed_at INTEGER
      , held INTEGER NOT NULL DEFAULT 0);
CREATE TABLE debt_settlements (
        id TEXT PRIMARY KEY,
        debt_id TEXT NOT NULL REFERENCES debts(id) ON DELETE CASCADE,
        transaction_id TEXT REFERENCES transactions(id) ON DELETE SET NULL,
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        settled_at INTEGER NOT NULL
      );
CREATE TABLE app_settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
CREATE INDEX raw_status_idx ON raw_observations(parse_status, observed_at);
CREATE INDEX candidate_match_idx ON event_candidates(currency, amount_minor, occurred_at);
CREATE INDEX transaction_date_idx ON transactions(occurred_at DESC);
CREATE TABLE sources (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL CHECK(kind IN ('androidApp','smsSender','csv','manual')),
        display_name TEXT NOT NULL,
        package_name TEXT,
        sender_pattern TEXT,
        institution_name TEXT,
        icon_png BLOB,
        enabled INTEGER NOT NULL DEFAULT 1,
        last_event_at INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(package_name, sender_pattern)
      );
CREATE TABLE account_sources (
        account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
        source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
        parser_definition_id TEXT,
        priority INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        PRIMARY KEY(account_id, source_id)
      );
CREATE TABLE raw_notification_snapshots (
        id TEXT PRIMARY KEY,
        raw_observation_id TEXT NOT NULL UNIQUE REFERENCES raw_observations(id) ON DELETE CASCADE,
        notification_key TEXT NOT NULL,
        snapshot_sequence INTEGER NOT NULL,
        content_hash TEXT NOT NULL,
        posted_at INTEGER NOT NULL,
        captured_at INTEGER NOT NULL,
        payload_json TEXT NOT NULL,
        UNIQUE(notification_key, content_hash)
      );
CREATE TABLE financial_evidence (
        id TEXT PRIMARY KEY,
        raw_observation_id TEXT NOT NULL REFERENCES raw_observations(id) ON DELETE CASCADE,
        source_id TEXT REFERENCES sources(id),
        account_id TEXT REFERENCES accounts(id),
        amount_minor INTEGER NOT NULL CHECK(amount_minor > 0),
        currency TEXT NOT NULL,
        direction TEXT NOT NULL CHECK(direction IN ('debit','credit')),
        transaction_type TEXT NOT NULL,
        occurred_at INTEGER NOT NULL,
        counterparty TEXT,
        reference_id TEXT,
        description TEXT,
        parser_id TEXT NOT NULL,
        parser_version INTEGER NOT NULL,
        confidence INTEGER NOT NULL CHECK(confidence BETWEEN 0 AND 100),
        reason_codes_json TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        UNIQUE(raw_observation_id, parser_id, parser_version)
      );
CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL UNIQUE,
        icon_key TEXT NOT NULL,
        color_value INTEGER NOT NULL,
        kind TEXT NOT NULL CHECK(kind IN ('expense','income','both')),
        is_system INTEGER NOT NULL DEFAULT 0
      );
CREATE TABLE category_rules (
        id TEXT PRIMARY KEY,
        normalized_match TEXT NOT NULL UNIQUE,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
        source TEXT NOT NULL CHECK(source IN ('user','system')),
        priority INTEGER NOT NULL DEFAULT 100,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
CREATE TABLE category_confirmations (
        normalized_match TEXT NOT NULL,
        category_id TEXT NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
        seen INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY(normalized_match, category_id)
      );
CREATE TABLE parser_definitions (
        id TEXT PRIMARY KEY,
        version INTEGER NOT NULL,
        name TEXT NOT NULL,
        country TEXT,
        institution TEXT,
        source_match_json TEXT NOT NULL,
        rules_json TEXT NOT NULL,
        is_builtin INTEGER NOT NULL DEFAULT 0,
        enabled INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        UNIQUE(id, version)
      );
CREATE TABLE import_batches (
        id TEXT PRIMARY KEY,
        file_name TEXT NOT NULL,
        file_sha256 TEXT NOT NULL,
        account_id TEXT NOT NULL REFERENCES accounts(id),
        source_id TEXT REFERENCES sources(id),
        mapping_id TEXT,
        mapping_json TEXT NOT NULL,
        status TEXT NOT NULL,
        row_count INTEGER NOT NULL,
        imported_count INTEGER NOT NULL DEFAULT 0,
        error_count INTEGER NOT NULL DEFAULT 0,
        duplicate_count INTEGER NOT NULL DEFAULT 0,
        started_at INTEGER NOT NULL,
        completed_at INTEGER,
        UNIQUE(file_sha256, account_id)
      );
CREATE TABLE import_rows (
        id TEXT PRIMARY KEY,
        batch_id TEXT NOT NULL REFERENCES import_batches(id) ON DELETE CASCADE,
        row_number INTEGER NOT NULL,
        raw_json TEXT NOT NULL,
        normalized_json TEXT,
        status TEXT NOT NULL,
        error_message TEXT,
        raw_observation_id TEXT REFERENCES raw_observations(id),
        UNIQUE(batch_id, row_number)
      );
CREATE TABLE csv_mappings (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        account_id TEXT REFERENCES accounts(id) ON DELETE CASCADE,
        header_fingerprint TEXT NOT NULL,
        delimiter TEXT NOT NULL,
        mapping_json TEXT NOT NULL,
        date_format TEXT NOT NULL,
        amount_sign_convention TEXT,
        last_used_at INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        UNIQUE(account_id, header_fingerprint)
      );
CREATE TABLE reconciliation_decisions (
        id TEXT PRIMARY KEY,
        decision_type TEXT NOT NULL,
        evidence_ids_json TEXT NOT NULL,
        transaction_id TEXT REFERENCES transactions(id),
        reason TEXT,
        created_at INTEGER NOT NULL
      );
CREATE TABLE demo_entities (
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        PRIMARY KEY(entity_type, entity_id)
      );
CREATE INDEX source_package_idx ON sources(package_name, enabled);
CREATE INDEX account_source_idx ON account_sources(source_id, account_id);
CREATE INDEX raw_snapshot_key_idx ON raw_notification_snapshots(notification_key, posted_at);
CREATE INDEX evidence_match_idx ON financial_evidence(currency, amount_minor, direction, occurred_at);
CREATE INDEX import_hash_idx ON import_batches(file_sha256, account_id);
CREATE INDEX category_rule_match_idx ON category_rules(priority DESC, normalized_match);
CREATE INDEX debt_open_idx ON debts(closed_at, opened_at DESC);
CREATE INDEX debt_settlement_idx ON debt_settlements(debt_id);
