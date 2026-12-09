#!/usr/bin/env python3
"""Sync the committed Group Chat Anvil address files from the canonical export."""

from __future__ import annotations

import argparse
import json
import os
import tempfile
from pathlib import Path

PROFILE = "anvil31337_dev"
CHAIN_ID = 31337
REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_DEPLOYMENT = REPO_ROOT.parent / "anvil" / "export" / "deployments" / f"{PROFILE}.json"
DEFAULT_OUTPUT_DIR = REPO_ROOT / "script" / "network" / PROFILE

ADDRESS_FILES = {
    "addresses.core.params": (
        "LOVE20_TOKEN_ADDRESS",
        "MEMBER_NFT_ADDRESS",
        "PHASE_ADDRESS",
        "LAUNCH_ADDRESS",
        "MINT_ADDRESS",
        "STAKE_ADDRESS",
        "SUBMIT_ADDRESS",
        "VOTE_ADDRESS",
    ),
    "addresses.action.params": (
        "LP_EXECUTOR_ADDRESS",
        "GROUP_MANAGER_ADDRESS",
        "GROUP_MEMBER_RELATION_ADDRESS",
        "GROUP_ACTION_EXECUTOR_ADDRESS",
        "GROUP_SERVICE_EXECUTOR_ADDRESS",
        "GROUP_ACTION_JOIN_LIBRARY_ADDRESS",
        "GROUP_ACTION_MANAGER_LIBRARY_ADDRESS",
        "GROUP_ACTION_REWARDS_LIBRARY_ADDRESS",
        "GROUP_ACTION_VERIFY_LIBRARY_ADDRESS",
        "GROUP_SERVICE_MEMBER_REWARDS_LIBRARY_ADDRESS",
        "GROUP_SERVICE_PARTNERS_LIBRARY_ADDRESS",
    ),
    "addresses.group-chat.params": (
        "GROUP_ADMIN_ADDRESS",
        "GROUP_CHAT_ADDRESS",
        "GROUP_CHAT_BAN_LIST_ADDRESS",
        "ADMIN_BAN_SOURCE_ADDRESS",
        "GOV_VOTED_BAN_SOURCE_ADDRESS",
        "GROUP_MEMBER_ADDRESS",
        "GROUP_MEMBER_SCOPE_ADDRESS",
        "GROUP_JOIN_SCOPE_SOURCE_ADDRESS",
        "TOKEN_MAIN_MANAGER_ADDRESS",
        "TOKEN_GOV_MANAGER_ADDRESS",
        "GROUP_ACTION_MAIN_MANAGER_ADDRESS",
        "GROUP_ACTION_GOV_MANAGER_ADDRESS",
    ),
}


def load_addresses(path: Path) -> dict[str, str]:
    deployment = json.loads(path.read_text())
    if deployment.get("network") != PROFILE or deployment.get("chainId") != CHAIN_ID:
        raise ValueError(f"{path} is not the {PROFILE} chain {CHAIN_ID} deployment")

    addresses = deployment.get("addresses")
    if not isinstance(addresses, dict):
        raise ValueError(f"{path} has no addresses object")

    required = {key for keys in ADDRESS_FILES.values() for key in keys}
    missing = sorted(required - addresses.keys())
    if missing:
        raise ValueError(f"{path} is missing addresses: {', '.join(missing)}")
    return addresses


def render_files(addresses: dict[str, str], deployment_path: Path) -> dict[str, str]:
    try:
        source = deployment_path.resolve().relative_to(REPO_ROOT.parent)
    except ValueError:
        source = deployment_path.resolve()
    rendered = {}
    for filename, keys in ADDRESS_FILES.items():
        lines = [
            f"# Generated from {source}. Do not edit by hand.",
            f"# Refresh: python3 script/network/{Path(__file__).name}",
        ]
        lines.extend(f"{key}={addresses[key]}" for key in keys)
        rendered[filename] = "\n".join(lines) + "\n"
    return rendered


def write_atomic(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(descriptor, "w") as output:
            output.write(content)
        os.replace(temporary, path)
    except BaseException:
        Path(temporary).unlink(missing_ok=True)
        raise


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--deployment", type=Path, default=DEFAULT_DEPLOYMENT)
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT_DIR)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    rendered = render_files(load_addresses(args.deployment), args.deployment)
    stale = []
    for filename, content in rendered.items():
        path = args.output_dir / filename
        if args.check:
            if not path.is_file() or path.read_text() != content:
                stale.append(path)
        else:
            write_atomic(path, content)
            print(f"wrote {path}")

    if stale:
        print("address files are stale:")
        for path in stale:
            print(f"  {path}")
        return 1
    if args.check:
        print(f"{PROFILE} address files match {args.deployment}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
