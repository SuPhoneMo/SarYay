#!/usr/bin/env python3
"""One-time setup for your own copy of SarYay.

Creates your private, git-ignored files:
  • Shared/Config.swift                (server URL, APP_TOKEN, App Group)
  • App/BurmeseAI.entitlements and KeyboardExtension/BurmeseAIKeyboard.entitlements
  • BurmeseAI.xcodeproj               (Xcode project with your Team ID and bundle id)

Run it from the project folder:
    python3 tools/setup.py
or without questions:
    python3 tools/setup.py --team ABCDE12345 --bundle com.yourname.saryay \
        --endpoint https://<ref>.supabase.co/functions/v1/su-write --token <APP_TOKEN>

Run it again any time; add --force to overwrite an existing Config.swift.
"""
import argparse, os, re, secrets, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def ask(prompt, default=""):
    value = input(f"{prompt}{f' [{default}]' if default else ''}: ").strip()
    return value or default


def main():
    p = argparse.ArgumentParser(description="Set up SarYay with your own ids and server.")
    p.add_argument("--team", help="Apple Developer Team ID (10 characters, Xcode → Settings → Accounts)")
    p.add_argument("--bundle", help="Your bundle id, e.g. com.yourname.saryay")
    p.add_argument("--endpoint", help="Edge Function URL, e.g. https://<ref>.supabase.co/functions/v1/su-write")
    p.add_argument("--token", help="The same APP_TOKEN you set as a Supabase secret")
    p.add_argument("--force", action="store_true", help="Overwrite an existing Shared/Config.swift")
    a = p.parse_args()

    team = a.team if a.team is not None else ask("Apple Team ID (leave empty to pick it in Xcode later)")
    bundle = a.bundle or ask("Bundle id", "com.yourname.saryay")
    if not re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", bundle):
        sys.exit("Bundle id must look like com.yourname.saryay (letters, numbers, dots, dashes).")
    app_group = f"group.{bundle}"

    config_path = os.path.join(ROOT, "Shared", "Config.swift")
    if os.path.exists(config_path) and not a.force:
        print("• Shared/Config.swift already exists — kept it (use --force to replace).")
    else:
        endpoint = a.endpoint or ask("Edge Function URL (https://<ref>.supabase.co/functions/v1/su-write)")
        token = a.token or ask("APP_TOKEN (empty = generate a new one)")
        if not token:
            token = secrets.token_urlsafe(32)
            print(f"\n  New APP_TOKEN: {token}\n  Save it as a Supabase secret too:\n"
                  f"  supabase secrets set APP_TOKEN={token}\n")
        if not endpoint.startswith("https://"):
            sys.exit("The Edge Function URL must start with https://")
        text = open(os.path.join(ROOT, "Shared", "Config.example.swift"), encoding="utf-8").read()
        text = (text.replace("__ENDPOINT__", endpoint)
                    .replace("__APP_TOKEN__", token)
                    .replace("__APP_GROUP__", app_group))
        open(config_path, "w", encoding="utf-8").write(text)
        print("• Wrote Shared/Config.swift")

    # If Config.swift was kept, make sure its App Group matches the entitlements.
    config = open(config_path, encoding="utf-8").read()
    m = re.search(r'appGroup = "([^"]+)"', config)
    if m and m.group(1) != app_group:
        print(f"! Config.swift uses App Group {m.group(1)}, but this bundle id needs {app_group}.\n"
              f"  Run again with --force, or edit appGroup in Shared/Config.swift.")

    for template in ["App/BurmeseAI.entitlements.example",
                     "KeyboardExtension/BurmeseAIKeyboard.entitlements.example"]:
        text = open(os.path.join(ROOT, template), encoding="utf-8").read().replace("__APP_GROUP__", app_group)
        open(os.path.join(ROOT, template[: -len(".example")]), "w", encoding="utf-8").write(text)
    print(f"• Wrote entitlements (App Group {app_group})")

    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "make_pbxproj.py"), ROOT, team, bundle], check=True)
    print("• Generated BurmeseAI.xcodeproj\n\nDone. Open BurmeseAI.xcodeproj in Xcode and press Run.")


if __name__ == "__main__":
    main()
