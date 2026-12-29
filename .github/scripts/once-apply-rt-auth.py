import json, os, subprocess, sys, time, urllib.request, urllib.error
from pathlib import Path

URL = "https://api.supabase.com/v1/projects/wjqhhnjlgoigoagsnsen/config/auth"
RT = "https://mpflemedia-ux.github.io/rt-connect/**"
FIELDS = [
 "uri_allow_list",
 "mailer_subjects_confirmation",
 "mailer_templates_confirmation_content",
 "mailer_subjects_recovery",
 "mailer_templates_recovery_content",
]
CHANGED = [
 "uri_allow_list",
 "mailer_templates_confirmation_content",
 "mailer_templates_recovery_content",
]
BASE = Path("docs/rt-connect-auth")
BACKUP = BASE / "backup" / "auth-config-before-rt-connect.json"
TEMPLATES = {
 "confirmation": (BASE / "confirmation.html", "mailer_templates_confirmation_content"),
 "recovery": (BASE / "recovery-recommended.html", "mailer_templates_recovery_content"),
}
SUFFIX = "{{ end }}"

def req(method, payload=None):
    token = os.environ.get("SUPABASE_ACCESS_TOKEN", "")
    if not token:
        raise RuntimeError("SUPABASE_ACCESS_TOKEN is missing")
    data = None if payload is None else json.dumps(payload, ensure_ascii=False).encode("utf-8")
    r = urllib.request.Request(URL, data=data, method=method, headers={
        "Authorization": "Bearer " + token,
        "Content-Type": "application/json",
        "User-Agent": "mcore-one-time-auth-workflow",
    })
    try:
        with urllib.request.urlopen(r, timeout=30) as resp:
            body = resp.read()
            return json.loads(body.decode("utf-8")) if body else {}
    except urllib.error.HTTPError as e:
        raise RuntimeError(method + " auth config failed with HTTP " + str(e.code)) from None
    except Exception:
        raise RuntimeError(method + " auth config request failed") from None

def get():
    c = req("GET")
    return {k: c.get(k) for k in FIELDS}

def git(*args, check=True):
    p = subprocess.run(["git", *args], text=True, capture_output=True)
    if check and p.returncode:
        raise RuntimeError("git " + args[0] + " failed")
    return p

def commit_push(paths, message):
    git("add", "--", *[str(p) for p in paths])
    if git("diff", "--cached", "--quiet", check=False).returncode == 0:
        return
    git("commit", "-m", message)
    for attempt in range(4):
        if git("push", "origin", "HEAD:main", check=False).returncode == 0:
            return
        time.sleep(2 + attempt * 2)
        git("pull", "--rebase", "origin", "main")
    raise RuntimeError("could not push commit")

def read(p):
    return p.read_bytes().decode("utf-8")

def write(p, s):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(s.encode("utf-8"))

def branch(s):
    marker = "\n{{ else }}"
    if s.count(marker) != 1 or not s.endswith(SUFFIX):
        raise RuntimeError("unexpected template structure")
    return s[s.index(marker) + len(marker):-len(SUFFIX)]

def render_check(backup, templates):
    data = {}
    for k, (_, field) in TEMPLATES.items():
        data[k + "_old"] = backup[field]
        data[k + "_new"] = templates[k]
    p = subprocess.run(["go", "run", ".github/scripts/once-apply-rt-auth-render.go"],
                       input=json.dumps(data), text=True, capture_output=True)
    for line in p.stdout.splitlines():
        print("render:", line)
    if p.returncode:
        raise RuntimeError("Go template render check failed")

def main():
    token = os.environ.get("SUPABASE_ACCESS_TOKEN", "")
    if not token:
        raise RuntimeError("SUPABASE_ACCESS_TOKEN is missing")
    git("config", "user.name", "github-actions[bot]")
    git("config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com")

    if BACKUP.exists():
        raise RuntimeError("backup already exists; refusing to overwrite it")

    backup = get()
    for k, (_, field) in TEMPLATES.items():
        if not isinstance(backup[field], str) or not backup[field]:
            raise RuntimeError("live " + field + " is empty or missing; no change applied")

    backup_text = json.dumps(backup, ensure_ascii=False, indent=2) + "\n"
    if token in backup_text:
        raise RuntimeError("unexpected secret in backup; nothing saved")
    write(BACKUP, backup_text)

    templates = {}
    rebuilt = []
    marker = "\n{{ else }}"
    for k, (path, field) in TEMPLATES.items():
        draft = read(path)
        live = backup[field]
        if draft.count(marker) != 1:
            raise RuntimeError("unexpected draft structure: " + k)
        rt_part, rest = draft[:draft.index(marker)], draft[draft.index(marker):]
        if rest[len(marker):] in ("\n" + live + "\n{{ end }}\n", live + SUFFIX):
            print(k + ": draft else-branch contains the exact live template")
        else:
            print(k + ": draft differs from live template; rebuilding from live template")
        # Adjacent delimiters ensure M-Core receives no added whitespace.
        new = rt_part + marker + live + SUFFIX
        if branch(new).encode("utf-8") != live.encode("utf-8"):
            raise RuntimeError(k + ": rebuilt branch mismatch")
        if new != draft:
            write(path, new)
            rebuilt.append(path)
        templates[k] = new

    render_check(backup, templates)
    commit_push([BACKUP] + rebuilt, "docs(auth): back up auth templates before RT Connect change")
    print("Backup committed:", BACKUP)

    current_list = backup["uri_allow_list"] or ""
    items = current_list.split(",") if current_list else []
    if RT in [x.strip() for x in items]:
        new_list = current_list
    elif not current_list:
        new_list = RT
    else:
        new_list = current_list + ("" if current_list.endswith(",") else ",") + RT

    desired = {"uri_allow_list": new_list}
    for k, (_, field) in TEMPLATES.items():
        desired[field] = templates[k]

    print("allow-list before:", current_list)
    if get() != backup:
        raise RuntimeError("auth config changed after backup; no change applied")

    try:
        req("PATCH", {k: desired[k] for k in CHANGED})
        after = get()
        for k in CHANGED:
            if after[k] != desired[k]:
                raise RuntimeError("verification failed for " + k)
        for k in FIELDS:
            if k not in CHANGED and after[k] != backup[k]:
                raise RuntimeError("unexpected change for " + k)
        applied = {}
        for k, (_, field) in TEMPLATES.items():
            if branch(after[field]).encode("utf-8") != backup[field].encode("utf-8"):
                raise RuntimeError("live else-branch mismatch for " + k)
            applied[k] = after[field]
        render_check(backup, applied)
    except Exception as e:
        print("Change failed:", str(e) if isinstance(e, RuntimeError) else type(e).__name__)
        restored = False
        for attempt in range(3):
            try:
                req("PATCH", {k: backup[k] for k in CHANGED})
                if get() == backup:
                    restored = True
                    break
            except Exception:
                pass
            time.sleep(2)
        print("RESTORE: restored from backup" if restored else "RESTORE FAILED: manual restore required")
        raise RuntimeError("auth change failed") from None

    print("allow-list after:", after["uri_allow_list"])
    print("Verified: all three changes landed; subjects unchanged; M-Core branches byte-identical to backup.")

if __name__ == "__main__":
    try:
        main()
    except Exception as e:
        print("ERROR:", str(e) if isinstance(e, RuntimeError) else type(e).__name__)
        sys.exit(1)
