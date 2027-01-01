#!/usr/bin/env python3
"""test-proof.json: أي إصدار لازم يبقى معاه إثبات مبني على أي نسخة اتبنت."""
import datetime, hashlib, json, os, sys

apk, vc, commit, run_id, wf = sys.argv[1:6]
sha = hashlib.sha256(open(apk, "rb").read()).hexdigest()
proof = {
    "apk_sha256": sha,
    "commit_sha": commit,
    "run_id": run_id,
    "workflow_name": wf,
    "versionCode": vc,
    "verified_at": datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z"),
}
json.dump(proof, open("test-proof.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print("TEST-PROOF: " + sha[:12] + " vc" + vc)
