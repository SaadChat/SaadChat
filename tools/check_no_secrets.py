#!/usr/bin/env python3
"""
SaadChat: "no secrets in the app" check. Run it from the project folder BEFORE every release build:

    python3 tools/check_no_secrets.py

It FAILS (exit code 1) if it finds something that must only live on the server (Supabase secrets):
  - a Firebase service-account private key  ("-----BEGIN PRIVATE KEY-----" or "type": "service_account")
  - a Supabase SERVICE-ROLE key (a JWT whose role is service_role)
  - an Agora App Certificate (32 hex characters next to the word "certificate")
  - an email-provider API key (re_xxxxxxxx...)
  - a password / secret / private key assigned a long literal value
It never prints a secret, only the file name, the line number and the kind.

Allowed inside the app, because they are public by design: the Supabase ANON key, the Agora App ID,
the Google web client ID and the values of google-services.json.
"""
import base64, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP_DIRS = {".git", ".dart_tool", "build", "node_modules", ".gradle", "supabase", "token_server", "functions", "tools"}
TEXT_EXT = {".dart", ".kt", ".kts", ".java", ".xml", ".gradle", ".properties", ".yaml", ".yml", ".json",
            ".txt", ".md", ".pro", ".toml", ".env", ".plist"}
problems = []


def add(path, number, what):
    problems.append(f"{os.path.relpath(path, ROOT)}:{number}: {what}")


def jwt_role(token):
    try:
        payload = token.split(".")[1]
        payload += "=" * (-len(payload) % 4)
        return json.loads(base64.urlsafe_b64decode(payload)).get("role")
    except Exception:
        return None


for folder, dirs, files in os.walk(ROOT):
    dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
    for name in files:
        if name == "pubspec.lock" or os.path.splitext(name)[1].lower() not in TEXT_EXT:
            continue
        path = os.path.join(folder, name)
        try:
            text = open(path, encoding="utf-8", errors="ignore").read()
        except OSError:
            continue
        for number, line in enumerate(text.splitlines(), 1):
            if "BEGIN PRIVATE KEY" in line or "BEGIN RSA PRIVATE KEY" in line:
                add(path, number, "a private key")
            if re.search(r'"type"\s*:\s*"service_account"', line):
                add(path, number, "a service-account file")
            for token in re.findall(r"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}", line):
                if jwt_role(token) == "service_role":
                    add(path, number, "a Supabase SERVICE-ROLE key (must stay on the server)")
            if re.search(r"\bre_[A-Za-z0-9]{20,}\b", line):
                add(path, number, "an email-provider API key")
            if re.search(r"certificate", line, re.I) and re.search(r"['\"][0-9a-fA-F]{32}['\"]", line):
                add(path, number, "an Agora App Certificate")
            m = re.search(r"(password|passwd|secret|private_?key)\w*\s*[:=]\s*['\"]([^'\"\s]{12,})['\"]", line, re.I)
            if m and "PASTE_" not in m.group(2):
                add(path, number, f"a value named '{m.group(1)}'")

if problems:
    print("FOUND SECRETS IN THE APP. Remove them and keep them on the server (Supabase secrets):\n")
    print("\n".join(problems))
    sys.exit(1)
print("OK: no private keys, service-role keys, Agora certificate or email keys found in the app.")
