from pathlib import Path
import os
import shutil
import sys

url = os.environ.get("SUPABASE_URL", "").strip()
key = os.environ.get("SUPABASE_ANON_KEY", "").strip()

if not url.startswith("https://") or not key:
    print("SUPABASE_URL et SUPABASE_ANON_KEY sont requis.", file=sys.stderr)
    sys.exit(1)

dist = Path("dist")
dist.mkdir(exist_ok=True)

for name in ("index.html", "collect.html"):
    source_path = Path(name)
    source = source_path.read_text(encoding="utf-8")
    if "__SUPABASE_URL__" not in source or "__SUPABASE_ANON_KEY__" not in source:
        print(f"Les emplacements de configuration Supabase sont introuvables dans {name}.", file=sys.stderr)
        sys.exit(1)
    source = source.replace("__SUPABASE_URL__", url).replace("__SUPABASE_ANON_KEY__", key)
    (dist / name).write_text(source, encoding="utf-8")

assets = Path("assets")
if assets.exists():
    shutil.copytree(assets, dist / "assets", dirs_exist_ok=True)
