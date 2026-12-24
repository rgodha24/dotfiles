"""Log internet traffic per app, and report on it.

traffic                 today, by app
traffic -d 7            last 7 days
traffic --by dir        by folder the app ran in (also: app, dest, day, hour)
traffic --app ssh       only apps whose name contains "ssh"
"""

import argparse
import json
import os
import signal
import sqlite3
import subprocess
import sys
import time
from collections import defaultdict
from datetime import datetime, timedelta
from ipaddress import ip_address

DB = os.environ.get("TRAFFIC_DB", "/var/lib/traffic/traffic.db")
KEEP_DAYS = 90
SAVE_EVERY = 60

SCHEMA = """
create table if not exists traffic (
  hour integer not null, app text not null, dir text not null, dest text not null,
  up integer not null, down integer not null,
  primary key (hour, app, dir, dest)
) without rowid
"""

UPSERT = """
insert into traffic values (?, ?, ?, ?, ?, ?)
on conflict do update set up = up + excluded.up, down = down + excluded.down
"""


def folder(pid):
    try:
        return os.readlink(f"/proc/{pid}/cwd")
    except OSError:
        return "?"  # already exited


def save(db, pending):
    with db:
        db.executemany(UPSERT, [(*key, *n) for key, n in pending.items()])
        db.execute("delete from traffic where hour < ?", (int(time.time()) - KEEP_DAYS * 86400,))
    pending.clear()


def record(command):
    db = sqlite3.connect(DB)
    db.execute(SCHEMA)
    probe = subprocess.Popen(command, stdout=subprocess.PIPE, text=True)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    pending = defaultdict(lambda: [0, 0])
    saved = time.monotonic()
    try:
        for line in probe.stdout:
            message = json.loads(line)
            hour = int(time.time()) // 3600 * 3600
            maps = message["data"] if message["type"] == "map" else {}
            for name, rows in maps.items():
                for key, count in rows.items():
                    pid, ip, app = key.split(",", 2)
                    dest = ip_address(int(ip).to_bytes(4, "little"))
                    # Tailscale still counts once, as tailscaled's own packets.
                    if not dest.is_global or dest.is_multicast:
                        continue
                    pending[hour, app, folder(pid), str(dest)][name == "@down"] += count
            if time.monotonic() - saved >= SAVE_EVERY:
                save(db, pending)
                saved = time.monotonic()
    finally:
        save(db, pending)
        probe.terminate()
    sys.exit(f"bpftrace stopped with code {probe.wait()}")


def size(n):
    for unit in ("B", "KB", "MB"):
        if n < 1000:
            return f"{n:.0f} {unit}"
        n /= 1000
    return f"{n:.2f} GB"


def report(argv):
    parser = argparse.ArgumentParser(prog="traffic", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("-d", "--days", type=int, default=1, help="days to cover, counting today")
    parser.add_argument("--by", choices=["app", "dir", "dest", "day", "hour"], default="app")
    parser.add_argument("--app", default="", help="only apps whose name contains this")
    parser.add_argument("-n", type=int, default=25, help="rows to show")
    args = parser.parse_args(argv)

    midnight = datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)
    since = int((midnight - timedelta(days=args.days - 1)).timestamp())
    group = {
        "day": "strftime('%Y-%m-%d', hour, 'unixepoch', 'localtime')",
        "hour": "strftime('%Y-%m-%d %H:00', hour, 'unixepoch', 'localtime')",
    }.get(args.by, args.by)
    order = "1" if args.by in ("day", "hour") else "sum(up + down) desc"
    try:
        db = sqlite3.connect(f"file:{DB}?mode=ro", uri=True)
        rows = db.execute(
            f"select {group}, sum(up), sum(down) from traffic where hour >= ? and instr(app, ?) group by 1 order by {order}",
            (since, args.app),
        ).fetchall()
    except sqlite3.OperationalError as error:
        sys.exit(f"traffic: can't read {DB}: {error}. Is traffic-log.service running?")

    print(f"{'up':>10} {'down':>10}  {args.by}")
    shown = rows[-args.n :] if args.by in ("day", "hour") else rows[: args.n]
    for name, up, down in shown:
        print(f"{size(up):>10} {size(down):>10}  {name}")
    print(f"{size(sum(r[1] for r in rows)):>10} {size(sum(r[2] for r in rows)):>10}  total")


if __name__ == "__main__":
    if sys.argv[1:2] == ["record"]:
        record(sys.argv[2:])
    else:
        report(sys.argv[1:])
