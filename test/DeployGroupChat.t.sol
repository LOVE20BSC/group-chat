// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {DeployGroupChat} from "../script/deploy/DeployGroupChat.s.sol";
import {ExecutorMode, ISubmitErrors} from "@core/interfaces/ISubmit.sol";
import {GroupAdmin} from "../src/GroupAdmin.sol";
import {GroupChat} from "../src/GroupChat.sol";
import {IGroupActionChatManager} from "../src/interfaces/managers/IGroupActionChatManager.sol";
import {IManagerBase} from "../src/interfaces/managers/IManagerBase.sol";
import {ITokenScopeManagerBase} from "../src/interfaces/managers/ITokenScopeManagerBase.sol";
import {GroupActionGovManager} from "../src/managers/GroupActionGovManager.sol";
import {GroupActionMainManager} from "../src/managers/GroupActionMainManager.sol";
import {MockERC20Payment, MockLOVE20Group} from "./mocks/MockLOVE20Group.sol";
import {MockLOVE20Protocols} from "./mocks/MockLOVE20Protocols.sol";
import {MockPhase} from "./mocks/MockPhase.sol";
import {MockAfterPostCapturePlugin, MockBeforePostCapturePlugin} from "./mocks/MockPlugins.sol";
import {TestBase} from "./utils/TestBase.sol";

contract MockFiveGetterExecutor {
    address public immutable MEMBER_NFT_ADDRESS;
    address public immutable PHASE_ADDRESS;
    address public immutable STAKE_ADDRESS;
    address public immutable VOTE_ADDRESS;
    address public immutable SUBMIT_ADDRESS;

    constructor(
        address memberNFT,
        address phase,
        address stake,
        address vote,
        address submit
    ) {
        MEMBER_NFT_ADDRESS = memberNFT;
        PHASE_ADDRESS = phase;
        STAKE_ADDRESS = stake;
        VOTE_ADDRESS = vote;
        SUBMIT_ADDRESS = submit;
    }
}

contract CompatibleProposalExecutorSubmit {
    function proposalExecutor(
        address tokenAddress,
        uint256 proposalId
    )
        external
        pure
        returns (address, ExecutorMode)
    {
        revert ISubmitErrors.ProposalNotFound(tokenAddress, proposalId);
    }
}

contract LegacyProposalExecutorSubmit {
    function proposalExecutor(
        address,
        uint256
    ) external pure returns (address) {
        return address(0);
    }
}

contract MissingProposalExecutorSubmit {}

contract DeployGroupChatHarness is DeployGroupChat {
    function deployForTest(
        Dependencies memory deps,
        CoreAddresses memory core,
        DeployConfig memory config
    )
        external
        returns (DeployedAddresses memory deployed)
    {
        _validateDependencies(deps, core);
        _validateConfig(deps, config);
        _deployCore(deps, config, deployed);
        _deployManagers(deps, config, deployed);
        _validateDeployment(deps, core, config, deployed);
    }

    function validateDependenciesForTest(
        Dependencies memory deps,
        CoreAddresses memory core
    ) external view {
        _validateDependencies(deps, core);
    }

    function validateDeploymentForTest(
        Dependencies memory deps,
        CoreAddresses memory core,
        DeployConfig memory config,
        DeployedAddresses memory deployed
    ) external view {
        _validateDeployment(deps, core, config, deployed);
    }

    function validateActionManagerForTest(
        address manager,
        string calldata managerName,
        string calldata expectedTypeCode,
        Dependencies memory deps,
        CoreAddresses memory core,
        DeployConfig memory config,
        DeployedAddresses memory deployed
    ) external view {
        _validateActionManager(manager, managerName, expectedTypeCode, deps, core, config, deployed);
    }

    function longestTypeCodeBytesForTest() external pure returns (uint256) {
        return LONGEST_MANAGER_TYPE_CODE_BYTES;
    }

    function nameReservedBytesForTest() external pure returns (uint256) {
        return GROUP_NAME_SEPARATOR_BYTES + GROUP_NAME_RANDOM_HEX_LENGTH;
    }
}

contract DeployGroupChatTest is TestBase {
    function testT170_deployScriptBuildsAndValidatesTwelveContractGraph() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();

        DeployGroupChat.DeployedAddresses memory deployed =
            new DeployGroupChatHarness().deployForTest(
                _deps(memberNFT, phase, groupActionExecutor), _core(memberNFT, core), _config()
            );

        address[12] memory contracts = [
            deployed.groupAdmin,
            deployed.groupChat,
            deployed.groupChatBanList,
            deployed.adminBanSource,
            deployed.govVotedBanSource,
            deployed.groupMember,
            deployed.groupMemberScope,
            deployed.groupJoinScopeSource,
            deployed.tokenMainManager,
            deployed.tokenGovManager,
            deployed.groupActionMainManager,
            deployed.groupActionGovManager
        ];
        for (uint256 i = 0; i < contracts.length; i++) {
            assertTrue(contracts[i] != address(0));
        }

        address[2] memory actionManagers =
            [deployed.groupActionMainManager, deployed.groupActionGovManager];
        for (uint256 i = 0; i < actionManagers.length; i++) {
            assertEq(
                IGroupActionChatManager(actionManagers[i]).GROUP_ACTION_EXECUTOR_ADDRESS(),
                address(groupActionExecutor)
            );
            assertEq(
                IGroupActionChatManager(actionManagers[i]).RECENT_ROUNDS(),
                _config().actionRecentRounds
            );
            assertEq(IManagerBase(actionManagers[i]).STAKE_ADDRESS(), address(core));
            assertEq(IManagerBase(actionManagers[i]).PHASE_ADDRESS(), address(phase));
            assertEq(IManagerBase(actionManagers[i]).VOTE_ADDRESS(), address(core));
            assertEq(IGroupActionChatManager(actionManagers[i]).SUBMIT_ADDRESS(), address(core));
        }
    }

    // T171 is intentionally unused: test IDs are stable labels, never reused or renumbered.
    function testT172_deployScriptValidatesDependencyBindings() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();

        new DeployGroupChatHarness().validateDependenciesForTest(
            _deps(memberNFT, phase, groupActionExecutor), _core(memberNFT, core)
        );
    }

    function testT173_deployScriptRejectsCoreSubmitMismatch() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        MockLOVE20Protocols otherSubmit = new MockLOVE20Protocols();

        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        coreAddresses.submit = address(otherSubmit);

        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Vote.SUBMIT_ADDRESS mismatch"));
        harness.validateDependenciesForTest(_deps(memberNFT, phase, groupActionExecutor), coreAddresses);
    }

    function testT174_deployScriptRejectsNameSpaceBelowPreBroadcastBound() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        uint256 minNameLength = harness.longestTypeCodeBytesForTest() + harness.nameReservedBytesForTest();
        memberNFT.setMaxGroupNameLength(minNameLength - 1);
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);

        vm.expectRevert(
            abi.encodeWithSignature(
                "Error(string)", string.concat("MemberNFT MAX_NAME_LENGTH must be >= ", vm.toString(minNameLength))
            )
        );
        harness.deployForTest(deps, coreAddresses, _config());
    }

    function testT175_deployScriptRejectsBanThresholdAbovePrecision() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.DeployConfig memory config = _config();
        config.banThresholdRatio = 1e18 + 1;
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GROUP_CHAT_BAN_THRESHOLD_RATIO must be <= 1e18"));
        harness.deployForTest(deps, coreAddresses, config);
    }

    function testT176_deployScriptRejectsZeroMinSupportMultiplier() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.DeployConfig memory config = _config();
        config.minSupportToOpposeMultiplier = 0;
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert(
            abi.encodeWithSignature("Error(string)", "GROUP_CHAT_MIN_SUPPORT_TO_OPPOSE_MULTIPLIER must be > 0")
        );
        harness.deployForTest(deps, coreAddresses, config);
    }

    function testT177_deployScriptRejectsZeroRecentRounds() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.DeployConfig memory config = _config();
        config.actionRecentRounds = 0;
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GROUP_CHAT_ACTION_RECENT_ROUNDS must be > 0"));
        harness.deployForTest(deps, coreAddresses, config);
    }

    function testT178_deployScriptRejectsNonContractBeforePostPlugin() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.DeployConfig memory config = _config();
        config.beforePostPlugin = address(0x1234);
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert(abi.encodeWithSignature("Error(string)", "beforePostPlugin must be a contract"));
        harness.deployForTest(deps, coreAddresses, config);
    }

    function testT179_deployScriptRejectsChainMismatch() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.DeployConfig memory config = _config();
        config.chainId = block.chainid + 1;
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert("Chain ID mismatch");
        harness.deployForTest(deps, coreAddresses, config);
    }

    function testT181_deployScriptNameSpaceBoundMatchesTypeCodes() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();

        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        DeployGroupChat.DeployedAddresses memory deployed =
            harness.deployForTest(
                _deps(memberNFT, phase, groupActionExecutor), _core(memberNFT, core), _config()
            );

        address[4] memory managers = [
            deployed.tokenMainManager,
            deployed.tokenGovManager,
            deployed.groupActionMainManager,
            deployed.groupActionGovManager
        ];
        string[4] memory expectedTypeCodes = ["tm", "tg", "am", "ag"];
        uint256 longestTypeCode;
        for (uint256 i = 0; i < managers.length; i++) {
            uint256 typeCodeLength = bytes(IManagerBase(managers[i]).TYPE_CODE()).length;
            assertEq(IManagerBase(managers[i]).TYPE_CODE(), expectedTypeCodes[i]);
            if (typeCodeLength > longestTypeCode) {
                longestTypeCode = typeCodeLength;
            }
        }
        assertEq(harness.longestTypeCodeBytesForTest(), longestTypeCode);

        memberNFT.setMaxGroupNameLength(harness.longestTypeCodeBytesForTest() + harness.nameReservedBytesForTest());
        DeployGroupChat.DeployedAddresses memory redeployed =
            harness.deployForTest(
                _deps(memberNFT, phase, groupActionExecutor), _core(memberNFT, core), _config()
            );
        assertTrue(redeployed.groupActionMainManager != address(0));
        assertTrue(redeployed.groupActionGovManager != address(0));
    }

    function testT182_deployScriptRejectsZeroMaxAdminIds() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.DeployConfig memory config = _config();
        config.maxAdminIds = 0;
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GROUP_CHAT_MAX_ADMIN_IDS must be > 0"));
        harness.deployForTest(deps, coreAddresses, config);
    }

    function testT183_deployScriptRejectsNonContractAfterPostPlugin() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.DeployConfig memory config = _config();
        config.afterPostPlugin = address(0x1234);
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert(abi.encodeWithSignature("Error(string)", "afterPostPlugin must be a contract"));
        harness.deployForTest(deps, coreAddresses, config);
    }

    function testT184_deployScriptRejectsZeroOriginPhaseBlocks() public {
        MockLOVE20Group memberNFT = new MockLOVE20Group();
        MockPhase phase = new MockPhase(block.number + 50, 0);
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols groupActionExecutor = new MockLOVE20Protocols();
        _configure(memberNFT, phase, core, groupActionExecutor);
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Phase.ORIGIN_PHASE_BLOCKS must be > 0"));
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT185_deployScriptRejectsNonContractDependencies() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        address noCode = address(0xDEAD);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);

        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        deps.groupNft = noCode;
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "MemberNFT must be a deployed contract"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        deps = _deps(memberNFT, phase, groupActionExecutor);
        deps.phase = noCode;
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Phase must be a deployed contract"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        deps = _deps(memberNFT, phase, groupActionExecutor);
        deps.groupActionExecutor = noCode;
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GroupActionExecutor must be a deployed contract"));
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT186_deployScriptRejectsGroupActionExecutorBindings() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);

        groupActionExecutor.setMemberNFTAddress(address(0x1234));
        vm.expectRevert(
            abi.encodeWithSignature("Error(string)", "GroupActionExecutor.MEMBER_NFT_ADDRESS mismatch")
        );
        harness.validateDependenciesForTest(deps, coreAddresses);

        groupActionExecutor.setMemberNFTAddress(address(memberNFT));
        groupActionExecutor.setPhaseAddress(address(0x1234));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GroupActionExecutor.PHASE_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        groupActionExecutor.setPhaseAddress(address(phase));
        groupActionExecutor.setStakeAddress(address(0x1234));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GroupActionExecutor.STAKE_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        groupActionExecutor.setStakeAddress(address(core));
        groupActionExecutor.setVoteAddress(address(0x1234));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GroupActionExecutor.VOTE_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        groupActionExecutor.setVoteAddress(address(core));
        groupActionExecutor.setSubmitAddress(address(0x1234));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "GroupActionExecutor.SUBMIT_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        groupActionExecutor.setSubmitAddress(address(core));
        groupActionExecutor.setZeroMembership(true);
        vm.expectRevert(
            abi.encodeWithSignature("Error(string)", "GroupActionExecutor.isGroupMember(0,0) must be false")
        );
        harness.validateDependenciesForTest(deps, coreAddresses);

        deps.groupActionExecutor =
            address(new MockFiveGetterExecutor(address(memberNFT), address(phase), address(core), address(core), address(core)));
        vm.expectRevert(bytes(""));
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT187_deployScriptRejectsRootTokenMismatch() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);

        memberNFT.setMintPayment(address(0xDEAD), 0);
        vm.expectRevert(
            abi.encodeWithSignature("Error(string)", "MemberNFT.LOVE20_TOKEN_ADDRESS must be a contract")
        );
        harness.validateDependenciesForTest(deps, coreAddresses);

        memberNFT.setMintPayment(address(groupActionExecutor), 0);
        coreAddresses = _core(memberNFT, core);
        coreAddresses.love20 = address(0xBEEF);
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "MemberNFT root token mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT188_deployScriptRejectsCoreDerivedAddressMismatch() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        MockLOVE20Protocols otherCore = new MockLOVE20Protocols();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);

        core.setPhaseAddress(address(0x1234));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Vote.PHASE_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        core.setPhaseAddress(address(phase));
        core.setStakeAddress(address(otherCore));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Vote.STAKE_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        core.setStakeAddress(address(core));
        core.setLaunchAddress(address(otherCore));
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Stake.LAUNCH_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT189_deployScriptRejectsNonContractCoreDependencies() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        address noCode = address(0xDEAD);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);

        coreAddresses.submit = noCode;
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "SUBMIT_ADDRESS must be a contract"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        coreAddresses = _core(memberNFT, core);
        coreAddresses.vote = noCode;
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "VOTE_ADDRESS must be a contract"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        core.setStakeAddress(noCode);
        coreAddresses = _core(memberNFT, core);
        coreAddresses.stake = noCode;
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Vote.STAKE_ADDRESS must be a contract"));
        harness.validateDependenciesForTest(deps, coreAddresses);

        core.setStakeAddress(address(core));
        core.setLaunchAddress(noCode);
        coreAddresses = _core(memberNFT, core);
        coreAddresses.launch = noCode;
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Stake.LAUNCH_ADDRESS must be a contract"));
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT190_deployScriptRejectsStakePhaseMismatch() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        MockLOVE20Protocols stakeDouble = new MockLOVE20Protocols();
        stakeDouble.setPhaseAddress(address(0x1234));
        core.setStakeAddress(address(stakeDouble));

        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        coreAddresses.stake = address(stakeDouble);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        vm.expectRevert(abi.encodeWithSignature("Error(string)", "Stake.PHASE_ADDRESS mismatch"));
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT199_deployScriptRejectsRootMinterAndDerivedVoteMismatch() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        MockERC20Payment rootToken = MockERC20Payment(memberNFT.LOVE20_TOKEN_ADDRESS());
        MockLOVE20Protocols wrongMinter = new MockLOVE20Protocols();
        wrongMinter.setVoteAddress(address(core));

        rootToken.setMinter(address(wrongMinter));
        vm.expectRevert("LOVE20Token.MINTER mismatch");
        harness.validateDependenciesForTest(deps, coreAddresses);

        rootToken.setMinter(address(0xDEAD));
        vm.expectRevert("LOVE20Token.MINTER must be a contract");
        harness.validateDependenciesForTest(deps, coreAddresses);

        MockLOVE20Protocols wrongVote = new MockLOVE20Protocols();
        rootToken.setMinter(address(core));
        core.setVoteAddress(address(wrongVote));
        vm.expectRevert("Mint.VOTE_ADDRESS mismatch");
        harness.validateDependenciesForTest(deps, coreAddresses);
    }

    function testT191_deployScriptWiresPluginSlotsIntoEveryManager() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        MockBeforePostCapturePlugin beforePlugin = new MockBeforePostCapturePlugin();
        MockAfterPostCapturePlugin afterPlugin = new MockAfterPostCapturePlugin();
        DeployGroupChat.DeployConfig memory config = _config();
        config.beforePostPlugin = address(beforePlugin);
        config.afterPostPlugin = address(afterPlugin);

        DeployGroupChat.DeployedAddresses memory deployed =
            new DeployGroupChatHarness().deployForTest(
                _deps(memberNFT, phase, groupActionExecutor), _core(memberNFT, core), config
            );

        address[4] memory managers = [
            deployed.tokenMainManager,
            deployed.tokenGovManager,
            deployed.groupActionMainManager,
            deployed.groupActionGovManager
        ];
        for (uint256 i = 0; i < managers.length; i++) {
            assertEq(IManagerBase(managers[i]).BEFORE_POST_PLUGIN_ADDRESS(), address(beforePlugin));
            assertEq(IManagerBase(managers[i]).AFTER_POST_PLUGIN_ADDRESS(), address(afterPlugin));
            assertEq(IManagerBase(managers[i]).BAN_SOURCE_ADDRESS(), deployed.govVotedBanSource);
            assertEq(IManagerBase(managers[i]).GROUP_CHAT_ADDRESS(), deployed.groupChat);
        }
    }

    function testT192_managerNameBudgetMatchesDeployScriptFloor() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        uint256 scriptFloor = harness.longestTypeCodeBytesForTest() + harness.nameReservedBytesForTest();
        memberNFT.setMaxGroupNameLength(scriptFloor);

        DeployGroupChat.DeployedAddresses memory deployed =
            harness.deployForTest(
                _deps(memberNFT, phase, groupActionExecutor), _core(memberNFT, core), _config()
            );

        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol("AAA");
        uint256 groupId = ITokenScopeManagerBase(deployed.tokenMainManager).activate(address(token));

        string memory name = memberNFT.groupNameOf(groupId);
        assertEq(bytes(name).length, scriptFloor);
        _assertPrefix(name, "tm_");
        bytes memory nameBytes = bytes(name);
        for (uint256 i = 3; i < nameBytes.length; i++) {
            bytes1 char = nameBytes[i];
            assertTrue((char >= "0" && char <= "9") || (char >= "a" && char <= "f"));
        }
    }

    function testT193_managerExposesActualVoteAndSubmitBindings() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols vote,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        MockLOVE20Protocols submit = new MockLOVE20Protocols();
        vote.setSubmitAddress(address(submit));
        GroupChat chat = new GroupChat(address(new GroupAdmin(address(memberNFT), 20)), address(phase));

        IGroupActionChatManager[2] memory managers = [
            IGroupActionChatManager(
                address(
                    new GroupActionMainManager(
                        address(chat),
                        address(0),
                        address(0),
                        address(0),
                        address(groupActionExecutor),
                        3
                    )
                )
            ),
            IGroupActionChatManager(
                address(
                    new GroupActionGovManager(
                        address(chat),
                        address(0),
                        address(0),
                        address(0),
                        address(groupActionExecutor),
                        3
                    )
                )
            )
        ];

        for (uint256 i = 0; i < managers.length; i++) {
            assertEq(managers[i].VOTE_ADDRESS(), address(vote));
            assertEq(managers[i].SUBMIT_ADDRESS(), address(submit));
        }
    }

    function testT194_deployScriptAcceptsTypedProposalExecutorProbe() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        address compatibleSubmit = address(new CompatibleProposalExecutorSubmit());
        core.setSubmitAddress(compatibleSubmit);
        groupActionExecutor.setSubmitAddress(compatibleSubmit);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        coreAddresses.submit = compatibleSubmit;

        new DeployGroupChatHarness().validateDependenciesForTest(
            _deps(memberNFT, phase, groupActionExecutor), coreAddresses
        );
    }

    function testT195_deployScriptRejectsLegacyProposalExecutorAbi() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        address legacySubmit = address(new LegacyProposalExecutorSubmit());
        core.setSubmitAddress(legacySubmit);
        groupActionExecutor.setSubmitAddress(legacySubmit);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        coreAddresses.submit = legacySubmit;
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert("SUBMIT_ADDRESS proposalExecutor compatibility mismatch");
        harness.validateDependenciesForTest(_deps(memberNFT, phase, groupActionExecutor), coreAddresses);
    }

    function testT196_deployScriptRejectsMissingProposalExecutorAbi() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        address missingSubmit = address(new MissingProposalExecutorSubmit());
        core.setSubmitAddress(missingSubmit);
        groupActionExecutor.setSubmitAddress(missingSubmit);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        coreAddresses.submit = missingSubmit;
        DeployGroupChatHarness harness = new DeployGroupChatHarness();

        vm.expectRevert("SUBMIT_ADDRESS proposalExecutor compatibility mismatch");
        harness.validateDependenciesForTest(_deps(memberNFT, phase, groupActionExecutor), coreAddresses);
    }

    function testT197_deployScriptRejectsEachActionManagerTypeCode() public {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        DeployGroupChat.Dependencies memory deps = _deps(memberNFT, phase, groupActionExecutor);
        DeployGroupChat.CoreAddresses memory coreAddresses = _core(memberNFT, core);
        DeployGroupChat.DeployConfig memory config = _config();
        DeployGroupChatHarness harness = new DeployGroupChatHarness();
        DeployGroupChat.DeployedAddresses memory deployed =
            harness.deployForTest(deps, coreAddresses, config);
        address mainManager = deployed.groupActionMainManager;
        address govManager = deployed.groupActionGovManager;

        DeployGroupChat.DeployedAddresses memory invalid = deployed;
        invalid.groupActionMainManager = govManager;
        vm.expectRevert(
            abi.encodeWithSignature("Error(string)", "GROUP_ACTION_MAIN_MANAGER: TYPE_CODE mismatch")
        );
        harness.validateDeploymentForTest(deps, coreAddresses, config, invalid);

        invalid = deployed;
        invalid.groupActionMainManager = mainManager;
        invalid.groupActionGovManager = mainManager;
        vm.expectRevert(
            abi.encodeWithSignature("Error(string)", "GROUP_ACTION_GOV_MANAGER: TYPE_CODE mismatch")
        );
        harness.validateDeploymentForTest(deps, coreAddresses, config, invalid);
    }

    function testT198_deployScriptValidatesBothActionManagerBindings() public {
        ActionManagerTestFixture memory fixture = _actionManagerTestFixture();
        _validateActionManagerBinding(
            fixture, fixture.deployed.groupActionMainManager, "GROUP_ACTION_MAIN_MANAGER", "am"
        );
        _validateActionManagerBinding(
            fixture, fixture.deployed.groupActionGovManager, "GROUP_ACTION_GOV_MANAGER", "ag"
        );
    }

    function testT198A_deployScriptRejectsExecutorMismatchForBothActionManagers() public {
        ActionManagerTestFixture memory fixture = _actionManagerTestFixture();
        MockLOVE20Protocols wrongExecutor = new MockLOVE20Protocols();
        wrongExecutor.setVoteAddress(fixture.core.vote);
        {
            address manager =
                _newMainActionManager(fixture, address(wrongExecutor), fixture.config.actionRecentRounds);
            _expectActionExecutorMismatch(fixture, manager, "GROUP_ACTION_MAIN_MANAGER", "am");
        }
        {
            address manager =
                _newGovActionManager(fixture, address(wrongExecutor), fixture.config.actionRecentRounds);
            _expectActionExecutorMismatch(fixture, manager, "GROUP_ACTION_GOV_MANAGER", "ag");
        }
    }

    function testT198B_deployScriptRejectsRecentRoundsMismatchForBothActionManagers() public {
        ActionManagerTestFixture memory fixture = _actionManagerTestFixture();
        {
            address manager = _newMainActionManager(
                fixture,
                fixture.dependencies.groupActionExecutor,
                fixture.config.actionRecentRounds + 1
            );
            _expectRecentRoundsMismatch(fixture, manager, "GROUP_ACTION_MAIN_MANAGER", "am");
        }
        {
            address manager = _newGovActionManager(
                fixture,
                fixture.dependencies.groupActionExecutor,
                fixture.config.actionRecentRounds + 1
            );
            _expectRecentRoundsMismatch(fixture, manager, "GROUP_ACTION_GOV_MANAGER", "ag");
        }
    }

    function testT198C_deployScriptRejectsSubmitMismatchForBothActionManagers() public {
        ActionManagerTestFixture memory fixture = _actionManagerTestFixture();
        MockLOVE20Protocols wrongSubmitVote = new MockLOVE20Protocols();
        wrongSubmitVote.setSubmitAddress(address(0xBEEF));
        fixture.dependencies.phase = address(wrongSubmitVote);
        fixture.core.vote = address(wrongSubmitVote);
        fixture.core.stake = address(wrongSubmitVote);
        fixture.core.launch = address(wrongSubmitVote);
        MockLOVE20Protocols(fixture.dependencies.groupActionExecutor).setVoteAddress(address(wrongSubmitVote));
        {
            address manager = _newMainActionManager(
                fixture,
                fixture.dependencies.groupActionExecutor,
                fixture.config.actionRecentRounds
            );
            _expectSubmitMismatch(fixture, manager, "GROUP_ACTION_MAIN_MANAGER", "am");
        }
        {
            address manager = _newGovActionManager(
                fixture,
                fixture.dependencies.groupActionExecutor,
                fixture.config.actionRecentRounds
            );
            _expectSubmitMismatch(fixture, manager, "GROUP_ACTION_GOV_MANAGER", "ag");
        }
    }

    function _dependencies()
        internal
        returns (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        )
    {
        memberNFT = new MockLOVE20Group();
        phase = new MockPhase(block.number + 50, 100);
        core = new MockLOVE20Protocols();
        groupActionExecutor = new MockLOVE20Protocols();
        _configure(memberNFT, phase, core, groupActionExecutor);
    }

    function _configure(
        MockLOVE20Group memberNFT,
        MockPhase phase,
        MockLOVE20Protocols core,
        MockLOVE20Protocols groupActionExecutor
    ) internal {
        core.setMemberNFTAddress(address(memberNFT));
        core.setPhaseAddress(address(phase));
        core.setMintAddress(address(core));
        MockERC20Payment(memberNFT.LOVE20_TOKEN_ADDRESS()).setMinter(address(core));
        groupActionExecutor.setMemberNFTAddress(address(memberNFT));
        groupActionExecutor.setPhaseAddress(address(phase));
        groupActionExecutor.setSubmitAddress(address(core));
        groupActionExecutor.setVoteAddress(address(core));
        groupActionExecutor.setStakeAddress(address(core));
        groupActionExecutor.setLaunchAddress(address(core));
    }

    function _assertPrefix(
        string memory haystack,
        string memory prefix
    ) internal pure {
        bytes memory subject = bytes(haystack);
        bytes memory expected = bytes(prefix);
        assertTrue(subject.length >= expected.length);
        for (uint256 i = 0; i < expected.length; i++) {
            assertEq(uint256(uint8(subject[i])), uint256(uint8(expected[i])));
        }
    }

    struct ActionManagerTestFixture {
        DeployGroupChatHarness harness;
        DeployGroupChat.Dependencies dependencies;
        DeployGroupChat.CoreAddresses core;
        DeployGroupChat.DeployConfig config;
        DeployGroupChat.DeployedAddresses deployed;
    }

    function _actionManagerTestFixture() internal returns (ActionManagerTestFixture memory fixture) {
        (
            MockLOVE20Group memberNFT,
            MockPhase phase,
            MockLOVE20Protocols core,
            MockLOVE20Protocols groupActionExecutor
        ) = _dependencies();
        fixture.dependencies = _deps(memberNFT, phase, groupActionExecutor);
        fixture.core = _core(memberNFT, core);
        fixture.config = _config();
        fixture.harness = new DeployGroupChatHarness();
        fixture.deployed =
            fixture.harness.deployForTest(fixture.dependencies, fixture.core, fixture.config);
    }

    function _newMainActionManager(
        ActionManagerTestFixture memory fixture,
        address groupActionExecutorAddress,
        uint256 recentRounds
    ) internal returns (address) {
        return address(
            new GroupActionMainManager(
                fixture.deployed.groupChat,
                fixture.deployed.govVotedBanSource,
                fixture.config.beforePostPlugin,
                fixture.config.afterPostPlugin,
                groupActionExecutorAddress,
                recentRounds
            )
        );
    }

    function _newGovActionManager(
        ActionManagerTestFixture memory fixture,
        address groupActionExecutorAddress,
        uint256 recentRounds
    ) internal returns (address) {
        return address(
            new GroupActionGovManager(
                fixture.deployed.groupChat,
                fixture.deployed.govVotedBanSource,
                fixture.config.beforePostPlugin,
                fixture.config.afterPostPlugin,
                groupActionExecutorAddress,
                recentRounds
            )
        );
    }

    function _validateActionManagerBinding(
        ActionManagerTestFixture memory fixture,
        address manager,
        string memory managerName,
        string memory expectedTypeCode
    ) internal view {
        fixture.harness.validateActionManagerForTest(
            manager,
            managerName,
            expectedTypeCode,
            fixture.dependencies,
            fixture.core,
            fixture.config,
            fixture.deployed
        );
    }

    function _expectActionExecutorMismatch(
        ActionManagerTestFixture memory fixture,
        address manager,
        string memory managerName,
        string memory expectedTypeCode
    ) internal {
        string memory reason = string.concat(managerName, ": GROUP_ACTION_EXECUTOR_ADDRESS mismatch");
        vm.expectRevert(abi.encodeWithSignature("Error(string)", reason));
        _validateActionManagerBinding(fixture, manager, managerName, expectedTypeCode);
    }

    function _expectRecentRoundsMismatch(
        ActionManagerTestFixture memory fixture,
        address manager,
        string memory managerName,
        string memory expectedTypeCode
    ) internal {
        string memory reason = string.concat(managerName, ": RECENT_ROUNDS mismatch");
        vm.expectRevert(abi.encodeWithSignature("Error(string)", reason));
        _validateActionManagerBinding(fixture, manager, managerName, expectedTypeCode);
    }

    function _expectSubmitMismatch(
        ActionManagerTestFixture memory fixture,
        address manager,
        string memory managerName,
        string memory expectedTypeCode
    ) internal {
        string memory reason = string.concat(managerName, ": SUBMIT_ADDRESS mismatch");
        vm.expectRevert(abi.encodeWithSignature("Error(string)", reason));
        _validateActionManagerBinding(fixture, manager, managerName, expectedTypeCode);
    }

    function _deps(
        MockLOVE20Group memberNFT,
        MockPhase phase,
        MockLOVE20Protocols groupActionExecutor
    ) internal pure returns (DeployGroupChat.Dependencies memory)
    {
        return DeployGroupChat.Dependencies({
            groupNft: address(memberNFT),
            phase: address(phase),
            groupActionExecutor: address(groupActionExecutor)
        });
    }

    function _config() internal view returns (DeployGroupChat.DeployConfig memory) {
        return DeployGroupChat.DeployConfig({
            chainId: block.chainid,
            beforePostPlugin: address(0),
            afterPostPlugin: address(0),
            actionRecentRounds: 3,
            maxAdminIds: 20,
            minSupportToOpposeMultiplier: 10,
            banThresholdRatio: 3e15
        });
    }

    function _core(
        MockLOVE20Group memberNFT,
        MockLOVE20Protocols core
    ) internal view returns (DeployGroupChat.CoreAddresses memory) {
        return DeployGroupChat.CoreAddresses({
            love20: memberNFT.LOVE20_TOKEN_ADDRESS(),
            submit: address(core),
            vote: address(core),
            stake: address(core),
            launch: address(core)
        });
    }
}
