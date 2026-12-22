-- Cached repository README markdown so the Overview tab opens instantly.
CREATE TABLE repo_readme (
    account_id INTEGER NOT NULL,
    repo_id    TEXT NOT NULL,
    name       TEXT NOT NULL,
    content    TEXT NOT NULL,
    html_url   TEXT,
    fetched_at TEXT NOT NULL,
    PRIMARY KEY (account_id, repo_id),
    FOREIGN KEY (account_id, repo_id) REFERENCES repo(account_id, node_id) ON DELETE CASCADE
);
