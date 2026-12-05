#!/usr/bin/env python3
"""One-shot: apply migrate_kinds_v2.sql using DATABASE_URL from env.local."""

from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parent
ENV_FILE = ROOT / "env.local"
SQL_FILE = ROOT / "migrate_kinds_v2.sql"


def load_env(path: Path) -> dict[str, str]:
    data: dict[str, str] = {}
    if not path.exists():
        return data
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        data[k.strip()] = v.strip().strip('"').strip("'")
    return data


def main() -> None:
    env = load_env(ENV_FILE)
    dsn = env.get("DATABASE_URL", "").strip()
    if not dsn:
        raise SystemExit("missing DATABASE_URL in env.local")

    try:
        import psycopg2
    except ImportError:
        import subprocess
        import sys

        subprocess.check_call(
            [sys.executable, "-m", "pip", "install", "psycopg2-binary", "-q"]
        )
        import psycopg2

    sql = SQL_FILE.read_text(encoding="utf-8")
    conn = psycopg2.connect(dsn)
    conn.autocommit = True
    try:
        with conn.cursor() as cur:
            cur.execute("select kind, count(*) from notes group by kind order by 1")
            print("BEFORE", cur.fetchall())
            cur.execute(sql)
            cur.execute("select kind, count(*) from notes group by kind order by 1")
            print("AFTER", cur.fetchall())
    finally:
        conn.close()
    print("OK migrate_kinds_v2")


if __name__ == "__main__":
    main()
