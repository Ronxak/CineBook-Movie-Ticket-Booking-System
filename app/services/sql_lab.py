"""
SQL Lab: runs the project queries straight from DE/sql/03_queries.sql,
so the documentation, psql and the web app all use the very same SQL.
Queries that change data run inside BEGIN ... ROLLBACK.
"""
import re
import time
from functools import lru_cache
from pathlib import Path

import psycopg

from app.db import connection

QUERIES_FILE = Path(__file__).resolve().parents[2] / "DE" / "sql" / "03_queries.sql"
_RULE = re.compile(r"^-- =+$")
_HEADER = re.compile(r"^-- (Q\d\d)\. (.*)$")


def _strip_comments(sql):
    return re.sub(r"--[^\n]*", "", sql)


def load_queries():
    """Parse the file again whenever it changes (handy for editing a query live)."""
    return _parse(QUERIES_FILE.stat().st_mtime)


@lru_cache(maxsize=1)
def _parse(_mtime):
    lines = QUERIES_FILE.read_text(encoding="utf-8").splitlines()
    queries, i = [], 0
    while i < len(lines):
        match = _HEADER.match(lines[i])
        if not match:
            i += 1
            continue
        qid, title = match.group(1), match.group(2).strip()
        concepts, used_by, field = "", "", "title"
        i += 1
        while i < len(lines) and not _RULE.match(lines[i]):          # rest of the header
            text = lines[i][2:].strip()
            if text.startswith("Concepts:"):
                concepts, field = text[len("Concepts:"):].strip(), "concepts"
            elif text.startswith("Used by:"):
                used_by, field = text[len("Used by:"):].strip(), "used_by"
            elif field == "title":
                title += " " + text
            elif field == "concepts":
                concepts += " " + text
            i += 1
        i += 1                                                        # skip closing rule
        body = []
        while i < len(lines) and not (_RULE.match(lines[i]) and i + 1 < len(lines)
                                      and _HEADER.match(lines[i + 1])):
            body.append(lines[i])
            i += 1
        sql = "\n".join(body).strip()
        writes = bool(re.search(r"\b(INSERT|UPDATE|DELETE)\b", _strip_comments(sql), re.I))
        queries.append({"id": qid, "title": title, "concepts": concepts,
                        "used_by": used_by, "sql": sql, "writes": writes})
    return queries


def get_query(qid):
    return next((q for q in load_queries() if q["id"] == qid), None)


def run(q, explain=False):
    """Run one catalogue query. Data-changing queries (and EXPLAIN ANALYZE) are rolled back."""
    sql = q["sql"].rstrip().rstrip(";")
    if explain:
        sql = "EXPLAIN (ANALYZE, COSTS OFF) " + sql
    result = {"columns": [], "rows": [], "status": None, "error": None,
              "rolled_back": q["writes"] or explain, "ms": None}
    with connection() as conn:
        if result["rolled_back"]:
            conn.execute("BEGIN")
        start = time.perf_counter()
        try:
            cur = conn.execute(sql)
            result["ms"] = round((time.perf_counter() - start) * 1000, 2)
            result["status"] = cur.statusmessage
            if cur.description:
                result["columns"] = [col.name for col in cur.description]
                result["rows"] = [list(row.values()) for row in cur.fetchall()]
        except psycopg.Error as exc:
            result["error"] = str(exc).strip()
        finally:
            if result["rolled_back"]:
                conn.execute("ROLLBACK")
    return result
