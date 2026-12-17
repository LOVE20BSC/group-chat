// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IManagerBase, IManagerBaseErrors} from "../src/interfaces/managers/IManagerBase.sol";
import {
    IGroupActionChatManager,
    IGroupActionChatManagerErrors
} from "../src/interfaces/managers/IGroupActionChatManager.sol";
import {IGroupChatErrors} from "../src/interfaces/IGroupChat.sol";
import {ExecutorMode} from "@core/interfaces/ISubmit.sol";

import {GroupActionMainManager} from "../src/managers/GroupActionMainManager.sol";
import {GroupActionGovManager} from "../src/managers/GroupActionGovManager.sol";
import {TokenGovManager} from "../src/managers/TokenGovManager.sol";
import {TokenMainManager} from "../src/managers/TokenMainManager.sol";

import {MockERC20Payment} from "./mocks/MockLOVE20Group.sol";
import {MockLOVE20Protocols} from "./mocks/MockLOVE20Protocols.sol";
import {GroupChatFixture} from "./utils/GroupChatFixture.sol";
import {Vm} from "./utils/TestBase.sol";

contract TypedManagersTest is GroupChatFixture {
    bytes32 internal constant TOKEN_GROUP_ACTIVATED_SIG = keccak256("TokenGroupActivated(address,uint256,address)");
    bytes32 internal constant GROUP_ACTION_CHAT_ACTIVATED_SIG =
        keccak256("GroupActionChatActivated(address,uint256,uint256,address)");

    function testT110_tokenMainManagerStoresTokenAndCombinesEligibility() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        address token = address(protocol);
        TokenMainManager manager = _newTokenMainManager(address(protocol));
        groupId = _activateToken(manager, token);

        assertEq(manager.tokenAddressByGroupId(groupId), token);
        assertEq(manager.groupIdByTokenAddress(token), groupId);
        assertEq(tokensTotal(manager), 1);
        (address[] memory tokens, uint256[] memory tokenGroupIds, ) = manager.tokens(0, 10, false);
        assertEq(tokens.length, 1);
        assertEq(tokens[0], token);
        assertEq(tokenGroupIds.length, 1);
        assertEq(tokenGroupIds[0], groupId);
        _assertStartsWith(groupNft.groupNameOf(groupId), "tm_TestLOVE20_");

        assertTrue(!_canPostAllowed(groupId, senderId));
        protocol.setBalance(senderOwner, 1);
        assertTrue(_canPostAllowed(groupId, senderId));
        protocol.setBalance(senderOwner, 2);
        assertTrue(_canPostAllowed(groupId, senderId));
        protocol.setBalance(senderOwner, 0);
        protocol.setGovPower(token, senderId, 9);
        assertTrue(_canPostAllowed(groupId, senderId));
        assertEq(manager.voteWeight(groupId, senderId), 9);
        assertEq(manager.totalVoteWeight(groupId), 9);
        assertEq(manager.VOTE_ADDRESS(), address(protocol));
        protocol.setGovPower(token, senderId, 0);
        protocol.setActionVotes(token, 1, senderId, 1, 9);
        assertTrue(!_canPostAllowed(groupId, senderId));

        vm.expectRevert(abi.encodeWithSelector(IManagerBaseErrors.AlreadyManaged.selector, groupId));
        manager.activate(token);
    }

    function testT111_tokenGovManagerStoresParamsAndUsesGovPowerAsVoteWeight() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        address token = address(protocol);
        TokenGovManager manager = _newTokenGovManager(address(protocol));
        vm.recordLogs();
        groupId = manager.activate(token);
        _assertTokenGroupActivated(vm.getRecordedLogs(), address(manager), token, groupId, address(this));

        assertEq(manager.tokenAddressByGroupId(groupId), token);
        assertEq(manager.groupIdByTokenAddress(token), groupId);
        assertEq(tokensTotal(manager), 1);
        (address[] memory tokens, uint256[] memory tokenGroupIds, ) = manager.tokens(0, 10, false);
        assertEq(tokens.length, 1);
        assertEq(tokens[0], token);
        assertEq(tokenGroupIds.length, 1);
        assertEq(tokenGroupIds[0], groupId);
        _assertStartsWith(groupNft.groupNameOf(groupId), "tg_TestLOVE20_");

        assertTrue(!_canPostAllowed(groupId, senderId));
        protocol.setGovPower(token, senderId, 7);
        assertTrue(_canPostAllowed(groupId, senderId));
        assertEq(manager.voteWeight(groupId, senderId), 7);
        assertEq(manager.totalVoteWeight(groupId), 7);
        assertEq(manager.VOTE_ADDRESS(), address(protocol));
    }

    function testT112_groupActionChatManagerStoresParamsAndUsesRecentVotes() public {
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols groupActionExecutor = new MockLOVE20Protocols();
        address token = address(core);
        _setRootMinter(address(core));
        groupActionExecutor.setVoteAddress(address(core));
        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat),
            address(0),
            address(0),
            address(0),
            3
        );

        vm.expectRevert(
            abi.encodeWithSelector(IGroupActionChatManagerErrors.ActionNotExist.selector, token, uint256(42))
        );
        manager.activate(token, 42);

        core.setActionsCount(token, 44);
        core.setCurrentRound(7);
        _configureAction(core, groupActionExecutor, token, 42);
        vm.recordLogs();
        groupId = manager.activate(token, 42);
        _assertGroupActionChatActivated(vm.getRecordedLogs(), address(manager), token, 42, groupId, address(this));
        (address storedToken, uint256 actionId) = manager.actionByGroupId(groupId);
        assertEq(storedToken, token);
        assertEq(actionId, 42);
        assertEq(manager.RECENT_ROUNDS(), 3);
        assertEq(manager.VOTE_ADDRESS(), address(core));
        assertEq(manager.SUBMIT_ADDRESS(), address(core));
        assertEq(manager.groupIdByActionId(token, 42), groupId);
        assertEq(actionsTotal(manager, token), 1);
        (uint256[] memory actionIds, uint256[] memory actionGroupIds, ) = manager.actions(token, 0, 10, false);
        assertEq(actionIds.length, 1);
        assertEq(actionIds[0], 42);
        assertEq(actionGroupIds.length, 1);
        assertEq(actionGroupIds[0], groupId);
        _assertStartsWith(groupNft.groupNameOf(groupId), "am_TestLOVE20_42_");

        assertTrue(!_canPostAllowed(groupId, senderId));
        core.setActionVotes(token, 7, senderId, 42, 5);
        core.setGovPower(token, senderId, 5);
        assertTrue(_canPostAllowed(groupId, senderId));
        assertEq(manager.voteWeight(groupId, senderId), 5);
        assertEq(manager.totalVoteWeight(groupId), 5);

        core.setCurrentRound(9);
        assertTrue(_canPostAllowed(groupId, senderId));
        core.setCurrentRound(10);
        assertTrue(!_canPostAllowed(groupId, senderId));

        core.setCurrentRound(7);
        _configureAction(core, groupActionExecutor, token, 43);
        uint256 secondGroupId = manager.activate(token, 43);
        uint256[] memory queryActionIds = new uint256[](3);
        queryActionIds[0] = 43;
        queryActionIds[1] = 44;
        queryActionIds[2] = 42;
        uint256[] memory groupIds = manager.groupIdsByActionIds(token, queryActionIds);
        assertEq(groupIds.length, 3);
        assertEq(groupIds[0], secondGroupId);
        assertEq(groupIds[1], 0);
        assertEq(groupIds[2], groupId);
        (address[] memory actionTokens, uint256[] memory actionIdsOfGroups) = manager.actionsByGroupIds(groupIds);
        assertEq(actionTokens.length, 3);
        assertEq(actionTokens[0], token);
        assertEq(actionTokens[1], address(0));
        assertEq(actionTokens[2], token);
        assertEq(actionIdsOfGroups.length, 3);
        assertEq(actionIdsOfGroups[0], 43);
        assertEq(actionIdsOfGroups[1], 0);
        assertEq(actionIdsOfGroups[2], 42);

        (actionIds, actionGroupIds, ) = manager.actions(token, 0, 1, true);
        assertEq(actionIds.length, 1);
        assertEq(actionIds[0], 43);
        assertEq(actionGroupIds.length, 1);
        assertEq(actionGroupIds[0], secondGroupId);

        vm.expectRevert(abi.encodeWithSelector(IManagerBaseErrors.AlreadyManaged.selector, groupId));
        manager.activate(token, 42);
    }

    function testT113_groupActionChatManagerAllowsCurrentVoteOrParticipation() public {
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols groupActionExecutor = new MockLOVE20Protocols();
        address token = address(core);
        _setRootMinter(address(core));
        groupActionExecutor.setVoteAddress(address(core));
        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat),
            address(0),
            address(0),
            address(0),
            3
        );
        core.setActionsCount(token, 90);
        core.setCurrentRound(10);
        groupActionExecutor.setCurrentJoinRound(9);
        _configureAction(core, groupActionExecutor, token, 88);
        groupId = manager.activate(token, 88);

        (address storedToken, uint256 actionId) = manager.actionByGroupId(groupId);
        assertEq(storedToken, token);
        assertEq(actionId, 88);
        assertEq(manager.RECENT_ROUNDS(), 3);
        assertEq(manager.executorByGroupId(groupId), address(groupActionExecutor));
        assertEq(manager.groupIdByActionId(token, 88), groupId);
        assertEq(actionsTotal(manager, token), 1);
        (uint256[] memory actionIds, uint256[] memory actionGroupIds, ) = manager.actions(token, 0, 10, false);
        assertEq(actionIds.length, 1);
        assertEq(actionIds[0], 88);
        assertEq(actionGroupIds.length, 1);
        assertEq(actionGroupIds[0], groupId);
        _assertStartsWith(groupNft.groupNameOf(groupId), "am_TestLOVE20_88_");

        assertTrue(!_canPostAllowed(groupId, senderId));
        groupActionExecutor.setParticipation(token, 9, 88, senderId, groupId, 0, 10);
        assertTrue(_canPostAllowed(groupId, senderId));
        groupActionExecutor.clearParticipation(token, 9, 88, senderId);
        assertTrue(!_canPostAllowed(groupId, senderId));

        groupActionExecutor.setParticipation(token, 9, 88, senderId, groupId, 7, 0);
        assertTrue(_canPostAllowed(groupId, senderId));
        groupActionExecutor.clearParticipation(token, 9, 88, senderId);
        assertTrue(!_canPostAllowed(groupId, senderId));

        groupActionExecutor.setParticipation(token, 9, 88, senderId, groupId, 0, 0);
        assertTrue(!_canPostAllowed(groupId, senderId));
        groupActionExecutor.clearParticipation(token, 9, 88, senderId);
        assertTrue(!_canPostAllowed(groupId, senderId));

        groupActionExecutor.setParticipation(token, 9, 87, senderId, groupId, 10, 0);
        assertTrue(!_canPostAllowed(groupId, senderId));

        core.setActionVotes(token, 9, senderId, 88, 3);
        assertTrue(_canPostAllowed(groupId, senderId));
        core.setActionVotes(token, 10, senderId, 88, 11);
        core.setGovPower(token, senderId, 11);
        assertEq(manager.voteWeight(groupId, senderId), 11);
        assertEq(manager.totalVoteWeight(groupId), 11);

        _configureAction(core, groupActionExecutor, token, 89);
        uint256 secondGroupId = manager.activate(token, 89);
        uint256[] memory queryActionIds = new uint256[](3);
        queryActionIds[0] = 89;
        queryActionIds[1] = 90;
        queryActionIds[2] = 88;
        uint256[] memory groupIds = manager.groupIdsByActionIds(token, queryActionIds);
        assertEq(groupIds.length, 3);
        assertEq(groupIds[0], secondGroupId);
        assertEq(groupIds[1], 0);
        assertEq(groupIds[2], groupId);
        (address[] memory actionTokens, uint256[] memory actionIdsOfGroups) = manager.actionsByGroupIds(groupIds);
        assertEq(actionTokens.length, 3);
        assertEq(actionTokens[0], token);
        assertEq(actionTokens[1], address(0));
        assertEq(actionTokens[2], token);
        assertEq(actionIdsOfGroups.length, 3);
        assertEq(actionIdsOfGroups[0], 89);
        assertEq(actionIdsOfGroups[1], 0);
        assertEq(actionIdsOfGroups[2], 88);

        (actionIds, actionGroupIds, ) = manager.actions(token, 0, 1, true);
        assertEq(actionIds.length, 1);
        assertEq(actionIds[0], 89);
        assertEq(actionGroupIds.length, 1);
        assertEq(actionGroupIds[0], secondGroupId);
    }

    function testT113F_actionManagersActivateAndPostIndependently() public {
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols executor = new MockLOVE20Protocols();
        address token = address(core);
        core.setActionsCount(token, 42);
        core.setCurrentRound(7);
        vm.roll(originBlocks);
        _configureAction(core, executor, token, 42);
        (IGroupActionChatManager mainManager, IGroupActionChatManager govManager) =
            _newActionManagers(core);

        vm.recordLogs();
        uint256 mainGroupId = mainManager.activate(token, 42);
        _assertGroupActionChatActivated(
            vm.getRecordedLogs(), address(mainManager), token, 42, mainGroupId, address(this)
        );
        assertEq(govManager.groupIdByActionId(token, 42), 0);

        vm.recordLogs();
        uint256 govGroupId = govManager.activate(token, 42);
        _assertGroupActionChatActivated(
            vm.getRecordedLogs(), address(govManager), token, 42, govGroupId, address(this)
        );
        assertEq(mainManager.executorByGroupId(mainGroupId), address(executor));
        assertEq(govManager.executorByGroupId(govGroupId), address(executor));
        assertTrue(mainGroupId != govGroupId);
        _assertManagedActionDuplicate(mainManager, token, 42, mainGroupId);
        _assertManagedActionDuplicate(govManager, token, 42, govGroupId);
        _assertStartsWith(groupNft.groupNameOf(mainGroupId), "am_TestLOVE20_42_");
        _assertStartsWith(groupNft.groupNameOf(govGroupId), "ag_TestLOVE20_42_");
        _assertActionLookup(mainManager, token, mainGroupId, govGroupId);
        _assertActionLookup(govManager, token, govGroupId, mainGroupId);

        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(IGroupChatErrors.ScopeRejected.selector, mainGroupId, senderId, address(mainManager))
        );
        _post(mainGroupId, senderId, "before qualification");

        core.setActionVotes(token, 7, senderId, 42, 5);
        vm.prank(senderOwner);
        _post(mainGroupId, senderId, "main");
        assertEq(messagesTotal(chat, mainGroupId), 1);
        assertEq(messagesTotal(chat, govGroupId), 0);
        vm.prank(senderOwner);
        _post(govGroupId, senderId, "gov");
        assertEq(messagesTotal(chat, mainGroupId), 1);
        assertEq(messagesTotal(chat, govGroupId), 1);
        assertEq(chat.message(mainGroupId, 1).content, "main");
        assertEq(chat.message(govGroupId, 1).content, "gov");

        core.setActionsCount(token, 43);
        _configureAction(core, executor, token, 43);
        uint256 govFirstGroupId = govManager.activate(token, 43);
        uint256 mainSecondGroupId = mainManager.activate(token, 43);
        assertTrue(govFirstGroupId != mainSecondGroupId);
        assertEq(govManager.groupIdByActionId(token, 43), govFirstGroupId);
        assertEq(mainManager.groupIdByActionId(token, 43), mainSecondGroupId);
        _assertManagedActionDuplicate(govManager, token, 43, govFirstGroupId);
        _assertManagedActionDuplicate(mainManager, token, 43, mainSecondGroupId);
    }

    function testT113G_onlyMainManagerUsesProviderParticipationAfterJoinRoundStarts() public {
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols executor = new MockLOVE20Protocols();
        address token = address(core);
        core.setActionsCount(token, 1);
        _configureAction(core, executor, token, 1);
        (IGroupActionChatManager mainManager, IGroupActionChatManager govManager) =
            _newActionManagers(core);
        uint256 mainGroupId = mainManager.activate(token, 1);
        uint256 govGroupId = govManager.activate(token, 1);

        core.setCurrentRound(1);
        executor.setCurrentJoinRound(0);
        assertTrue(!_canPostAllowed(mainGroupId, senderId));
        assertTrue(!_canPostAllowed(govGroupId, senderId));

        vm.roll(originBlocks + phaseBlocks);
        core.setCurrentRound(2);
        executor.setCurrentJoinRound(9);
        executor.setParticipation(token, 9, 1, senderId, 0, 0, 7);
        assertTrue(_canPostAllowed(mainGroupId, senderId));
        assertTrue(!_canPostAllowed(govGroupId, senderId));

        vm.prank(senderOwner);
        _post(mainGroupId, senderId, "provider participation");
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(IGroupChatErrors.ScopeRejected.selector, govGroupId, senderId, address(govManager))
        );
        _post(govGroupId, senderId, "provider participation");
    }

    function testT113H_recentVoteBoundaryAppliesToBothActionManagers() public {
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols executor = new MockLOVE20Protocols();
        address token = address(core);
        core.setActionsCount(token, 1);
        core.setCurrentRound(1);
        _configureAction(core, executor, token, 1);
        vm.roll(originBlocks);
        (IGroupActionChatManager mainManager, IGroupActionChatManager govManager) =
            _newActionManagers(core);
        uint256 mainGroupId = mainManager.activate(token, 1);
        uint256 govGroupId = govManager.activate(token, 1);

        core.setActionVotes(token, 1, senderId, 1, 2);
        assertTrue(_canPostAllowed(mainGroupId, senderId));
        assertTrue(_canPostAllowed(govGroupId, senderId));

        core.setCurrentRound(2);
        assertTrue(_canPostAllowed(mainGroupId, senderId));
        assertTrue(_canPostAllowed(govGroupId, senderId));
        core.setCurrentRound(3);
        assertTrue(_canPostAllowed(mainGroupId, senderId));
        assertTrue(_canPostAllowed(govGroupId, senderId));
        core.setCurrentRound(4);
        assertTrue(!_canPostAllowed(mainGroupId, senderId));
        assertTrue(!_canPostAllowed(govGroupId, senderId));
    }

    function testT113A_groupActionChatHandlesPhaseBeforeJoinRound() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        address token = address(protocol);
        _setRootMinter(address(protocol));
        protocol.setActionsCount(token, 12);
        protocol.setCurrentRound(3);
        _configureAction(protocol, token, 11);
        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        groupId = manager.activate(token, 11);

        protocol.setCurrentRound(1);
        protocol.setCurrentJoinRound(0);
        assertTrue(!_canPostAllowed(groupId, senderId));

        protocol.setActionVotes(token, 1, senderId, 11, 1);
        assertTrue(_canPostAllowed(groupId, senderId));
    }

    function testT113B_groupActionManagersRejectZeroActionId() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        address token = address(protocol);
        _setRootMinter(address(protocol));
        protocol.setActionsCount(token, 1);
        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        vm.expectRevert(
            abi.encodeWithSelector(IGroupActionChatManagerErrors.ActionNotExist.selector, token, uint256(0))
        );
        manager.activate(token, 0);
    }

    function testT113C_groupActionManagerRejectsPlainProposal() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        address token = address(protocol);
        _setRootMinter(address(protocol));
        protocol.setActionsCount(token, 3);
        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        vm.expectRevert(
            abi.encodeWithSelector(IGroupActionChatManagerErrors.ActionNotExist.selector, token, uint256(2))
        );
        manager.activate(token, 2);
    }

    function testT113D_groupActionChatResolvesCallbackExecutorPerAction() public {
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols groupActionExecutor = new MockLOVE20Protocols();
        MockLOVE20Protocols otherExecutor = new MockLOVE20Protocols();
        address token = address(core);
        core.setActionsCount(token, 5);
        _setRootMinter(address(core));
        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat),
            address(0),
            address(0),
            address(0),
            3
        );

        core.setProposalExecutor(token, 1, address(groupActionExecutor), ExecutorMode.NoCallback);
        vm.expectRevert(
            abi.encodeWithSelector(IGroupActionChatManagerErrors.ActionNotExist.selector, token, uint256(1))
        );
        manager.activate(token, 1);

        core.setProposalExecutor(token, 5, address(0xBEEF), ExecutorMode.Callback);
        vm.expectRevert(
            abi.encodeWithSelector(IGroupActionChatManagerErrors.ActionNotExist.selector, token, uint256(5))
        );
        manager.activate(token, 5);

        core.setProposalExecutor(token, 2, address(otherExecutor), ExecutorMode.Callback);
        otherExecutor.setCurrentJoinRound(7);
        uint256 otherGroupId = manager.activate(token, 2);
        assertEq(manager.executorByGroupId(otherGroupId), address(otherExecutor));
        otherExecutor.setParticipation(token, 7, 2, senderId, 0, 0, 5);
        assertTrue(_canPostAllowed(otherGroupId, senderId));
        otherExecutor.clearParticipation(token, 7, 2, senderId);
        assertTrue(!_canPostAllowed(otherGroupId, senderId));

        core.setProposalExecutor(token, 3, address(groupActionExecutor), ExecutorMode.Callback);
        uint256 callbackOnlyGroupId = manager.activate(token, 3);
        assertEq(manager.executorByGroupId(callbackOnlyGroupId), address(groupActionExecutor));

        _configureAction(core, groupActionExecutor, token, 4);
        uint256 activatedGroupId = manager.activate(token, 4);
        assertEq(manager.executorByGroupId(activatedGroupId), address(groupActionExecutor));
        assertTrue(activatedGroupId != 0);
    }

    function testT113E_groupActionChatAllowsProviderOnlyParticipation() public {
        MockLOVE20Protocols core = new MockLOVE20Protocols();
        MockLOVE20Protocols groupActionExecutor = new MockLOVE20Protocols();
        address token = address(core);
        _setRootMinter(address(core));
        core.setActionsCount(token, 1);
        core.setCurrentRound(10);
        groupActionExecutor.setCurrentJoinRound(10);
        groupActionExecutor.setVoteAddress(address(core));
        _configureAction(core, groupActionExecutor, token, 1);

        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat),
            address(0),
            address(0),
            address(0),
            3
        );
        groupId = manager.activate(token, 1);

        groupActionExecutor.setParticipation(token, 10, 1, senderId, 0, 0, 5);
        assertTrue(_canPostAllowed(groupId, senderId));
        groupActionExecutor.clearParticipation(token, 10, 1, senderId);
        assertTrue(!_canPostAllowed(groupId, senderId));
    }

    function testT116_tokenMainManagersPageTokens() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        MockLOVE20Protocols secondProtocol = new MockLOVE20Protocols();
        address token = address(protocol);
        address secondToken = address(secondProtocol);

        TokenMainManager manager = _newTokenMainManager(address(protocol));
        manager.activate(token);
        uint256 secondGroupId = manager.activate(secondToken);

        assertEq(tokensTotal(manager), 2);
        (address[] memory tokens, uint256[] memory tokenGroupIds, ) = manager.tokens(0, 10, false);
        assertEq(tokens.length, 2);
        assertEq(tokens[0], token);
        assertEq(tokens[1], secondToken);
        assertEq(tokenGroupIds.length, 2);
        assertEq(tokenGroupIds[0], manager.groupIdByTokenAddress(token));
        assertEq(tokenGroupIds[1], secondGroupId);

        (tokens, tokenGroupIds, ) = manager.tokens(0, 1, true);
        assertEq(tokens.length, 1);
        assertEq(tokens[0], secondToken);
        assertEq(tokenGroupIds.length, 1);
        assertEq(tokenGroupIds[0], secondGroupId);

        (tokens, tokenGroupIds, ) = manager.tokens(2, 10, false);
        assertEq(tokens.length, 0);
        assertEq(tokenGroupIds.length, 0);

        TokenGovManager govManager = _newTokenGovManager(address(protocol));
        govManager.activate(token);
        secondGroupId = govManager.activate(secondToken);

        assertEq(tokensTotal(govManager), 2);
        (tokens, tokenGroupIds, ) = govManager.tokens(1, 10, false);
        assertEq(tokens.length, 1);
        assertEq(tokens[0], secondToken);
        assertEq(tokenGroupIds.length, 1);
        assertEq(tokenGroupIds[0], secondGroupId);
    }

    function testT114_typedManagerRejectsNonLOVE20Token() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        address token = address(protocol);
        protocol.setLOVE20Token(token, false);
        TokenGovManager manager = _newTokenGovManager(address(protocol));

        vm.expectRevert(abi.encodeWithSelector(IManagerBaseErrors.TokenNotLOVE20.selector, token));
        manager.activate(token);
    }

    function testT115_tokenMainManagerIgnoresFirstTokenSymbol() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        MockERC20Payment payment = new MockERC20Payment();
        payment.setSymbol("TestLOVE20");
        groupNft.setMintPayment(address(payment), 10);
        payment.mint(address(this), 10);

        TokenMainManager manager = _newTokenMainManager(address(protocol));
        payment.approve(address(manager), 10);

        groupId = manager.activate(address(protocol));

        assertEq(chat.chatInfo(groupId).owner, address(manager));
        _assertStartsWith(groupNft.groupNameOf(groupId), "tm_TestLOVE20_");
    }

    function testT117_tokenMainManagerKeepsChineseSymbol() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol(unicode"测试");

        TokenMainManager manager = _newTokenMainManager(address(protocol));
        groupId = _activateToken(manager, address(token));

        string memory name = groupNft.groupNameOf(groupId);
        _assertStartsWith(name, unicode"tm_测试_");
        assertEq(bytes(name).length, 14);
    }

    function testT118_tokenMainManagerDropsPayloadWhenSymbolTooLong() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol(_repeatAscii("A", 30));

        TokenMainManager manager = _newTokenMainManager(address(protocol));
        groupId = manager.activate(address(token));

        string memory name = groupNft.groupNameOf(groupId);
        assertEq(bytes(name).length, 32);
        _assertStartsWith(name, "tm_");
        _assertHexFrom(name, 3);
    }

    function testT119_actionManagerDropsPayloadWhenSymbolTooLong() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        _setRootMinter(address(protocol));
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol(_repeatAscii("A", 30));
        protocol.setActionsCount(address(token), 42);
        _configureAction(protocol, address(token), 42);

        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        groupId = manager.activate(address(token), 42);

        string memory name = groupNft.groupNameOf(groupId);
        assertEq(bytes(name).length, 32);
        _assertStartsWith(name, "am_");
        _assertHexFrom(name, 3);
    }

    function testT120_firstTokenSymbolDoesNotChangeNameBudget() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        MockERC20Payment love20Payment = MockERC20Payment(groupNft.LOVE20_TOKEN_ADDRESS());
        love20Payment.setSymbol("TestLOVE20");

        TokenMainManager manager = _newTokenMainManager(address(protocol));

        MockERC20Payment fits = new MockERC20Payment();
        fits.setSymbol(_repeatAscii("A", 24));
        string memory fitsName = groupNft.groupNameOf(manager.activate(address(fits)));
        _assertStartsWith(fitsName, string(abi.encodePacked("tm_", _repeatAscii("A", 24), "_")));
        assertEq(bytes(fitsName).length, 32);

        MockERC20Payment overflow = new MockERC20Payment();
        overflow.setSymbol(_repeatAscii("A", 25));
        string memory overflowName = groupNft.groupNameOf(manager.activate(address(overflow)));
        _assertStartsWith(overflowName, "tm_");
        assertEq(bytes(overflowName).length, 32);
        _assertHexFrom(overflowName, 3);
    }

    function testT121_tokenMainManagerDropsSymbolWhenNoNameSafeChars() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol("!!!");

        TokenMainManager manager = _newTokenMainManager(address(protocol));
        groupId = manager.activate(address(token));

        string memory name = groupNft.groupNameOf(groupId);
        assertEq(bytes(name).length, 32);
        _assertStartsWith(name, "tm_");
        _assertHexFrom(name, 3);
    }

    function testT122_actionManagerKeepsSixDigitAction() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        _setRootMinter(address(protocol));
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol("ABCD");
        protocol.setActionsCount(address(token), 123456);
        _configureAction(protocol, address(token), 123456);

        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        groupId = manager.activate(address(token), 123456);

        string memory name = groupNft.groupNameOf(groupId);
        _assertStartsWith(name, "am_ABCD_123456_");
        assertEq(bytes(name).length, 19);
    }

    function testT123_actionManagerDropsPayloadWhenSymbolPlusActionTooLong() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        _setRootMinter(address(protocol));
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol(_repeatAscii("A", 20));
        protocol.setActionsCount(address(token), 123456);
        _configureAction(protocol, address(token), 123456);

        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        groupId = manager.activate(address(token), 123456);

        string memory name = groupNft.groupNameOf(groupId);
        assertEq(bytes(name).length, 32);
        _assertStartsWith(name, "am_");
        _assertHexFrom(name, 3);
    }

    function testFuzz_T124_tokenMainManagerNameAlwaysFits(uint256 symbolLengthSeed) public {
        uint256 symbolLength = symbolLengthSeed % 80 + 1;
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol(_repeatAscii("A", symbolLength));

        TokenMainManager manager = _newTokenMainManager(address(protocol));
        groupId = manager.activate(address(token));

        string memory name = groupNft.groupNameOf(groupId);
        bytes memory nameBytes = bytes(name);
        _assertStartsWith(name, "tm_");

        if (symbolLength <= 24) {
            assertEq(nameBytes.length, symbolLength + 8);
            assertTrue(nameBytes[3] == "A");
        } else {
            assertEq(nameBytes.length, 32);
            _assertHexFrom(name, 3);
        }
    }

    function testT125_actionPayloadBoundary() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        _setRootMinter(address(protocol));
        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );

        MockERC20Payment normalFits = new MockERC20Payment();
        normalFits.setSymbol(_repeatAscii("A", 17));
        protocol.setActionsCount(address(normalFits), 123456);
        _configureAction(protocol, address(normalFits), 123456);
        string memory normalFitsName = groupNft.groupNameOf(manager.activate(address(normalFits), 123456));
        _assertStartsWith(normalFitsName, string(abi.encodePacked("am_", _repeatAscii("A", 17), "_123456_")));
        assertEq(bytes(normalFitsName).length, 32);

        MockERC20Payment normalOverflow = new MockERC20Payment();
        normalOverflow.setSymbol(_repeatAscii("A", 18));
        protocol.setActionsCount(address(normalOverflow), 123456);
        _configureAction(protocol, address(normalOverflow), 123456);
        string memory normalOverflowName = groupNft.groupNameOf(manager.activate(address(normalOverflow), 123456));
        assertEq(bytes(normalOverflowName).length, 32);
        _assertStartsWith(normalOverflowName, "am_");
        _assertHexFrom(normalOverflowName, 3);

        MockERC20Payment love20Payment = MockERC20Payment(groupNft.LOVE20_TOKEN_ADDRESS());
        love20Payment.setSymbol("TestLOVE20");

        MockERC20Payment testFits = new MockERC20Payment();
        testFits.setSymbol(_repeatAscii("A", 17));
        protocol.setActionsCount(address(testFits), 123456);
        _configureAction(protocol, address(testFits), 123456);
        string memory testFitsName = groupNft.groupNameOf(manager.activate(address(testFits), 123456));
        _assertStartsWith(testFitsName, string(abi.encodePacked("am_", _repeatAscii("A", 17), "_123456_")));
        assertEq(bytes(testFitsName).length, 32);

        MockERC20Payment testOverflow = new MockERC20Payment();
        testOverflow.setSymbol(_repeatAscii("A", 18));
        protocol.setActionsCount(address(testOverflow), 123456);
        _configureAction(protocol, address(testOverflow), 123456);
        string memory testOverflowName = groupNft.groupNameOf(manager.activate(address(testOverflow), 123456));
        assertEq(bytes(testOverflowName).length, 32);
        _assertStartsWith(testOverflowName, "am_");
        _assertHexFrom(testOverflowName, 3);
    }

    function testT126_actionManagerUsesActionOnlyWhenSymbolIsEmpty() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        _setRootMinter(address(protocol));
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol("!!!");
        protocol.setActionsCount(address(token), 42);
        _configureAction(protocol, address(token), 42);

        GroupActionMainManager manager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        groupId = manager.activate(address(token), 42);

        string memory name = groupNft.groupNameOf(groupId);
        _assertStartsWith(name, "am_42_");
        assertEq(bytes(name).length, 10);
    }

    function testT127_tokenManagerFitsAtMinimumNameLength() public {
        groupNft.setMaxGroupNameLength(11);
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        TokenMainManager manager = _newTokenMainManager(address(protocol));

        MockERC20Payment fits = new MockERC20Payment();
        fits.setSymbol("AAA");
        string memory fitsName = groupNft.groupNameOf(manager.activate(address(fits)));
        _assertStartsWith(fitsName, "tm_AAA_");
        assertEq(bytes(fitsName).length, 11);

        MockERC20Payment overflow = new MockERC20Payment();
        overflow.setSymbol("AAAA");
        string memory overflowName = groupNft.groupNameOf(manager.activate(address(overflow)));
        assertEq(bytes(overflowName).length, 11);
        _assertStartsWith(overflowName, "tm_");
        _assertHexFrom(overflowName, 3);
    }

    function testT128_tokenManagerIgnoresFirstTokenSymbolAtMinimumNameLength() public {
        groupNft.setMaxGroupNameLength(7);
        MockERC20Payment love20Payment = MockERC20Payment(groupNft.LOVE20_TOKEN_ADDRESS());
        love20Payment.setSymbol("TestLOVE20");

        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        TokenMainManager manager = _newTokenMainManager(address(protocol));
        MockERC20Payment token = new MockERC20Payment();
        token.setSymbol("A");

        string memory name = groupNft.groupNameOf(manager.activate(address(token)));
        _assertStartsWith(name, "tm_");
        assertEq(bytes(name).length, 7);
        _assertHexFrom(name, 3);
    }

    function testT129_managerVotesDeriveFromRootToken() public {
        MockLOVE20Protocols tokenVote = new MockLOVE20Protocols();
        MockLOVE20Protocols tokenMinter = new MockLOVE20Protocols();
        tokenMinter.setVoteAddress(address(tokenVote));
        _setRootMinter(address(tokenMinter));

        TokenMainManager tokenMainManager =
            new TokenMainManager(address(chat), address(0), address(0), address(0));
        TokenGovManager tokenGovManager =
            new TokenGovManager(address(chat), address(0), address(0), address(0));
        GroupActionMainManager actionMainManager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        GroupActionGovManager actionGovManager = new GroupActionGovManager(
            address(chat), address(0), address(0), address(0), 3
        );

        assertEq(tokenMainManager.VOTE_ADDRESS(), address(tokenVote));
        assertEq(tokenGovManager.VOTE_ADDRESS(), address(tokenVote));
        assertEq(actionMainManager.VOTE_ADDRESS(), address(tokenVote));
        assertEq(actionGovManager.VOTE_ADDRESS(), address(tokenVote));
        assertEq(tokenMainManager.STAKE_ADDRESS(), address(tokenVote));
        assertEq(tokenGovManager.STAKE_ADDRESS(), address(tokenVote));
        assertEq(actionMainManager.STAKE_ADDRESS(), address(tokenVote));
        assertEq(actionGovManager.STAKE_ADDRESS(), address(tokenVote));
        assertEq(actionMainManager.SUBMIT_ADDRESS(), address(tokenVote));
        assertEq(actionGovManager.SUBMIT_ADDRESS(), address(tokenVote));
    }

    function testT180_managerTypeCodesAreNonEmptyAndDistinct() public {
        MockLOVE20Protocols protocol = new MockLOVE20Protocols();
        _setRootMinter(address(protocol));
        address[4] memory managers = [
            address(_newTokenMainManager(address(protocol))),
            address(_newTokenGovManager(address(protocol))),
            address(
                new GroupActionMainManager(
                    address(chat), address(0), address(0), address(0), 3
                )
            ),
            address(
                new GroupActionGovManager(
                    address(chat), address(0), address(0), address(0), 3
                )
            )
        ];

        bytes32[4] memory seen;
        for (uint256 i = 0; i < managers.length; i++) {
            string memory typeCode = IManagerBase(managers[i]).TYPE_CODE();
            assertTrue(bytes(typeCode).length != 0);

            bytes32 typeCodeHash = keccak256(bytes(typeCode));
            for (uint256 j = 0; j < i; j++) {
                assertTrue(typeCodeHash != seen[j]);
            }
            seen[i] = typeCodeHash;
        }
    }

    function _activateToken(TokenMainManager manager, address token) internal returns (uint256) {
        return manager.activate(token);
    }

    function _newTokenMainManager(address voteAddress) internal returns (TokenMainManager) {
        _setRootMinter(voteAddress);
        return new TokenMainManager(address(chat), address(0), address(0), address(0));
    }

    function _newTokenGovManager(address voteAddress) internal returns (TokenGovManager) {
        _setRootMinter(voteAddress);
        return new TokenGovManager(address(chat), address(0), address(0), address(0));
    }

    function _newActionManagers(MockLOVE20Protocols core)
        internal
        returns (
            IGroupActionChatManager mainManager,
            IGroupActionChatManager govManager
        )
    {
        _setRootMinter(address(core));
        mainManager = new GroupActionMainManager(
            address(chat), address(0), address(0), address(0), 3
        );
        govManager = new GroupActionGovManager(
            address(chat), address(0), address(0), address(0), 3
        );
    }

    function _assertActionLookup(
        IGroupActionChatManager manager,
        address tokenAddress,
        uint256 ownedGroupId,
        uint256 otherManagedGroupId
    ) internal view {
        assertEq(chat.chatInfo(ownedGroupId).owner, address(manager));
        assertEq(chat.scopeSource(ownedGroupId), address(manager));
        assertEq(manager.groupIdByActionId(tokenAddress, 42), ownedGroupId);
        (address storedToken, uint256 storedActionId) = manager.actionByGroupId(ownedGroupId);
        assertEq(storedToken, tokenAddress);
        assertEq(storedActionId, 42);
        (storedToken, storedActionId) = manager.actionByGroupId(otherManagedGroupId);
        assertEq(storedToken, address(0));
        assertEq(storedActionId, 0);

        (uint256[] memory actionIds, uint256[] memory groupIds, uint256 totalCount) =
            manager.actions(tokenAddress, 0, 1, true);
        assertEq(totalCount, 1);
        assertEq(actionIds[0], 42);
        assertEq(groupIds[0], ownedGroupId);
        uint256[] memory actionGroupIds = manager.groupIdsByActionIds(tokenAddress, actionIds);
        assertEq(actionGroupIds[0], ownedGroupId);

        uint256[] memory queriedGroupIds = new uint256[](2);
        queriedGroupIds[0] = otherManagedGroupId;
        queriedGroupIds[1] = ownedGroupId;
        (address[] memory tokens, uint256[] memory actions) = manager.actionsByGroupIds(queriedGroupIds);
        assertEq(tokens[0], address(0));
        assertEq(actions[0], 0);
        assertEq(tokens[1], tokenAddress);
        assertEq(actions[1], 42);
    }

    function _assertManagedActionDuplicate(
        IGroupActionChatManager manager,
        address tokenAddress,
        uint256 actionId,
        uint256 groupId_
    ) internal {
        vm.expectRevert(abi.encodeWithSelector(IManagerBaseErrors.AlreadyManaged.selector, groupId_));
        manager.activate(tokenAddress, actionId);
    }

    function _configureAction(
        MockLOVE20Protocols protocol,
        address token,
        uint256 actionId
    ) internal {
        protocol.setProposalExecutor(token, actionId, address(protocol), ExecutorMode.Callback);
        protocol.setJoinTokenAddress(token, actionId, token);
    }

    function _configureAction(
        MockLOVE20Protocols core,
        MockLOVE20Protocols groupActionExecutor,
        address token,
        uint256 actionId
    ) internal {
        core.setProposalExecutor(token, actionId, address(groupActionExecutor), ExecutorMode.Callback);
        groupActionExecutor.setJoinTokenAddress(token, actionId, token);
    }

    function _assertStartsWith(
        string memory value,
        string memory prefix
    ) internal pure {
        bytes memory valueBytes = bytes(value);
        bytes memory prefixBytes = bytes(prefix);
        assertTrue(valueBytes.length >= prefixBytes.length);
        for (uint256 i = 0; i < prefixBytes.length; i++) {
            assertEq(valueBytes[i], prefixBytes[i]);
        }
    }

    function _repeatAscii(
        string memory value,
        uint256 count
    ) internal pure returns (string memory) {
        bytes memory valueBytes = bytes(value);
        bytes memory result = new bytes(count * valueBytes.length);
        for (uint256 i = 0; i < result.length; i++) {
            result[i] = valueBytes[i % valueBytes.length];
        }
        return string(result);
    }

    function _assertHexFrom(
        string memory value,
        uint256 start
    ) internal pure {
        bytes memory valueBytes = bytes(value);
        assertTrue(valueBytes.length > start);
        for (uint256 i = start; i < valueBytes.length; i++) {
            bytes1 char = valueBytes[i];
            assertTrue((char >= "0" && char <= "9") || (char >= "a" && char <= "f"));
        }
    }

    function _assertTokenGroupActivated(
        Vm.Log[] memory logs,
        address manager,
        address token,
        uint256 activatedGroupId,
        address operator
    ) internal view {
        // Managed activation must publish `GroupChatActivated` immediately before the link event.
        assertEq(logs.length, 2);
        assertEq(logs[0].emitter, address(chat));
        assertEq(logs[0].topics[0], GROUP_CHAT_ACTIVATED_SIG);
        assertEq(logs[0].topics[1], bytes32(activatedGroupId));

        Vm.Log memory log = logs[logs.length - 1];
        assertEq(log.emitter, manager);
        assertEq(log.topics[0], TOKEN_GROUP_ACTIVATED_SIG);
        assertEq(log.topics[1], _topicAddress(token));
        assertEq(log.topics[2], bytes32(activatedGroupId));
        assertEq(log.topics[3], _topicAddress(operator));
        assertEq(log.data.length, 0);
    }

    function _assertGroupActionChatActivated(
        Vm.Log[] memory logs,
        address manager,
        address token,
        uint256 actionId,
        uint256 activatedGroupId,
        address operator
    ) internal view {
        // Managed activation must publish `GroupChatActivated` immediately before the link event.
        assertEq(logs.length, 2);
        assertEq(logs[0].emitter, address(chat));
        assertEq(logs[0].topics[0], GROUP_CHAT_ACTIVATED_SIG);
        assertEq(logs[0].topics[1], bytes32(activatedGroupId));

        Vm.Log memory log = logs[logs.length - 1];
        assertEq(log.emitter, manager);
        assertEq(log.topics[0], GROUP_ACTION_CHAT_ACTIVATED_SIG);
        assertEq(log.topics[1], _topicAddress(token));
        assertEq(log.topics[2], bytes32(actionId));
        assertEq(log.topics[3], bytes32(activatedGroupId));
        assertEq(abi.decode(log.data, (address)), operator);
    }

    function _topicAddress(address value) internal pure returns (bytes32) {
        return bytes32(uint256(uint160(value)));
    }
}
