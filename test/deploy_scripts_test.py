#!/usr/bin/env python3
"""Group-chat deployment regression checks with stubbed cast/forge/osascript.

临时工程根里放三个同名假命令，脚本调用被记入日志，再断言退出码、地址文件、
密码临时文件（内容/权限/清理）与广播失败时的日志保留行为。不碰真仓库、不碰真链。
"""
import hashlib
import json
import os
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SECRET_PASSWORD = "do-not-print-this-password"

ADDRESS_FIELDS = [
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
]

CORE_ADDRESSES = {
    "LOVE20_TOKEN_ADDRESS": "0x" + "55" * 20,
    "MEMBER_NFT_ADDRESS": "0x" + "11" * 20,
    "PHASE_ADDRESS": "0x" + "22" * 20,
    "MINT_ADDRESS": "0x" + "33" * 20,
    "SUBMIT_ADDRESS": "0x" + "66" * 20,
    "VOTE_ADDRESS": "0x" + "77" * 20,
    "STAKE_ADDRESS": "0x" + "88" * 20,
    "LAUNCH_ADDRESS": "0x" + "99" * 20,
}

ACTION_ADDRESSES = {
    "GROUP_ACTION_EXECUTOR_ADDRESS": "0x" + "44" * 20,
}

def _fixture_address(value: int) -> str:
    return f"0x{value:040x}"


ANVIL_ADDRESS_FILES = (
    "addresses.core.params",
    "addresses.action.params",
    "addresses.group-chat.params",
)

ANVIL_CORE_ADDRESSES = {
    field: _fixture_address(0xC000 + index)
    for index, field in enumerate((
        "LOVE20_TOKEN_ADDRESS",
        "MEMBER_NFT_ADDRESS",
        "PHASE_ADDRESS",
        "LAUNCH_ADDRESS",
        "MINT_ADDRESS",
        "STAKE_ADDRESS",
        "SUBMIT_ADDRESS",
        "VOTE_ADDRESS",
    ))
}

ANVIL_ACTION_EXECUTOR_ADDRESSES = {
    field: _fixture_address(0xA000 + index)
    for index, field in enumerate((
        "LP_EXECUTOR_ADDRESS",
        "GROUP_MANAGER_ADDRESS",
        "GROUP_MEMBER_RELATION_ADDRESS",
        "GROUP_ACTION_EXECUTOR_ADDRESS",
        "GROUP_SERVICE_EXECUTOR_ADDRESS",
    ))
}

ANVIL_ACTION_LIBRARY_ADDRESSES = {
    field: _fixture_address(0xA100 + index)
    for index, field in enumerate((
        "GROUP_ACTION_JOIN_LIBRARY_ADDRESS",
        "GROUP_ACTION_MANAGER_LIBRARY_ADDRESS",
        "GROUP_ACTION_REWARDS_LIBRARY_ADDRESS",
        "GROUP_ACTION_VERIFY_LIBRARY_ADDRESS",
        "GROUP_SERVICE_MEMBER_REWARDS_LIBRARY_ADDRESS",
        "GROUP_SERVICE_PARTNERS_LIBRARY_ADDRESS",
    ))
}

ANVIL_GROUP_CHAT_ADDRESSES = {
    field: _fixture_address(0x6000 + index)
    for index, field in enumerate(ADDRESS_FIELDS)
}

GROUP_CHAT_PARAMS = {
    "GROUP_CHAT_ACTION_RECENT_ROUNDS": "1",
    "GROUP_CHAT_MAX_ADMIN_IDS": "1",
    "GROUP_CHAT_MIN_SUPPORT_TO_OPPOSE_MULTIPLIER": "1",
    "GROUP_CHAT_BAN_THRESHOLD_RATIO": "1",
}

MANAGER_TYPE_CODES = {
    "TOKEN_MAIN_MANAGER_ADDRESS": "tm",
    "TOKEN_GOV_MANAGER_ADDRESS": "tg",
    "GROUP_ACTION_MAIN_MANAGER_ADDRESS": "am",
    "GROUP_ACTION_GOV_MANAGER_ADDRESS": "ag",
}
ACTION_MANAGER_FIELDS = (
    "GROUP_ACTION_MAIN_MANAGER_ADDRESS",
    "GROUP_ACTION_GOV_MANAGER_ADDRESS",
)


def proposal_not_found_payload(token_address, proposal_id=0):
    return "0x8e1a32af" + f"{int(token_address, 16):064x}" + f"{proposal_id:064x}"


class MockRpcServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, server_address, handler_class):
        super().__init__(server_address, handler_class)
        self.response_body = {}
        self.response_status = 200
        self.response_location = None
        self.requests = []


class MockRpcHandler(BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        raw_request = self.rfile.read(length)
        try:
            rpc_request = json.loads(raw_request)
        except json.JSONDecodeError:
            rpc_request = None

        self.server.requests.append({"request": rpc_request})
        body = json.dumps(self.server.response_body).encode()
        status = self.server.response_status

        self.send_response(status)
        if self.server.response_location is not None:
            self.send_header("Location", self.server.response_location)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, format, *args):
        pass


def check_ok_call_values(data):
    """21_check 通过路径所需的返回值：与地址文件、group-chat.params 逐项一致。

    默认假 cast 对未列举的 getter 返回零值，只够验证失败回滚；这个映射补齐另一半，让
    "21_check 通过" 也能被真正执行一次。
    """
    deployed = data["addresses"]
    zero = "0x" + "00" * 20
    return {
        "GROUP_ADDRESS()(address)": data["core"]["MEMBER_NFT_ADDRESS"],
        "GROUP_ADMIN_ADDRESS()(address)": deployed["GROUP_ADMIN_ADDRESS"],
        "PHASE_ADDRESS()(address)": data["core"]["PHASE_ADDRESS"],
        "GROUP_MEMBER_ADDRESS()(address)": deployed["GROUP_MEMBER_ADDRESS"],
        "GROUP_ACTION_EXECUTOR_ADDRESS()(address)": ACTION_ADDRESSES["GROUP_ACTION_EXECUTOR_ADDRESS"],
        "GROUP_BAN_LIST_ADDRESS()(address)": deployed["GROUP_CHAT_BAN_LIST_ADDRESS"],
        "GROUP_CHAT_ADDRESS()(address)": deployed["GROUP_CHAT_ADDRESS"],
        "BAN_SOURCE_ADDRESS()(address)": deployed["GOV_VOTED_BAN_SOURCE_ADDRESS"],
        "BEFORE_POST_PLUGIN_ADDRESS()(address)": zero,
        "AFTER_POST_PLUGIN_ADDRESS()(address)": zero,
        "MAX_ADMIN_IDS()(uint256)": GROUP_CHAT_PARAMS["GROUP_CHAT_MAX_ADMIN_IDS"],
        "RECENT_ROUNDS()(uint256)": GROUP_CHAT_PARAMS["GROUP_CHAT_ACTION_RECENT_ROUNDS"],
        "MIN_SUPPORT_TO_OPPOSE_MULTIPLIER()(uint256)":
            GROUP_CHAT_PARAMS["GROUP_CHAT_MIN_SUPPORT_TO_OPPOSE_MULTIPLIER"],
        "BAN_THRESHOLD_RATIO()(uint256)": GROUP_CHAT_PARAMS["GROUP_CHAT_BAN_THRESHOLD_RATIO"],
        "PRECISION()(uint256)": "1000000000000000000",
        "isGroupMember(uint256,uint256)(bool)": "false",
        "currentPhase()(uint256)": "1",
    }


def fake_tool(tool, args):
    data = json.loads(Path(os.environ["MOCK_DATA"]).read_text())
    with Path(os.environ["MOCK_LOG"]).open("a") as log:
        log.write(json.dumps([tool, *args]) + "\n")
    if tool == "osascript":
        print("test-password")
    elif tool == "cast":
        if args[0] == "chain-id":
            print(os.environ.get("RPC_CHAIN", data["chain_id"]))
        elif args[0] == "calldata":
            if args[1] not in (
                "ProposalNotFound(address,uint256)",
                "proposalExecutor(address,uint256)",
            ):
                raise AssertionError(args)
            if args[1] == "ProposalNotFound(address,uint256)":
                print(proposal_not_found_payload(args[2], int(args[3])))
            else:
                print("0xa8f63061" + f"{int(args[2], 16):064x}" + f"{int(args[3]):064x}")
        elif args[0] == "abi-encode":
            print("0x00")
        elif args[0] == "code":
            print("0x01")
        elif args[0] == "call":
            signature = args[2]
            if signature == "VOTE_ADDRESS()(address)" and args[1] == os.environ.get("BAD_MANAGER_VOTE"):
                print("0x" + "00" * 20)
                return 0
            if signature == "MINTER()(address)" and os.environ.get("BAD_ROOT_MINTER"):
                print("0x" + "00" * 20)
                return 0
            if (
                signature == "VOTE_ADDRESS()(address)"
                and args[1] == data["core"]["MINT_ADDRESS"]
                and os.environ.get("BAD_MINT_VOTE")
            ):
                print("0x" + "00" * 20)
                return 0
            if signature == "SUBMIT_ADDRESS()(address)" and args[1] == os.environ.get("BAD_MANAGER_SUBMIT"):
                print("0x" + "00" * 20)
                return 0
            if (
                signature == "GROUP_ACTION_EXECUTOR_ADDRESS()(address)"
                and args[1] == os.environ.get("BAD_ACTION_EXECUTOR")
            ):
                print("0x" + "00" * 20)
                return 0
            if (
                signature == "RECENT_ROUNDS()(uint256)"
                and args[1] == os.environ.get("BAD_RECENT_ROUNDS")
            ):
                print("0")
                return 0
            call_values = {
                "LOVE20_TOKEN_ADDRESS()(address)": data["core"]["LOVE20_TOKEN_ADDRESS"],
                "ORIGIN_PHASE_BLOCKS()(uint256)": "100",
                "SUBMIT_ADDRESS()(address)": data["core"]["SUBMIT_ADDRESS"],
                "VOTE_ADDRESS()(address)": data["core"]["VOTE_ADDRESS"],
                "MINT_ADDRESS()(address)": data["core"]["MINT_ADDRESS"],
                "MINTER()(address)": data["core"]["MINT_ADDRESS"],
                "STAKE_ADDRESS()(address)": data["core"]["STAKE_ADDRESS"],
                "LAUNCH_ADDRESS()(address)": data["core"]["LAUNCH_ADDRESS"],
                "MEMBER_NFT_ADDRESS()(address)": data["core"]["MEMBER_NFT_ADDRESS"],
                "PHASE_ADDRESS()(address)": data["core"]["PHASE_ADDRESS"],
                "MAX_NAME_LENGTH()(uint256)": "32",
                # 协议常量，21_check 只判非零；零值会让校验失败，触发一键部署的回滚分支。
                "MAX_CONTENT_LENGTH()(uint256)": "4096",
                "MAX_MENTIONED_SENDER_IDS()(uint256)": "32",
            }
            if signature == "isGroupMember(uint256,uint256)(bool)":
                if os.environ.get("BAD_GROUP_ACTION_METHOD"):
                    return 1
                if os.environ.get("BAD_GROUP_ACTION_EMPTY"):
                    print("true")
                    return 0
            if os.environ.get("MOCK_CHECK_OK"):
                call_values.update(check_ok_call_values(data))
            if signature == "TYPE_CODE()(string)":
                if args[1] == os.environ.get("BAD_MANAGER_TYPE_CODE"):
                    print('"xx"')
                else:
                    type_code = data["type_codes"][args[1]]
                    presentation_modes = os.environ.get("MOCK_TYPE_CODE_MODES")
                    if presentation_modes:
                        presentation = json.loads(presentation_modes).get(args[1])
                    else:
                        presentation = os.environ.get("MOCK_TYPE_CODE_MODE")
                    if presentation == "wrong-case":
                        print('"' + type_code.upper() + '"')
                    elif presentation == "missing-closing-quote":
                        print('"' + type_code)
                    elif presentation == "embedded-quote":
                        print('"' + type_code[0] + '"' + type_code[1:] + '"')
                    elif presentation == "extra-quotes":
                        print('""' + type_code + '""')
                    else:
                        print('"' + type_code + '"')
            elif signature in call_values:
                print(call_values[signature])
            elif '"forge", "script"' in Path(os.environ["MOCK_LOG"]).read_text():
                # 21_check 的其余 getter：返回零值让校验失败，触发一键部署的回滚分支。
                print("0x" + "00" * 20 if signature.endswith("(address)") else "0")
            else:
                raise AssertionError(args)
        else:
            raise AssertionError(args)
    elif tool == "mktemp":
        if "-d" in args:
            print(tempfile.mkdtemp(dir=os.environ["MOCK_TMP"]))
        else:
            fd, path = tempfile.mkstemp(dir=os.environ["MOCK_TMP"])
            os.close(fd)
            print(path)
    elif tool == "forge":
        if args[0] == "verify-contract":
            return 0
        if args[0] != "script":
            raise AssertionError(args)
        if "--password" in args:
            print("CREDENTIAL_IN_ARGV", file=sys.stderr)
        password_file = args[args.index("--password-file") + 1] if "--password-file" in args else None
        if not password_file or not Path(password_file).is_file() or not Path(password_file).read_text():
            print("PASSWORD_FILE_MISSING", file=sys.stderr)
        else:
            mode = stat.S_IMODE(os.stat(password_file).st_mode)
            print(f"PASSWORD_MODE={mode:o}", file=sys.stderr)
            print("PASSWORD_SHA=" + hashlib.sha256(Path(password_file).read_bytes()).hexdigest(),
                  file=sys.stderr)
        if os.environ.get("DEPLOY_FAIL"):
            return 1
        broadcast = os.environ.get("MOCK_BROADCAST")
        if broadcast and Path(broadcast).exists():
            artifact = json.loads(Path(broadcast).read_text())
            artifact["timestamp"] = 0 if os.environ.get("STALE_BROADCAST") else int(time.time() * 1000)
            Path(broadcast).write_text(json.dumps(artifact, indent=2))
        for field, value in data["addresses"].items():
            if field != os.environ.get("OMIT_ADDRESS"):
                print(field + "= " + value)
    else:
        raise AssertionError(args)
    return 0


# params.sh 是 core / action / group-chat / dex 四份逐字节相同的副本：每个仓都要能独立部署，
# 文件无法共享，只能靠这个常量防止漂移。改动该文件时四个仓一起改，并同步这四个常量。
PARAMS_SH_SHA256 = "b3a8f64dc87d9e823a364de92e3bc79144d246f1c1a861cdcf95616042b8f840"


def params_shared_copy() -> None:
    """params.sh 必须与四仓共享副本逐字节相同。"""
    repo = Path(__file__).resolve().parents[1]
    digest = hashlib.sha256((repo / "script/deploy/params.sh").read_bytes()).hexdigest()
    assert digest == PARAMS_SH_SHA256, (
        "script/deploy/params.sh 与四仓共享副本不一致（sha256 " + digest + "）；"
        "把同一个文件同步到 core / action / group-chat / dex"
    )


def params_loader_cases() -> None:
    """params.sh：1e 写法展开、行尾注释、引号内 # 保留、逗号项去空格。"""
    repo = Path(__file__).resolve().parents[1]
    cases = [
        ("A=1e17\n", "100000000000000000"),
        ("A=3e15  # 0.30%\n", "3000000000000000"),
        ("A=1_000\n", "1000"),
        ('A="a # b"\n', "a # b"),
        ("A=1e17, 4e17\n", "100000000000000000,400000000000000000"),
        ("A=x1e5y\n", "x1e5y"),
    ]
    with tempfile.TemporaryDirectory(prefix="params-loader-test-") as directory:
        path = Path(directory) / "case.params"
        for text, expected in cases:
            path.write_text(text)
            result = subprocess.run(
                ["bash", "-c", '. "$1"; params_load "$2"; printf "%s" "$A"',
                 "bash", str(repo / "script/deploy/params.sh"), str(path)],
                text=True, capture_output=True)
            assert result.returncode == 0, (text, result.stderr)
            assert result.stdout == expected, (text, result.stdout)

    # params_unset_all 的键集来自文件本身：文件定义的键必须被清掉，文件没定义的键不受影响。
    with tempfile.TemporaryDirectory(prefix="params-unset-test-") as directory:
        path = Path(directory) / "case.params"
        path.write_text("A=1\n")
        result = subprocess.run(
            ["bash", "-c",
             '. "$1"; A=inherited; B=inherited; params_unset_all "$2"; printf "%s|%s" "${A:-<unset>}" "${B:-<unset>}"',
             "bash", str(repo / "script/deploy/params.sh"), str(path)],
            text=True, capture_output=True)
        assert result.returncode == 0, (result.stderr,)
        assert result.stdout == "<unset>|inherited", result.stdout


def params_unset_coverage() -> None:
    """每个 source params.sh 的部署脚本都必须在首次 params_load 之前清掉继承值，
    且 params_unset_all 的入参必须覆盖 params_load 读到的每个文件。"""
    repo = Path(__file__).resolve().parents[1]
    scripts = sorted((repo / "script/deploy").glob("*.sh"))
    assert scripts
    for script in scripts:
        text = script.read_text()
        if 'source "$SCRIPT_DIR/params.sh"' not in text:
            continue
        # 只看代码行：注释里出现同名字符串会让下面两条断言一起误通过。
        code = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
        assert "params_unset_all " in code, script
        assert code.index("params_unset_all ") < code.index("params_load "), script
        # 续行先拼回一行，否则只看得到首个参数。
        joined = code.replace("\\\n", " ")
        statement = re.search(r"params_unset_all(.*)", joined).group(1).split("\n")[0]
        unset_files = set(re.findall(r'"([^"]+)"', statement))
        load_files = set(re.findall(r'params_load\s+"([^"]+)"', joined))
        assert not load_files - unset_files, (script, load_files - unset_files)


def _params_required_pairs(text: str) -> set:
    """脚本里 params_require_keys/values 声明的 (params 文件名, 键)。"""
    code = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
    joined = code.replace("\\\n", " ")
    pairs = set()
    for match in re.finditer(r'params_require_(?:keys|values)\s+"[^"]*/([^"/]+)"([^\n]*)', joined):
        # 只看大写键名：尾部还有 `|| exit 1`。
        pairs.update((match.group(1), key) for key in re.findall(r"\b[A-Z][A-Z0-9_]*\b", match.group(2)))
    return pairs


def _params_loaded_files(text: str) -> set:
    """脚本里 params_load 读取的 params 文件名。"""
    code = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
    return set(re.findall(r'params_load\s+"[^"]*/([^"/]+)"', code))


def params_required_consistency() -> None:
    """必填键在调用点声明，没有中心键表：读取同一 params 文件的每个步骤必须声明同一组键。

    11/21/31 各自独立执行，谁都可以单独补一个 params_require_*；漏一处会让该步骤在缺键时
    拿空串继续、而另外两步仍然失败——半红半绿最难定位。
    """
    repo = Path(__file__).resolve().parents[1]
    deploy = repo / "script/deploy"
    assert not (deploy / "params-required.sh").exists(), (
        "必填键在调用点用 params_require_keys/values 声明，不再单设 params-required.sh")
    loaded = {}
    required = {}
    for script in sorted(deploy.glob("*.sh")):
        text = script.read_text()
        if 'source "$SCRIPT_DIR/params.sh"' not in text:
            continue
        for name in _params_loaded_files(text):
            loaded.setdefault(name, set()).add(script.name)
        for pair in _params_required_pairs(text):
            required.setdefault(pair, set()).add(script.name)
    for (file_name, key), scripts in sorted(required.items()):
        missing = loaded.get(file_name, set()) - scripts
        assert not missing, (file_name, key, sorted(missing))


def verifier_skip_never_production() -> None:
    """生产链不能出现在跳过列表：验证默认开启，跳过必须显式且只针对没有浏览器的链。"""
    profile = Path(__file__).resolve().parents[1] / "script/network/verifier.params"
    assert profile.is_file(), "script/network/verifier.params 缺失"
    text = profile.read_text()
    url = re.search(r"^ETHERSCAN_VERIFIER_URL=(.*)$", text, re.MULTILINE)
    skip = re.search(r"^VERIFY_SKIP_CHAIN_IDS=(.*)$", text, re.MULTILINE)
    assert url and url.group(1).strip(), (profile, "ETHERSCAN_VERIFIER_URL 为空")
    assert skip, (profile, "缺少 VERIFY_SKIP_CHAIN_IDS")
    skipped = {item.strip() for item in skip.group(1).split(",") if item.strip()}
    assert not skipped & {"56", "97"}, (profile, sorted(skipped))


def _parse_params_file(path: Path) -> dict[str, str]:
    values = {}
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        key, value = line.split("=", 1)
        assert key not in values, (path, key)
        values[key] = value
    return values


def anvil_address_generator_fixture() -> None:
    """Exercise the new generator contract with a self-contained simulated export."""
    repo = Path(__file__).resolve().parents[1]
    profile = repo / "script/network/anvil31337_dev"
    actual_files = {path.name for path in profile.glob("addresses.*.params")}
    assert actual_files == set(ANVIL_ADDRESS_FILES), (actual_files, ANVIL_ADDRESS_FILES)

    action = {**ANVIL_ACTION_EXECUTOR_ADDRESSES, **ANVIL_ACTION_LIBRARY_ADDRESSES}
    assert set(ANVIL_ACTION_EXECUTOR_ADDRESSES) == {
        "LP_EXECUTOR_ADDRESS",
        "GROUP_MANAGER_ADDRESS",
        "GROUP_MEMBER_RELATION_ADDRESS",
        "GROUP_ACTION_EXECUTOR_ADDRESS",
        "GROUP_SERVICE_EXECUTOR_ADDRESS",
    }
    assert set(ANVIL_ACTION_LIBRARY_ADDRESSES) == {
        "GROUP_ACTION_JOIN_LIBRARY_ADDRESS",
        "GROUP_ACTION_MANAGER_LIBRARY_ADDRESS",
        "GROUP_ACTION_REWARDS_LIBRARY_ADDRESS",
        "GROUP_ACTION_VERIFY_LIBRARY_ADDRESS",
        "GROUP_SERVICE_MEMBER_REWARDS_LIBRARY_ADDRESS",
        "GROUP_SERVICE_PARTNERS_LIBRARY_ADDRESS",
    }
    assert set(ANVIL_GROUP_CHAT_ADDRESSES) == set(ADDRESS_FIELDS)
    assert (
        ANVIL_GROUP_CHAT_ADDRESSES["GROUP_ACTION_MAIN_MANAGER_ADDRESS"]
        != ANVIL_GROUP_CHAT_ADDRESSES["GROUP_ACTION_GOV_MANAGER_ADDRESS"]
    )

    addresses = {**ANVIL_CORE_ADDRESSES, **action, **ANVIL_GROUP_CHAT_ADDRESSES}
    assert len(set(addresses.values())) == len(addresses)
    deployment = {
        "network": "anvil31337_dev",
        "chainId": 31337,
        "addresses": addresses,
    }
    generator = repo / "script/network/sync-anvil-addresses.py"

    with tempfile.TemporaryDirectory(prefix="group-chat-address-generator-test-") as directory:
        root = Path(directory)

        def render(deployment_path: Path, output_dir: Path, *, check=False):
            command = [
                sys.executable,
                str(generator),
                "--deployment",
                str(deployment_path),
                "--output-dir",
                str(output_dir),
            ]
            if check:
                command.append("--check")
            return subprocess.run(command, text=True, capture_output=True)

        deployment_path = root / "anvil31337_dev.json"
        output_dir = root / "generated"
        deployment_path.write_text(json.dumps(deployment))

        result = render(deployment_path, output_dir)
        assert result.returncode == 0, (result.stdout, result.stderr)
        first_render = {
            filename: (output_dir / filename).read_bytes()
            for filename in ANVIL_ADDRESS_FILES
        }
        assert set(first_render) == set(ANVIL_ADDRESS_FILES)

        result = render(deployment_path, output_dir)
        assert result.returncode == 0, (result.stdout, result.stderr)
        second_render = {
            filename: (output_dir / filename).read_bytes()
            for filename in ANVIL_ADDRESS_FILES
        }
        assert second_render == first_render

        generated_core = _parse_params_file(output_dir / "addresses.core.params")
        generated_action = _parse_params_file(output_dir / "addresses.action.params")
        generated_group_chat = _parse_params_file(output_dir / "addresses.group-chat.params")
        assert generated_core == ANVIL_CORE_ADDRESSES, generated_core
        assert list(generated_core) == list(ANVIL_CORE_ADDRESSES)
        assert generated_action == action, generated_action
        assert list(generated_action) == list(action)
        assert generated_group_chat == ANVIL_GROUP_CHAT_ADDRESSES, generated_group_chat
        assert list(generated_group_chat) == list(ANVIL_GROUP_CHAT_ADDRESSES)
        assert "ACTION_TARGET_ADDRESS" not in generated_action
        assert "GROUP_ACTION_CHAT_MANAGER_ADDRESS" not in generated_group_chat

        result = render(deployment_path, output_dir, check=True)
        assert result.returncode == 0, (result.stdout, result.stderr)

        missing_key = dict(addresses)
        missing_key.pop("GROUP_ACTION_MAIN_MANAGER_ADDRESS")
        bad_inputs = [
            (
                "wrong-network",
                {**deployment, "network": "wrong-network"},
                "is not the anvil31337_dev chain 31337 deployment",
            ),
            (
                "missing-addresses",
                {"network": "anvil31337_dev", "chainId": 31337},
                "has no addresses object",
            ),
            (
                "missing-required-address",
                {**deployment, "addresses": missing_key},
                "is missing addresses: GROUP_ACTION_MAIN_MANAGER_ADDRESS",
            ),
        ]
        for index, (name, payload, expected_error) in enumerate(bad_inputs):
            bad_input = root / f"{name}.json"
            bad_output = root / f"{name}-output"
            bad_input.write_text(json.dumps(payload))
            result = render(bad_input, bad_output)
            assert result.returncode != 0, (index, name, result.stdout, result.stderr)
            assert expected_error in result.stderr, (name, result.stdout, result.stderr)
            assert not bad_output.exists(), (name, bad_output)

        stale_file = output_dir / "addresses.group-chat.params"
        stale_file.write_text(stale_file.read_text() + "# stale\n")
        result = render(deployment_path, output_dir, check=True)
        assert result.returncode != 0, (result.stdout, result.stderr)
        assert "address files are stale:" in result.stdout, result.stdout
        assert str(stale_file) in result.stdout, result.stdout


def main():
    params_shared_copy()
    params_loader_cases()
    params_unset_coverage()
    params_required_consistency()
    verifier_skip_never_production()
    group_chat = Path(__file__).resolve().parents[1]
    rpc_server = MockRpcServer(("127.0.0.1", 0), MockRpcHandler)
    rpc_thread = threading.Thread(target=rpc_server.serve_forever, daemon=True)
    rpc_thread.start()
    rpc_url = f"http://127.0.0.1:{rpc_server.server_port}"
    with tempfile.TemporaryDirectory(prefix="group-chat-deploy-test-") as directory:
        root = Path(directory)
        deploy = root / "script/deploy"
        shutil.copytree(group_chat / "script/deploy", deploy)
        network = root / "script/network/test"
        network.mkdir(parents=True)
        bin_dir = root / "bin"
        bin_dir.mkdir()
        for tool in ("cast", "forge", "osascript", "mktemp"):
            stub = bin_dir / tool
            stub.write_text("#!/bin/sh\nexec " + shlex.quote(sys.executable) + " "
                            + shlex.quote(str(Path(__file__).resolve())) + " --fake " + tool + ' "$@"\n')
            stub.chmod(0o755)
        addresses = {field: f"0x{index + 10:040x}" for index, field in enumerate(ADDRESS_FIELDS)}
        data_path, log_path = root / "rpc.json", root / "calls.log"
        tmp_dir = root / "tmp"
        tmp_dir.mkdir()
        data_path.write_text(
            json.dumps({
                "chain_id": "31337",
                "addresses": addresses,
                "core": CORE_ADDRESSES,
                "type_codes": {addresses[field]: code for field, code in MANAGER_TYPE_CODES.items()},
            }))
        network.joinpath("network.params").write_text(f"CHAIN_ID=31337\nRPC_URL={rpc_url}\n")
        network.parent.joinpath("verifier.params").write_text(
            "ETHERSCAN_VERIFIER_URL=https://api.etherscan.io/v2/api\nVERIFY_SKIP_CHAIN_IDS=31337\n")
        network.joinpath("addresses.core.params").write_text(
            "".join(f"{field}={value}\n" for field, value in CORE_ADDRESSES.items()))
        network.joinpath("addresses.action.params").write_text(
            "".join(f"{field}={value}\n" for field, value in ACTION_ADDRESSES.items()))
        network.joinpath("group-chat.params").write_text(
            "".join(f"{field}={value}\n" for field, value in GROUP_CHAT_PARAMS.items())
            + "GROUP_CHAT_BEFORE_POST_PLUGIN_ADDRESS=0x" + "0" * 40 + "\n"
            + "GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS=0x" + "0" * 40 + "\n")
        saved = network / "addresses.group-chat.params"
        broadcast = root / "broadcast/DeployGroupChat.s.sol/31337/run-latest.json"
        broadcast.parent.mkdir(parents=True)
        broadcast.write_text(json.dumps({"timestamp": 0}, indent=2))
        base = {"PATH": str(bin_dir) + os.pathsep + os.environ["PATH"], "MOCK_DATA": str(data_path),
                "MOCK_LOG": str(log_path), "MOCK_BROADCAST": str(broadcast), "MOCK_TMP": str(tmp_dir)}
        checks = 0

        def write_account(password_line=""):
            network.joinpath(".account").write_text(
                "KEYSTORE_ACCOUNT=test-keystore\nACCOUNT_ADDRESS=0x" + "f5" * 20 + "\n" + password_line)

        def run(script, success=True, args=("test",), **extra):
            nonlocal checks
            log_path.write_text("")
            expected_revert = proposal_not_found_payload(CORE_ADDRESSES["LOVE20_TOKEN_ADDRESS"])
            probe_mode = extra.get("BAD_SUBMIT_PROBE", "exact")
            rpc_error = {
                "code": 3,
                "message": (
                    "SERVER_DIAGNOSTIC_MUST_NOT_LEAK; "
                    "execution reverted: custom error 0x8e1a32af: "
                    + expected_revert[10:]
                ),
            }
            rpc_server.response_status = 200
            rpc_server.response_location = None
            if probe_mode == "exact":
                rpc_error["data"] = expected_revert
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": rpc_error,
                }
            elif probe_mode == "wrong-data":
                rpc_error["data"] = "0xdeadbeef"
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": rpc_error,
                }
            elif probe_mode == "empty-data":
                rpc_error["data"] = "0x"
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": rpc_error,
                }
            elif probe_mode == "missing-data":
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": rpc_error,
                }
            elif probe_mode == "message-only-data":
                rpc_error["message"] += f", data: {expected_revert}"
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": rpc_error,
                }
            elif probe_mode == "success":
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "result": "0x" + "00" * 64,
                }
            elif probe_mode == "invalid-jsonrpc":
                rpc_server.response_body = {
                    "jsonrpc": "1.0",
                    "id": 1,
                    "error": {**rpc_error, "data": expected_revert},
                }
            elif probe_mode == "string-id":
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": "1",
                    "error": {**rpc_error, "data": expected_revert},
                }
            elif probe_mode == "mismatched-id":
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 2,
                    "error": {**rpc_error, "data": expected_revert},
                }
            elif probe_mode == "result-and-error":
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "result": "0x" + "00" * 64,
                    "error": {**rpc_error, "data": expected_revert},
                }
            elif probe_mode == "noninteger-code":
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": {
                        **rpc_error,
                        "code": "3",
                        "data": expected_revert,
                    },
                }
            elif probe_mode == "boolean-code":
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": {
                        **rpc_error,
                        "code": True,
                        "data": expected_revert,
                    },
                }
            elif probe_mode == "redirect":
                rpc_server.response_status = 302
                rpc_server.response_location = "/redirect-target"
                rpc_server.response_body = {}
            elif probe_mode == "http-bad-status":
                rpc_server.response_status = 400
                rpc_server.response_body = {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "error": {**rpc_error, "data": expected_revert},
                }
            else:
                raise AssertionError(probe_mode)
            rpc_server.requests.clear()
            try:
                result = subprocess.run(
                    ["bash", str(deploy / script), *args],
                    env={**base, **extra},
                    text=True,
                    capture_output=True,
                    timeout=30,
                )
            except subprocess.TimeoutExpired as error:
                raise AssertionError(
                    f"{script} exceeded 30 seconds ({extra or 'default environment'})"
                ) from error
            assert (result.returncode == 0) == success, (script, extra, result.stdout, result.stderr)
            output = result.stdout + result.stderr
            assert SECRET_PASSWORD not in output
            for marker in ("CREDENTIAL_IN_ARGV", "PASSWORD_FILE_MISSING"):
                assert marker not in output, (marker, output)
            log = [json.loads(line) for line in log_path.read_text().splitlines()]
            for call in log:
                if call[:2] == ["forge", "script"] and "--password-file" in call:
                    assert not Path(call[call.index("--password-file") + 1]).exists(), call
            checks += 1
            return result, log

        def forge_script_call(log):
            return next(call for call in log if call[:2] == ["forge", "script"])

        def kept_log_from(output):
            assert "Deployment log:" in output, output
            path = Path(output.split("Deployment log:", 1)[1].splitlines()[0].strip())
            assert path.exists(), path
            return path

        def assert_success_writes_all():
            write_account()
            result, log = run("11_deploy.sh")
            command = forge_script_call(log)
            assert "--password-file" in command and "--password" not in command, command
            output = result.stdout + result.stderr
            assert "PASSWORD_MODE=600" in output, output
            assert "PASSWORD_SHA=" + hashlib.sha256(b"test-password").hexdigest() in output, output
            assert len([call for call in log if call[0] == "osascript"]) == 1, log
            # 部署期静态校验（依赖绑定、名称空间、参数范围）在 DeployGroupChat.s.sol 的广播前阶段，
            # 11_deploy.sh 不再重复 cast 校验。
            assert not any(call[:2] == ["cast", "call"] for call in log), log
            text = saved.read_text()
            assert all(field + "=" + value in text for field, value in addresses.items()), text
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_account_password():
            write_account("KEYSTORE_PASSWORD=" + SECRET_PASSWORD + "\n")
            result, log = run("11_deploy.sh")
            output = result.stdout + result.stderr
            assert "PASSWORD_SHA=" + hashlib.sha256(SECRET_PASSWORD.encode()).hexdigest() in output, output
            assert not any(call[0] == "osascript" for call in log), log
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_empty_password_prompts():
            write_account("KEYSTORE_PASSWORD=\n")
            result, log = run("11_deploy.sh")
            output = result.stdout + result.stderr
            assert "PASSWORD_SHA=" + hashlib.sha256(b"test-password").hexdigest() in output, output
            assert len([call for call in log if call[0] == "osascript"]) == 1, log

        def assert_pre_broadcast_failure_is_quiet():
            saved.write_text("# previous deployment\n")
            params = network / "group-chat.params"
            params_text = params.read_text()
            params.unlink()
            try:
                result, log = run("11_deploy.sh", False)
            finally:
                params.write_text(params_text)
            output = result.stdout + result.stderr
            assert "Missing required configuration" in output, output
            assert "contracts may already be on chain" not in output, output
            assert "Deployment log:" not in output, output
            assert not any(call[:2] == ["forge", "script"] for call in log), log
            assert saved.read_text() == "# previous deployment\n"
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_broadcast_failure_keeps_log():
            saved.write_text("# previous deployment\n")
            result, _ = run("11_deploy.sh", False, DEPLOY_FAIL="1")
            output = result.stdout + result.stderr
            assert "contracts may already be on chain" in output, output
            kept = kept_log_from(output)
            assert list(tmp_dir.iterdir()) == [kept], (list(tmp_dir.iterdir()), kept)
            assert saved.read_text() == "# previous deployment\n"
            kept.unlink()

        def assert_address_omission_keeps_log():
            saved.write_text("# previous deployment\n")
            result, _ = run("11_deploy.sh", False, OMIT_ADDRESS="GROUP_CHAT_ADDRESS")
            output = result.stdout + result.stderr
            assert "GROUP_CHAT_ADDRESS" in output, output
            assert "contracts may already be on chain" in output, output
            kept = kept_log_from(output)
            assert list(tmp_dir.iterdir()) == [kept], (list(tmp_dir.iterdir()), kept)
            assert saved.read_text() == "# previous deployment\n"
            kept.unlink()

        def assert_one_click_backup_cleanup():
            saved.write_text("# previous deployment\n")
            params = network / "group-chat.params"
            params_text = params.read_text()
            params.unlink()
            try:
                result, log = run("one_click_deploy.sh", False)
            finally:
                params.write_text(params_text)
            assert saved.read_text() == "# previous deployment\n"
            assert not any(call[:2] == ["forge", "script"] for call in log), log
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_one_click_broadcast_failure_cleanup():
            saved.write_text("# previous deployment\n")
            result, _ = run("one_click_deploy.sh", False, DEPLOY_FAIL="1")
            output = result.stdout + result.stderr
            kept = kept_log_from(output)
            assert list(tmp_dir.iterdir()) == [kept], (list(tmp_dir.iterdir()), kept)
            assert saved.read_text() == "# previous deployment\n"
            kept.unlink()

        def assert_address_file_write_failure_is_atomic():
            saved.write_text("# previous deployment\n")
            network.chmod(0o555)
            try:
                result, _ = run("11_deploy.sh", False)
            finally:
                network.chmod(0o755)
            output = result.stdout + result.stderr
            assert "contracts may already be on chain" in output, output
            assert saved.read_text() == "# previous deployment\n"
            kept = kept_log_from(output)
            kept.unlink()
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_stale_address_temp_cleanup():
            saved.write_text("# previous deployment\n")
            stale = network / ".addresses.group-chat.params.999"
            stale.write_text("partial")
            params = network / "group-chat.params"
            params_text = params.read_text()
            params.unlink()
            try:
                run("11_deploy.sh", False)
            finally:
                params.write_text(params_text)
            assert not stale.exists(), stale
            assert saved.read_text() == "# previous deployment\n"
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_one_click_check_failure_recovery():
            saved.write_text("# previous deployment\n")
            # 21_check 的其余 getter 在假工具里返回零值，制造校验失败以触发回滚分支。
            result, _ = run("one_click_deploy.sh", False)
            output = result.stdout + result.stderr
            assert "New deployment addresses" in output, output
            assert "GROUP_CHAT_ADDRESS=" in output, output
            assert "Broadcast artifact:" in output, output
            assert "The previously saved addresses were restored." in output, output
            for field, code in MANAGER_TYPE_CODES.items():
                assert f"{field}: TYPE_CODE '{code}' fits MAX_NAME_LENGTH" in output, output
            assert saved.read_text() == "# previous deployment\n"
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_one_click_check_failure_without_old_file():
            saved.unlink(missing_ok=True)
            result, _ = run("one_click_deploy.sh", False)
            output = result.stdout + result.stderr
            assert "New deployment addresses" in output, output
            assert "No previous address file existed; the new address file was removed." in output, output
            assert not saved.exists()
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_one_click_success():
            # 21_check 的通过路径此前从未被执行过：假 cast 对未列举的 getter 一律返回零值，
            # 13 个用例只能证明"失败会回滚"，不能证明"校验通过"这条安全网本身能通。
            write_account()
            saved.write_text("# previous deployment\n")
            result, log = run("one_click_deploy.sh", True, MOCK_CHECK_OK="1")
            output = result.stdout + result.stderr
            assert "✓ All parameter checks passed" in output, output
            assert "✓ Deployment completed" in output, output
            for field in MANAGER_TYPE_CODES:
                assert any(
                    call[:4] == ["cast", "call", addresses[field], "VOTE_ADDRESS()(address)"]
                    for call in log
                ), log
            for field in ACTION_MANAGER_FIELDS:
                assert any(
                    call[:4] == [
                        "cast",
                        "call",
                        addresses[field],
                        "SUBMIT_ADDRESS()(address)",
                    ]
                    for call in log
                ), log
            saved_text = saved.read_text()
            assert "# previous deployment" not in saved_text, saved_text
            for field in ADDRESS_FIELDS:
                assert f"{field}=" in saved_text, (field, saved_text)
            assert not list(tmp_dir.iterdir()), list(tmp_dir.iterdir())

        def assert_manager_vote_binding_failure():
            for field in MANAGER_TYPE_CODES:
                result, _ = run(
                    "21_check.sh",
                    False,
                    MOCK_CHECK_OK="1",
                    BAD_MANAGER_VOTE=addresses[field],
                )
                output = result.stdout + result.stderr
                assert f"{field}: VOTE_ADDRESS" in output, (field, output)

        def assert_root_vote_binding_failures():
            result, _ = run(
                "21_check.sh",
                False,
                MOCK_CHECK_OK="1",
                BAD_ROOT_MINTER="1",
            )
            output = result.stdout + result.stderr
            assert "LOVE20Token: MINTER == Launch.MINT_ADDRESS" in output, output

            result, _ = run(
                "21_check.sh",
                False,
                MOCK_CHECK_OK="1",
                BAD_MINT_VOTE="1",
            )
            output = result.stdout + result.stderr
            assert "Mint: VOTE_ADDRESS" in output, output

        def assert_exact_type_code_presentation():
            presentation_modes = {
                "TOKEN_MAIN_MANAGER_ADDRESS": "wrong-case",
                "TOKEN_GOV_MANAGER_ADDRESS": "missing-closing-quote",
                "GROUP_ACTION_MAIN_MANAGER_ADDRESS": "embedded-quote",
                "GROUP_ACTION_GOV_MANAGER_ADDRESS": "extra-quotes",
            }
            result, _ = run(
                "21_check.sh",
                False,
                MOCK_CHECK_OK="1",
                MOCK_TYPE_CODE_MODES=json.dumps({
                    addresses[field]: presentation
                    for field, presentation in presentation_modes.items()
                }),
            )
            output = result.stdout + result.stderr
            for field, presentation in presentation_modes.items():
                code = MANAGER_TYPE_CODES[field]
                if presentation == "wrong-case":
                    actual = f'"{code.upper()}"'
                elif presentation == "missing-closing-quote":
                    actual = f'"{code}'
                elif presentation == "embedded-quote":
                    actual = f'"{code[0]}"{code[1:]}"'
                else:
                    actual = f'""{code}""'
                assert f"{field}: TYPE_CODE" in output, (presentation, field, output)
                assert f'Expected: "{code}"' in output, (presentation, field, output)
                assert f"Actual:   {actual}" in output, (presentation, field, output)
                assert "TYPE_CODE unavailable or malformed" in output, (presentation, output)

        def assert_group_action_binding_failures():
            for field in ACTION_MANAGER_FIELDS:
                result, _ = run(
                    "21_check.sh",
                    False,
                    MOCK_CHECK_OK="1",
                    BAD_MANAGER_SUBMIT=addresses[field],
                )
                output = result.stdout + result.stderr
                assert f"{field}: SUBMIT_ADDRESS" in output, (field, output)

                result, _ = run(
                    "21_check.sh",
                    False,
                    MOCK_CHECK_OK="1",
                    BAD_RECENT_ROUNDS=addresses[field],
                )
                output = result.stdout + result.stderr
                assert f"{field}: RECENT_ROUNDS" in output, (field, output)

                result, _ = run(
                    "21_check.sh",
                    False,
                    MOCK_CHECK_OK="1",
                    BAD_MANAGER_TYPE_CODE=addresses[field],
                )
                output = result.stdout + result.stderr
                assert f"{field}: TYPE_CODE" in output, (field, output)

            result, _ = run(
                "21_check.sh",
                False,
                MOCK_CHECK_OK="1",
                BAD_ACTION_EXECUTOR=addresses["GROUP_JOIN_SCOPE_SOURCE_ADDRESS"],
            )
            output = result.stdout + result.stderr
            assert "GroupJoinScopeSource: GROUP_ACTION_EXECUTOR_ADDRESS" in output, output

            result, _ = run(
                "21_check.sh",
                False,
                MOCK_CHECK_OK="1",
                BAD_GROUP_ACTION_EMPTY="1",
            )
            output = result.stdout + result.stderr
            assert "GroupActionExecutor: isGroupMember(0,0) == false" in output, output
            result, _ = run(
                "21_check.sh",
                False,
                MOCK_CHECK_OK="1",
                BAD_GROUP_ACTION_METHOD="1",
            )
            output = result.stdout + result.stderr
            assert "GroupActionExecutor: isGroupMember(0,0) == false" in output, output
            assert "Actual:" in output, output

        def assert_submit_proposal_executor_probe():
            expected_revert = proposal_not_found_payload(CORE_ADDRESSES["LOVE20_TOKEN_ADDRESS"])
            assert len(bytes.fromhex(expected_revert[2:])) == 68, expected_revert
            result, log = run("21_check.sh", True, MOCK_CHECK_OK="1")
            output = result.stdout + result.stderr
            assert "Core Submit: proposalExecutor compatibility" in output, output
            assert len(rpc_server.requests) == 1, rpc_server.requests
            rpc_request = rpc_server.requests[0]["request"]
            assert rpc_request == {
                "jsonrpc": "2.0",
                "id": 1,
                "method": "eth_call",
                "params": [{
                    "to": CORE_ADDRESSES["SUBMIT_ADDRESS"],
                    "data": (
                        "0xa8f63061"
                        + f"{int(CORE_ADDRESSES['LOVE20_TOKEN_ADDRESS'], 16):064x}"
                        + f"{0:064x}"
                    ),
                }, "latest"],
            }, rpc_request
            probe_index = next(
                index
                for index, call in enumerate(log)
                if call[:3] == [
                    "cast",
                    "calldata",
                    "proposalExecutor(address,uint256)",
                ]
            )
            phase_index = next(
                index
                for index, call in enumerate(log)
                if call[:4] == [
                    "cast",
                    "call",
                    CORE_ADDRESSES["PHASE_ADDRESS"],
                    "ORIGIN_PHASE_BLOCKS()(uint256)",
                ]
            )
            assert probe_index < phase_index, (probe_index, phase_index)
            assert any(
                call[:3] == [
                    "cast",
                    "calldata",
                    "ProposalNotFound(address,uint256)",
                ]
                for call in log
            ), log

            for probe_mode, expected_message, actual_marker in (
                ("success", "call unexpectedly succeeded", None),
                ("message-only-data", "proposalExecutor compatibility mismatch", "<missing>"),
                ("missing-data", "proposalExecutor compatibility mismatch", "<missing>"),
                ("empty-data", "proposalExecutor compatibility mismatch", "<data-mismatch>"),
                ("wrong-data", "proposalExecutor compatibility mismatch", "<data-mismatch>"),
                ("invalid-jsonrpc", "proposalExecutor compatibility mismatch", "<invalid-response>"),
                ("string-id", "proposalExecutor compatibility mismatch", "<invalid-response>"),
                ("mismatched-id", "proposalExecutor compatibility mismatch", "<invalid-response>"),
                ("result-and-error", "proposalExecutor compatibility mismatch", "<invalid-response>"),
                ("noninteger-code", "proposalExecutor compatibility mismatch", "<invalid-response>"),
                ("boolean-code", "proposalExecutor compatibility mismatch", "<invalid-response>"),
                ("redirect", "probe failed", "<http-error>"),
                ("http-bad-status", "probe failed", "<http-error>"),
            ):
                print(f"  CHECK Submit probe: {probe_mode}", flush=True)
                result, _ = run(
                    "21_check.sh",
                    False,
                    MOCK_CHECK_OK="1",
                    BAD_SUBMIT_PROBE=probe_mode,
                )
                output = result.stdout + result.stderr
                assert expected_message in output, (probe_mode, output)
                if probe_mode != "success":
                    assert "Expected data: " + expected_revert in output, (probe_mode, output)
                if actual_marker is not None:
                    assert f"Actual data:   {actual_marker}" in output, (probe_mode, output)
                assert "SERVER_DIAGNOSTIC_MUST_NOT_LEAK" not in output, (probe_mode, output)
                assert rpc_url not in output, (probe_mode, output)
                assert len(rpc_server.requests) == 1, (probe_mode, rpc_server.requests)

        def assert_plugin_keys_required():
            # 插件槽位缺键即失败：不能把「没配」当成「未挂载」，否则拼错键名会静默部署出无插件的群。
            saved.write_text("# previous deployment\n")
            params = network / "group-chat.params"
            params_text = params.read_text()
            params.write_text("".join(line for line in params_text.splitlines(True)
                                      if not line.startswith("GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS=")))
            try:
                result, log = run("11_deploy.sh", False)
                output = result.stdout + result.stderr
                assert "GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS must be set" in output, output
                assert not any(call[:2] == ["forge", "script"] for call in log), log
                assert saved.read_text() == "# previous deployment\n"
                # 调用方环境里的同名变量不得补位：参数只认 group-chat.params。
                result, log = run("11_deploy.sh", False, GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS="0x" + "11" * 20)
                output = result.stdout + result.stderr
                assert "GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS must be set" in output, output
                assert not any(call[:2] == ["forge", "script"] for call in log), log
                assert saved.read_text() == "# previous deployment\n"
                # 键存在但值为空与缺键同罪：不能把空串留给 vm.envAddress 才报错。
                params.write_text("".join(
                    "GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS=\n"
                    if line.startswith("GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS=") else line
                    for line in params_text.splitlines(True)))
                result, log = run("11_deploy.sh", False)
                output = result.stdout + result.stderr
                assert "GROUP_CHAT_AFTER_POST_PLUGIN_ADDRESS must be set to a non-empty value" in output, output
                assert not any(call[:2] == ["forge", "script"] for call in log), log
                assert saved.read_text() == "# previous deployment\n"
            finally:
                params.write_text(params_text)

        def assert_private_verification_key():
            network.parent.joinpath("verifier.params").write_text(
                "ETHERSCAN_VERIFIER_URL=https://api.etherscan.io/v2/api\nVERIFY_SKIP_CHAIN_IDS=\n")
            write_account("ETHERSCAN_API_KEY=test-key\n")
            _, log = run("31_verify.sh")
            verify_calls = [call for call in log if call[:2] == ["forge", "verify-contract"]]
            assert len(verify_calls) == len(ADDRESS_FIELDS), verify_calls
            encoded = [call for call in log if call[:2] == ["cast", "abi-encode"]]
            token_manager_signature = "constructor(address,address,address,address)"
            token_manager_encodings = [
                call for call in encoded if call[2] == token_manager_signature
            ]
            assert len(token_manager_encodings) == 2, token_manager_encodings
            for encoding in token_manager_encodings:
                assert encoding[3:] == [
                    addresses["GROUP_CHAT_ADDRESS"],
                    addresses["GOV_VOTED_BAN_SOURCE_ADDRESS"],
                    "0x0000000000000000000000000000000000000000",
                    "0x0000000000000000000000000000000000000000",
                ], encoding
            action_manager_signature = "constructor(address,address,address,address,uint256)"
            action_manager_encodings = [
                call for call in encoded if call[2] == action_manager_signature
            ]
            assert len(action_manager_encodings) == 2, action_manager_encodings
            for encoding in action_manager_encodings:
                assert encoding[3:] == [
                    addresses["GROUP_CHAT_ADDRESS"],
                    addresses["GOV_VOTED_BAN_SOURCE_ADDRESS"],
                    "0x0000000000000000000000000000000000000000",
                    "0x0000000000000000000000000000000000000000",
                    GROUP_CHAT_PARAMS["GROUP_CHAT_ACTION_RECENT_ROUNDS"],
                ], encoding
            write_account()
            result, log = run("31_verify.sh", False, ETHERSCAN_API_KEY="inherited-key")
            assert "ETHERSCAN_API_KEY" in result.stderr, result.stderr
            assert not any(call[:2] == ["forge", "verify-contract"] for call in log), log
            network.joinpath(".account").unlink()
            network.parent.joinpath("verifier.params").write_text(
                "ETHERSCAN_VERIFIER_URL=https://api.etherscan.io/v2/api\nVERIFY_SKIP_CHAIN_IDS=31337\n")
            result, _ = run("31_verify.sh")
            assert "Skip" in result.stdout, result.stdout

        cases = [
            ("01 成功：12 键写盘、密码临时文件 600 且清理", assert_success_writes_all),
            ("02 .account 密码直接使用，不弹窗", assert_account_password),
            ("03 空密码仍只弹一次窗", assert_empty_password_prompts),
            ("04 广播前失败：不误报已上链、不留日志", assert_pre_broadcast_failure_is_quiet),
            ("05 广播失败：保留日志并打印路径", assert_broadcast_failure_keeps_log),
            ("06 广播后缺地址：保留日志、不写半截文件", assert_address_omission_keeps_log),
            ("07 一键入口：广播前失败清理备份文件", assert_one_click_backup_cleanup),
            ("08 一键入口：广播失败只保留日志，备份已清理", assert_one_click_broadcast_failure_cleanup),
            ("09 地址文件写失败不截断旧记录（临时文件 + mv）", assert_address_file_write_failure_is_atomic),
            ("10 上次异常退出遗留的地址临时文件在启动时清理", assert_stale_address_temp_cleanup),
            ("11 一键入口：21 失败时打印新地址并恢复旧记录", assert_one_click_check_failure_recovery),
            ("12 一键入口：21 失败且无旧文件时删除新文件", assert_one_click_check_failure_without_old_file),
            ("13 插件槽位缺键即失败，不按未挂载兜底", assert_plugin_keys_required),
            ("14 一键入口：21 校验通过时保留新地址并完成", assert_one_click_success),
            ("15 验证凭据只读 .account，本地跳过不需要凭据", assert_private_verification_key),
            ("16 21 校验每个 Manager 的实际 Vote 绑定", assert_manager_vote_binding_failure),
            ("17 21 校验两套 GroupAction Manager 的专属绑定", assert_group_action_binding_failures),
            ("18 21 按完整 typed revert 校验 Submit proposalExecutor ABI", assert_submit_proposal_executor_probe),
            ("19 21 精确校验 TYPE_CODE 字符串 presentation", assert_exact_type_code_presentation),
            ("20 21 校验根 Token MINTER 与派生 Vote", assert_root_vote_binding_failures),
        ]
        failed = 0
        for name, body in cases:
            try:
                body()
                print("PASS  " + name)
            except AssertionError as error:
                failed += 1
                print("FAIL  " + name + "\n      " + str(error).replace("\n", " | ")[:900])
        generator_failed = False
        try:
            anvil_address_generator_fixture()
            print("PASS  self-contained Anvil address generator fixture")
        except AssertionError as error:
            generator_failed = True
            print("FAIL  self-contained Anvil address generator fixture\n      "
                  + str(error).replace("\n", " | ")[:900])
        print(f"# {len(cases) - failed}/{len(cases)} cases passed")
        rpc_server.shutdown()
        rpc_server.server_close()
        rpc_thread.join()
        return 1 if failed or generator_failed else 0


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "--fake":
        sys.exit(fake_tool(sys.argv[2], sys.argv[3:]))
    sys.exit(main())
