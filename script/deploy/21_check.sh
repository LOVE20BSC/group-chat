#!/usr/bin/env bash
set -euo pipefail

# Step 2: deployment and initialization check. Read-only over config and chain state.
# Self-contained: loads its own check inputs instead of relying on a preloaded environment:
# network.params provides RPC and chain ID, addresses.core.params / addresses.action.params the
# expected dependency bindings, group-chat.params the expected constructor arguments and
# addresses.group-chat.params the deployed addresses to verify.
# Usage: script/deploy/21_check.sh <network>

network="${1:?usage: script/deploy/21_check.sh <network>}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NETWORK_DIR="$PROJECT_ROOT/script/network/$network"

# Parameter file loader: 1e17 / 1_000_000 style literals are expanded to decimal on load (params.sh).
source "$SCRIPT_DIR/params.sh"

if [ ! -d "$NETWORK_DIR" ]; then
    echo "Error: Network directory not found: $NETWORK_DIR"
    exit 1
fi

for config in network.params addresses.core.params addresses.action.params group-chat.params addresses.group-chat.params; do
    if [ ! -f "$NETWORK_DIR/$config" ]; then
        echo "Error: Missing required configuration: $NETWORK_DIR/$config"
        exit 1
    fi
done

# Parameters come from files only: clear every key the files define, so a value exported by the
# caller cannot override a file value. The two plugin slots are the keys whose absence would change
# behaviour silently (a misspelled or blanked key would deploy a group without plugins), so both are
# asserted against the file itself, never against the variable - an inherited value could satisfy
# that. An empty value is rejected too: "not mounted" must be spelled as the zero address.
params_require_values "$NETWORK_DIR/group-chat.params" \
    GROUP_CHAT_BEFORE_POST_PLUGIN_ADDRESS GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS || exit 1

params_unset_all "$NETWORK_DIR/network.params" "$NETWORK_DIR/addresses.core.params" \
    "$NETWORK_DIR/addresses.action.params" "$NETWORK_DIR/group-chat.params" \
    "$NETWORK_DIR/addresses.group-chat.params"

params_load "$NETWORK_DIR/network.params"
if [ -f "$NETWORK_DIR/.account" ]; then
    set -a
    source "$NETWORK_DIR/.account"
    set +a
fi
params_load "$NETWORK_DIR/addresses.core.params"
params_load "$NETWORK_DIR/addresses.action.params"
params_load "$NETWORK_DIR/group-chat.params"
params_load "$NETWORK_DIR/addresses.group-chat.params"

# The address file's key set must equal the expected contract set: a renamed key would leave later
# variables silently empty and fail much later with an unhelpful message, so assert it here.
address_file="$NETWORK_DIR/addresses.group-chat.params"
expected_keys="ADMIN_BAN_SOURCE_ADDRESS GOV_VOTED_BAN_SOURCE_ADDRESS GROUP_ADMIN_ADDRESS \
GROUP_CHAT_BAN_LIST_ADDRESS GROUP_CHAT_ADDRESS \
GROUP_JOIN_SCOPE_SOURCE_ADDRESS GROUP_MEMBER_SCOPE_ADDRESS GROUP_MEMBER_ADDRESS \
GROUP_ACTION_GOV_MANAGER_ADDRESS GROUP_ACTION_MAIN_MANAGER_ADDRESS \
TOKEN_GOV_MANAGER_ADDRESS TOKEN_MAIN_MANAGER_ADDRESS"
actual_keys=$(grep -oE '^[A-Z0-9_]+=' "$address_file" | sed 's/=$//' | sort | tr '\n' ' ' || true)
if [ "$actual_keys" != "$(printf '%s\n' $expected_keys | sort | tr '\n' ' ')" ]; then
    echo "Error: $address_file key set mismatch"
    echo "  expected: $(printf '%s\n' $expected_keys | sort | tr '\n' ' ')"
    echo "  actual:   $actual_keys"
    exit 1
fi

ACTUAL_CHAIN_ID=$(cast chain-id --rpc-url "$RPC_URL") || exit 1
if [ "$ACTUAL_CHAIN_ID" != "$CHAIN_ID" ]; then
    echo "Error: RPC chain ID $ACTUAL_CHAIN_ID does not match configured CHAIN_ID $CHAIN_ID"
    exit 1
fi

RED='\033[0;31m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

failed_checks=0

# Same convention as the deploy script: 1 separator byte + 4 hex chars.
MANAGER_NAME_RESERVED_BYTES=5

cast_call() {
    local address="$1" signature="$2"
    shift 2
    cast call "$address" "$signature" "$@" --rpc-url "$RPC_URL"
}

# cast annotates uint return values with scientific notation (like [1e18]); strip it before
# comparing, otherwise "1000000000000000000" and "1000000000000000000 [1e18]" differ.
strip_sci_notation() {
    echo "$1" | sed -E 's/\[[0-9.]+e[0-9]+\]//g' | tr -d ' '
}

check_equal() {
    local description="$1" expected="$2" actual="$3"

    expected=$(strip_sci_notation "$expected" | tr '[:upper:]' '[:lower:]')
    actual=$(strip_sci_notation "$actual" | tr '[:upper:]' '[:lower:]')
    if [ "$expected" = "$actual" ]; then
        echo -e "${GREEN}✓${NC} $description"
        return 0
    else
        echo -e "${RED}✗${NC} $description"
        echo "  Expected: $expected"
        echo "  Actual:   $actual"
        return 1
    fi
}

check_exact() {
    local description="$1" expected="$2" actual="$3"

    if [ "$expected" = "$actual" ]; then
        echo -e "${GREEN}✓${NC} $description"
        return 0
    else
        echo -e "${RED}✗${NC} $description"
        printf '  Expected: %s\n' "$expected"
        printf '  Actual:   %s\n' "$actual"
        return 1
    fi
}

check_contract_code() {
    local description="$1" address="$2" code
    code=$(cast code "$address" --rpc-url "$RPC_URL" 2>/dev/null || echo "")
    if [ -n "$code" ] && [ "$code" != "0x" ]; then
        echo -e "${GREEN}✓${NC} $description ($address)"
        return 0
    else
        echo -e "${RED}✗${NC} $description has no code ($address)"
        return 1
    fi
}

read_rpc_revert_data() {
    python3 -c '
import base64
import json
import os
import re
import sys
from urllib import error, parse, request

SUPPORTED_HTTP_STATUS = 200


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def fail(marker, status):
    print(marker)
    raise SystemExit(status)


try:
    rpc_url = os.environ["RPC_PROBE_URL"]
    request_body = os.environ["RPC_PROBE_BODY"].encode()
    expected_data = os.environ["RPC_PROBE_EXPECTED"].lower()
    if re.fullmatch(r"0x[0-9a-f]{136}", expected_data) is None:
        raise ValueError
    request_document = json.loads(request_body)
    if not isinstance(request_document, dict):
        raise ValueError
    request_id = request_document.get("id")
    if (
        request_document.get("jsonrpc") != "2.0"
        or request_document.get("method") != "eth_call"
        or type(request_id) is not int
    ):
        raise ValueError
except (KeyError, ValueError):
    fail("<rpc-error>", 3)

headers = {
    "Content-Type": "application/json",
    "User-Agent": "group-chat-21-check/1.0",
}
try:
    parsed_url = parse.urlsplit(rpc_url)
    request_url = rpc_url
    if parsed_url.username is not None:
        username = parse.unquote(parsed_url.username)
        password = parse.unquote(parsed_url.password or "")
        credentials = base64.b64encode(f"{username}:{password}".encode()).decode()
        headers["Authorization"] = f"Basic {credentials}"

        hostname = parsed_url.hostname
        if hostname is None:
            raise ValueError
        if ":" in hostname:
            hostname = f"[{hostname}]"
        netloc = hostname
        if parsed_url.port is not None:
            netloc += f":{parsed_url.port}"
        request_url = parse.urlunsplit(
            (parsed_url.scheme, netloc, parsed_url.path, parsed_url.query, "")
        )

    rpc_request = request.Request(
        request_url,
        data=request_body,
        headers=headers,
        method="POST",
    )
    opener = request.build_opener(NoRedirect)
    with opener.open(rpc_request, timeout=15) as response:
        if response.status == SUPPORTED_HTTP_STATUS:
            raw_body = response.read()
        else:
            raw_body = None
except error.HTTPError:
    fail("<http-error>", 3)
except Exception:
    fail("<rpc-error>", 3)

if raw_body is None:
    fail("<http-error>", 3)

try:
    document = json.loads(raw_body)
except (json.JSONDecodeError, UnicodeDecodeError):
    fail("<invalid-response>", 3)

if (
    not isinstance(document, dict)
    or document.get("jsonrpc") != "2.0"
    or type(document.get("id")) is not int
    or document["id"] != request_id
):
    fail("<invalid-response>", 5)

has_result = "result" in document
has_error = "error" in document
if has_result == has_error:
    fail("<invalid-response>", 5)

if has_result:
    fail("<success>", 4)

rpc_error = document["error"]
if not isinstance(rpc_error, dict) or type(rpc_error.get("code")) is not int:
    fail("<invalid-response>", 5)
if "data" not in rpc_error:
    fail("<missing>", 5)

actual_data = rpc_error["data"]
if not isinstance(actual_data, str) or re.fullmatch(r"0x[0-9A-Fa-f]*", actual_data) is None:
    fail("<invalid-data>", 5)

if len(actual_data) != 138 or actual_data.lower() != expected_data:
    fail("<data-mismatch>", 2)

raise SystemExit(0)
'
}

check_submit_proposal_executor_compatibility() {
    local expected_revert probe_calldata probe_call request output status
    expected_revert=$(cast calldata "ProposalNotFound(address,uint256)" "$LOVE20_TOKEN_ADDRESS" 0) || {
        echo -e "${RED}✗${NC} Core Submit: proposalExecutor compatibility probe could not encode the expected revert"
        return 1
    }
    probe_calldata=$(cast calldata "proposalExecutor(address,uint256)" "$LOVE20_TOKEN_ADDRESS" 0) || {
        echo -e "${RED}✗${NC} Core Submit: proposalExecutor compatibility probe could not encode the call"
        return 1
    }
    probe_call=$(printf '{"to":"%s","data":"%s"}' "$SUBMIT_ADDRESS" "$probe_calldata")
    request=$(printf \
        '{"jsonrpc":"2.0","id":1,"method":"eth_call","params":[%s,"latest"]}' \
        "$probe_call")

    if output=$(
        RPC_PROBE_URL="$RPC_URL" \
        RPC_PROBE_BODY="$request" \
        RPC_PROBE_EXPECTED="$expected_revert" \
        read_rpc_revert_data
    ); then
        status=0
    else
        status=$?
    fi

    case "$status" in
        0)
            echo -e "${GREEN}✓${NC} Core Submit: proposalExecutor compatibility"
            return 0
            ;;
        4)
            echo -e "${RED}✗${NC} Core Submit: proposalExecutor compatibility (call unexpectedly succeeded)"
            return 1
            ;;
        3)
            echo -e "${RED}✗${NC} Core Submit: proposalExecutor compatibility probe failed"
            echo "  Expected data: $expected_revert"
            echo "  Actual data:   ${output:-<rpc-error>}"
            echo "  Probe status: $status"
            return 1
            ;;
        *)
            echo -e "${RED}✗${NC} Core Submit: proposalExecutor compatibility mismatch"
            echo "  Expected data: $expected_revert"
            echo "  Actual data:   ${output:-<missing>}"
            echo "  Probe status: $status"
            return 1
            ;;
    esac
}

echo ""
echo -e "${CYAN}╔════════════════════════════════════════╗${NC}"
echo -e "${CYAN}║     Verifying GroupChat Deployment     ║${NC}"
echo -e "${CYAN}╚════════════════════════════════════════╝${NC}"
echo ""

echo "Verifying deployed contract code..."
for field in GROUP_ADMIN_ADDRESS GROUP_CHAT_ADDRESS \
    GROUP_CHAT_BAN_LIST_ADDRESS ADMIN_BAN_SOURCE_ADDRESS GOV_VOTED_BAN_SOURCE_ADDRESS \
    GROUP_MEMBER_ADDRESS GROUP_MEMBER_SCOPE_ADDRESS GROUP_JOIN_SCOPE_SOURCE_ADDRESS \
    TOKEN_MAIN_MANAGER_ADDRESS TOKEN_GOV_MANAGER_ADDRESS \
    GROUP_ACTION_MAIN_MANAGER_ADDRESS GROUP_ACTION_GOV_MANAGER_ADDRESS; do
    check_contract_code "$field" "${!field}" || ((failed_checks += 1))
done
echo ""

check_submit_proposal_executor_compatibility || ((failed_checks += 1))
echo ""

echo "Verifying core / action dependency bindings..."

check_equal "GroupChat: GROUP_ADDRESS" "$MEMBER_NFT_ADDRESS" \
    "$(cast_call "$GROUP_CHAT_ADDRESS" "GROUP_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupAdmin: GROUP_ADDRESS" "$MEMBER_NFT_ADDRESS" \
    "$(cast_call "$GROUP_ADMIN_ADDRESS" "GROUP_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupMember: GROUP_ADDRESS" "$MEMBER_NFT_ADDRESS" \
    "$(cast_call "$GROUP_MEMBER_ADDRESS" "GROUP_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GovVotedBanSource: GROUP_ADDRESS" "$MEMBER_NFT_ADDRESS" \
    "$(cast_call "$GOV_VOTED_BAN_SOURCE_ADDRESS" "GROUP_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupChatBanList: GROUP_ADDRESS" "$MEMBER_NFT_ADDRESS" \
    "$(cast_call "$GROUP_CHAT_BAN_LIST_ADDRESS" "GROUP_ADDRESS()(address)")" || ((failed_checks += 1))

# The name-space floor is derived from each Manager's TYPE_CODE() and checked in the Manager loop
# below.
member_love20_address=$(cast_call "$MEMBER_NFT_ADDRESS" "LOVE20_TOKEN_ADDRESS()(address)")
check_contract_code "MemberNFT: LOVE20_TOKEN_ADDRESS" "$member_love20_address" || ((failed_checks += 1))
check_equal "MemberNFT: LOVE20_TOKEN_ADDRESS == core" "$LOVE20_TOKEN_ADDRESS" \
    "$member_love20_address" || ((failed_checks += 1))
launch_mint_address=$(cast_call "$LAUNCH_ADDRESS" "MINT_ADDRESS()(address)")
check_contract_code "Launch: MINT_ADDRESS" "$launch_mint_address" || ((failed_checks += 1))
root_minter_address=$(cast_call "$member_love20_address" "MINTER()(address)")
check_contract_code "LOVE20Token: MINTER" "$root_minter_address" || ((failed_checks += 1))
check_equal "LOVE20Token: MINTER == Launch.MINT_ADDRESS" "$launch_mint_address" \
    "$root_minter_address" || ((failed_checks += 1))
check_equal "Mint: VOTE_ADDRESS" "$VOTE_ADDRESS" \
    "$(cast_call "$root_minter_address" "VOTE_ADDRESS()(address)")" || ((failed_checks += 1))

member_max_name_length=$(cast_call "$MEMBER_NFT_ADDRESS" "MAX_NAME_LENGTH()(uint256)" 2>/dev/null || echo "")
member_max_name_length=$(strip_sci_notation "$member_max_name_length")
if [[ ! "$member_max_name_length" =~ ^[0-9]+$ ]]; then
    echo -e "${RED}✗${NC} MemberNFT: MAX_NAME_LENGTH query failed or invalid"
    ((failed_checks += 1))
fi
echo ""

check_equal "GroupChat: GROUP_ADMIN_ADDRESS" "$GROUP_ADMIN_ADDRESS" \
    "$(cast_call "$GROUP_CHAT_ADDRESS" "GROUP_ADMIN_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupChat: PHASE_ADDRESS" "$PHASE_ADDRESS" \
    "$(cast_call "$GROUP_CHAT_ADDRESS" "PHASE_ADDRESS()(address)")" || ((failed_checks += 1))
phase_origin_blocks=$(cast_call "$PHASE_ADDRESS" "ORIGIN_PHASE_BLOCKS()(uint256)")
if [[ ! "$(strip_sci_notation "$phase_origin_blocks")" =~ ^[0-9]+$ ]] \
    || [ "$(strip_sci_notation "$phase_origin_blocks")" -eq 0 ]; then
    echo -e "${RED}✗${NC} Phase: ORIGIN_PHASE_BLOCKS > 0 (actual: $phase_origin_blocks)"
    ((failed_checks += 1))
else
    echo -e "${GREEN}✓${NC} Phase: ORIGIN_PHASE_BLOCKS (actual: $phase_origin_blocks)"
fi
check_equal "GroupAdmin: MAX_ADMIN_IDS" "$GROUP_CHAT_MAX_ADMIN_IDS" \
    "$(cast_call "$GROUP_ADMIN_ADDRESS" "MAX_ADMIN_IDS()(uint256)")" || ((failed_checks += 1))
echo ""

# Both message limits are compile-time constants in GroupChat, so there is no configured value to
# reconcile: assert they are non-zero (a zeroed or foreign build shows up here) and leave the exact
# values to source verification.
for field in MAX_CONTENT_LENGTH MAX_MENTIONED_SENDER_IDS; do
    value=$(strip_sci_notation "$(cast_call "$GROUP_CHAT_ADDRESS" "$field()(uint256)")")
    if [[ ! "$value" =~ ^[0-9]+$ ]] || [ "$value" -eq 0 ]; then
        echo -e "${RED}✗${NC} GroupChat: $field > 0 (actual: ${value:-unavailable})"
        ((failed_checks += 1))
    else
        echo -e "${GREEN}✓${NC} GroupChat: $field (actual: $value)"
    fi
done
echo ""

check_equal "GroupChatBanList: GROUP_ADMIN_ADDRESS" "$GROUP_ADMIN_ADDRESS" \
    "$(cast_call "$GROUP_CHAT_BAN_LIST_ADDRESS" "GROUP_ADMIN_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "AdminBanSource: GROUP_BAN_LIST_ADDRESS" "$GROUP_CHAT_BAN_LIST_ADDRESS" \
    "$(cast_call "$ADMIN_BAN_SOURCE_ADDRESS" "GROUP_BAN_LIST_ADDRESS()(address)")" || ((failed_checks += 1))
echo ""

check_equal "GovVotedBanSource: PRECISION" "1000000000000000000" \
    "$(cast_call "$GOV_VOTED_BAN_SOURCE_ADDRESS" "PRECISION()(uint256)")" || ((failed_checks += 1))
check_equal "GovVotedBanSource: MIN_SUPPORT_TO_OPPOSE_MULTIPLIER" "$GROUP_CHAT_MIN_SUPPORT_TO_OPPOSE_MULTIPLIER" \
    "$(cast_call "$GOV_VOTED_BAN_SOURCE_ADDRESS" "MIN_SUPPORT_TO_OPPOSE_MULTIPLIER()(uint256)")" || ((failed_checks += 1))
check_equal "GovVotedBanSource: BAN_THRESHOLD_RATIO" "$GROUP_CHAT_BAN_THRESHOLD_RATIO" \
    "$(cast_call "$GOV_VOTED_BAN_SOURCE_ADDRESS" "BAN_THRESHOLD_RATIO()(uint256)")" || ((failed_checks += 1))
if [[ ! "$GROUP_CHAT_BAN_THRESHOLD_RATIO" =~ ^[0-9]+$ ]] \
    || [ "$GROUP_CHAT_BAN_THRESHOLD_RATIO" -gt 1000000000000000000 ]; then
    echo -e "${RED}✗${NC} GovVotedBanSource: BAN_THRESHOLD_RATIO <= 1e18 (actual: $GROUP_CHAT_BAN_THRESHOLD_RATIO)"
    ((failed_checks += 1))
else
    echo -e "${GREEN}✓${NC} GovVotedBanSource: BAN_THRESHOLD_RATIO <= 1e18"
fi
for field in GROUP_CHAT_ACTION_RECENT_ROUNDS GROUP_CHAT_MAX_ADMIN_IDS \
    GROUP_CHAT_MIN_SUPPORT_TO_OPPOSE_MULTIPLIER; do
    value="${!field:-}"
    if [[ ! "$value" =~ ^[0-9]+$ ]] || [ "$value" -eq 0 ]; then
        echo -e "${RED}✗${NC} $field must be positive (actual: $value)"
        ((failed_checks += 1))
    else
        echo -e "${GREEN}✓${NC} $field is positive"
    fi
done
echo ""

check_equal "GroupMember: GROUP_ADMIN_ADDRESS" "$GROUP_ADMIN_ADDRESS" \
    "$(cast_call "$GROUP_MEMBER_ADDRESS" "GROUP_ADMIN_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupMemberScope: GROUP_MEMBER_ADDRESS" "$GROUP_MEMBER_ADDRESS" \
    "$(cast_call "$GROUP_MEMBER_SCOPE_ADDRESS" "GROUP_MEMBER_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupJoinScopeSource: GROUP_MEMBER_ADDRESS" "$GROUP_MEMBER_ADDRESS" \
    "$(cast_call "$GROUP_JOIN_SCOPE_SOURCE_ADDRESS" "GROUP_MEMBER_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupJoinScopeSource: GROUP_ACTION_EXECUTOR_ADDRESS" "$GROUP_ACTION_EXECUTOR_ADDRESS" \
    "$(cast_call "$GROUP_JOIN_SCOPE_SOURCE_ADDRESS" "GROUP_ACTION_EXECUTOR_ADDRESS()(address)")" || ((failed_checks += 1))
echo ""

echo "Verifying direct Core and GroupActionExecutor bindings..."
check_contract_code "GroupActionExecutor" "$GROUP_ACTION_EXECUTOR_ADDRESS" || ((failed_checks += 1))
check_equal "GroupActionExecutor: isGroupMember(0,0) == false" "false" \
    "$(cast_call "$GROUP_ACTION_EXECUTOR_ADDRESS" "isGroupMember(uint256,uint256)(bool)" 0 0)" \
    || ((failed_checks += 1))
check_equal "GroupActionExecutor: MEMBER_NFT_ADDRESS" "$MEMBER_NFT_ADDRESS" \
    "$(cast_call "$GROUP_ACTION_EXECUTOR_ADDRESS" "MEMBER_NFT_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupActionExecutor: PHASE_ADDRESS" "$PHASE_ADDRESS" \
    "$(cast_call "$GROUP_ACTION_EXECUTOR_ADDRESS" "PHASE_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupActionExecutor: STAKE_ADDRESS" "$STAKE_ADDRESS" \
    "$(cast_call "$GROUP_ACTION_EXECUTOR_ADDRESS" "STAKE_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupActionExecutor: VOTE_ADDRESS" "$VOTE_ADDRESS" \
    "$(cast_call "$GROUP_ACTION_EXECUTOR_ADDRESS" "VOTE_ADDRESS()(address)")" || ((failed_checks += 1))
check_equal "GroupActionExecutor: SUBMIT_ADDRESS" "$SUBMIT_ADDRESS" \
    "$(cast_call "$GROUP_ACTION_EXECUTOR_ADDRESS" "SUBMIT_ADDRESS()(address)")" || ((failed_checks += 1))
vote_submit_address=$(cast_call "$VOTE_ADDRESS" "SUBMIT_ADDRESS()(address)")
check_contract_code "Vote: SUBMIT_ADDRESS" "$vote_submit_address" || ((failed_checks += 1))
check_equal "Vote: SUBMIT_ADDRESS == core" "$SUBMIT_ADDRESS" \
    "$vote_submit_address" || ((failed_checks += 1))
check_equal "Vote: PHASE_ADDRESS" "$PHASE_ADDRESS" \
    "$(cast_call "$VOTE_ADDRESS" "PHASE_ADDRESS()(address)")" || ((failed_checks += 1))
vote_stake_address=$(cast_call "$VOTE_ADDRESS" "STAKE_ADDRESS()(address)")
check_equal "Vote: STAKE_ADDRESS == core" "$STAKE_ADDRESS" "$vote_stake_address" || ((failed_checks += 1))
stake_launch_address=$(cast_call "$STAKE_ADDRESS" "LAUNCH_ADDRESS()(address)")
check_equal "Stake: LAUNCH_ADDRESS == core" "$LAUNCH_ADDRESS" \
    "$stake_launch_address" || ((failed_checks += 1))
stake_phase_address=$(cast_call "$STAKE_ADDRESS" "PHASE_ADDRESS()(address)")
check_equal "Stake: PHASE_ADDRESS == core" "$PHASE_ADDRESS" \
    "$stake_phase_address" || ((failed_checks += 1))
echo -e "  SUBMIT_ADDRESS: $vote_submit_address"
echo -e "  VOTE_ADDRESS:   $VOTE_ADDRESS"
echo -e "  STAKE_ADDRESS:  $vote_stake_address"
echo -e "  LAUNCH_ADDRESS: $stake_launch_address"
echo ""

echo "Verifying manager immutable configuration..."
for plugin in GROUP_CHAT_BEFORE_POST_PLUGIN_ADDRESS GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS; do
    plugin_address="${!plugin}"
    if [ "$plugin_address" != "0x0000000000000000000000000000000000000000" ]; then
        check_contract_code "$plugin" "$plugin_address" || ((failed_checks += 1))
    fi
done
for manager in TOKEN_MAIN_MANAGER TOKEN_GOV_MANAGER \
    GROUP_ACTION_MAIN_MANAGER GROUP_ACTION_GOV_MANAGER; do
    manager_address_field="${manager}_ADDRESS"
    manager_address="${!manager_address_field}"
    case "$manager" in
        TOKEN_MAIN_MANAGER) expected_type_code="tm" ;;
        TOKEN_GOV_MANAGER) expected_type_code="tg" ;;
        GROUP_ACTION_MAIN_MANAGER) expected_type_code="am" ;;
        GROUP_ACTION_GOV_MANAGER) expected_type_code="ag" ;;
    esac
    check_equal "$manager_address_field: GROUP_CHAT_ADDRESS" "$GROUP_CHAT_ADDRESS" \
        "$(cast_call "$manager_address" "GROUP_CHAT_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: GROUP_ADDRESS" "$MEMBER_NFT_ADDRESS" \
        "$(cast_call "$manager_address" "GROUP_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: BAN_SOURCE_ADDRESS" "$GOV_VOTED_BAN_SOURCE_ADDRESS" \
        "$(cast_call "$manager_address" "BAN_SOURCE_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: BEFORE_POST_PLUGIN_ADDRESS" "$GROUP_CHAT_BEFORE_POST_PLUGIN_ADDRESS" \
        "$(cast_call "$manager_address" "BEFORE_POST_PLUGIN_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: AFTER_POST_PLUGIN_ADDRESS" "$GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS" \
        "$(cast_call "$manager_address" "AFTER_POST_PLUGIN_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: STAKE_ADDRESS" "$STAKE_ADDRESS" \
        "$(cast_call "$manager_address" "STAKE_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: LAUNCH_ADDRESS" "$LAUNCH_ADDRESS" \
        "$(cast_call "$manager_address" "LAUNCH_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: PHASE_ADDRESS" "$PHASE_ADDRESS" \
        "$(cast_call "$manager_address" "PHASE_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: VOTE_ADDRESS" "$VOTE_ADDRESS" \
        "$(cast_call "$manager_address" "VOTE_ADDRESS()(address)")" || ((failed_checks += 1))
    type_code_output=$(cast_call "$manager_address" "TYPE_CODE()(string)" 2>/dev/null) || type_code_output=""
    type_code=""
    type_code_valid=1
    if check_exact "$manager_address_field: TYPE_CODE" "\"$expected_type_code\"" "$type_code_output"; then
        type_code="$expected_type_code"
    else
        type_code_valid=0
        ((failed_checks += 1))
    fi
    type_code_length=$(printf '%s' "$type_code" | wc -c | tr -d ' ')
    if [ "$type_code_valid" -eq 0 ]; then
        echo -e "${RED}✗${NC} $manager_address_field: TYPE_CODE unavailable or malformed"
    elif [[ ! "$member_max_name_length" =~ ^[0-9]+$ ]]; then
        echo -e "${RED}✗${NC} $manager_address_field: MemberNFT MAX_NAME_LENGTH unavailable, name space unchecked"
        ((failed_checks += 1))
    else
        required_name_length=$((type_code_length + MANAGER_NAME_RESERVED_BYTES))
        if [ "$member_max_name_length" -lt "$required_name_length" ]; then
            echo -e "${RED}✗${NC} $manager_address_field: MAX_NAME_LENGTH >= TYPE_CODE.length + $MANAGER_NAME_RESERVED_BYTES (required: $required_name_length, actual: $member_max_name_length)"
            ((failed_checks += 1))
        else
            echo -e "${GREEN}✓${NC} $manager_address_field: TYPE_CODE '$type_code' fits MAX_NAME_LENGTH ($member_max_name_length >= $required_name_length)"
        fi
    fi
    echo ""
done

for manager in GROUP_ACTION_MAIN_MANAGER GROUP_ACTION_GOV_MANAGER; do
    manager_address_field="${manager}_ADDRESS"
    manager_address="${!manager_address_field}"
    check_equal "$manager_address_field: RECENT_ROUNDS" "$GROUP_CHAT_ACTION_RECENT_ROUNDS" \
        "$(cast_call "$manager_address" "RECENT_ROUNDS()(uint256)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: GROUP_ACTION_EXECUTOR_ADDRESS" "$GROUP_ACTION_EXECUTOR_ADDRESS" \
        "$(cast_call "$manager_address" "GROUP_ACTION_EXECUTOR_ADDRESS()(address)")" || ((failed_checks += 1))
    check_equal "$manager_address_field: SUBMIT_ADDRESS" "$SUBMIT_ADDRESS" \
        "$(cast_call "$manager_address" "SUBMIT_ADDRESS()(address)")" || ((failed_checks += 1))
done
echo ""

echo "Verifying the round source..."
actual_round=$(cast_call "$GROUP_CHAT_ADDRESS" "currentRound()(uint256)" 2>/dev/null || echo "")
if [ -n "$actual_round" ]; then
    echo -e "${GREEN}✓${NC} GroupChat: currentRound ($actual_round)"
    phase_round=$(cast_call "$PHASE_ADDRESS" "currentPhase()(uint256)" 2>/dev/null || echo "")
    if [ -n "$phase_round" ]; then
        check_equal "GroupChat: currentRound matches Phase" "$phase_round" "$actual_round" || ((failed_checks += 1))
    else
        echo -e "${RED}✗${NC} Phase: currentPhase unavailable; cannot prove round alignment"
        ((failed_checks += 1))
    fi
else
    echo -e "${RED}✗${NC} GroupChat: currentRound reverted; the current block is before the Phase origin"
    ((failed_checks += 1))
fi

echo ""
echo -e "${CYAN}════════════════════════════════════════${NC}"
if [ "$failed_checks" -eq 0 ]; then
    echo -e "${GREEN}✓ All parameter checks passed${NC}"
    echo -e "${CYAN}════════════════════════════════════════${NC}"
    exit 0
else
    echo -e "${RED}✗ $failed_checks check(s) failed${NC}"
    echo -e "${CYAN}════════════════════════════════════════${NC}"
    exit 1
fi
