// SPDX-License-Identifier: MIT
pragma solidity =0.8.37;

import {IGroupChat, IGroupChatErrors} from "../src/interfaces/IGroupChat.sol";
import {IGroupActionChatManager} from "../src/interfaces/managers/IGroupActionChatManager.sol";
import {IGovVotedBanSourceErrors} from "../src/interfaces/sources/ban/IGovVotedBanSource.sol";
import {IERC721Errors} from "@openzeppelin/contracts/interfaces/draft-IERC6093.sol";
import {ExecutorMode} from "@core/interfaces/ISubmit.sol";

import {GroupActionGovManager} from "../src/managers/GroupActionGovManager.sol";
import {GroupActionMainManager} from "../src/managers/GroupActionMainManager.sol";
import {TokenGovManager} from "../src/managers/TokenGovManager.sol";
import {GovVotedBanSource} from "../src/sources/ban/GovVotedBanSource.sol";
import {MockLOVE20Protocols} from "./mocks/MockLOVE20Protocols.sol";
import {GroupChatFixture} from "./utils/GroupChatFixture.sol";
import {Vm} from "./utils/TestBase.sol";

contract MissingTotalBanVoteWeightSource {
    uint256 internal immutable _voteWeight;

    constructor(uint256 voteWeight_) {
        _voteWeight = voteWeight_;
    }

    function voteWeight(uint256, uint256) external view returns (uint256) {
        return _voteWeight;
    }
}

contract GovVotedBanSourceTest is GroupChatFixture {
    uint256 internal constant BAN_THRESHOLD_RATIO = 3e15;
    uint256 internal constant MIN_SUPPORT_TO_OPPOSE_MULTIPLIER = 10;
    uint256 internal constant THIRD_TARGET_SENDER_ID = 0xAA01;

    MockLOVE20Protocols internal protocol;
    GovVotedBanSource internal banSource;
    TokenGovManager internal tokenGovManager;
    GroupActionMainManager internal actionMainManager;
    GroupActionGovManager internal actionGovManager;
    address internal token;
    address internal voter2Owner = address(0xB0B2);
    uint256 internal voter2Id;

    bytes32 internal constant SENDER_BAN_VOTE_CAST_SIG =
        keccak256("SenderBanVoteCast(uint256,uint256,uint256,bool,uint256,uint256,uint256)");
    bytes32 internal constant SENDER_BAN_VOTE_CLEARED_SIG =
        keccak256("SenderBanVoteCleared(uint256,uint256,uint256,bool,uint256,uint256,uint256)");
    bytes32 internal constant GOV_SENDER_BAN_CHANGED_SIG =
        keccak256("GovSenderBanChanged(uint256,uint256,bool,uint256,uint256,uint256)");

    function setUp() public override {
        super.setUp();
        protocol = new MockLOVE20Protocols();
        token = address(protocol);
        _setRootMinter(address(protocol));
        banSource = new GovVotedBanSource(address(groupNft), MIN_SUPPORT_TO_OPPOSE_MULTIPLIER, BAN_THRESHOLD_RATIO);
        tokenGovManager = new TokenGovManager(address(chat), address(banSource), address(0), address(0));
        actionMainManager = new GroupActionMainManager(
            address(chat), address(banSource), address(0), address(0), 3
        );
        actionGovManager = new GroupActionGovManager(
            address(chat), address(banSource), address(0), address(0), 3
        );
        voter2Id = groupNft.mint(voter2Owner);
    }

    function testT130_tokenGovVoteAndOpposeAffectIsBannedAndGroupChat() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        protocol.setGovPower(token, voter2Id, 5);
        protocol.setGovPower(token, otherGroupId, 5);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, 7);
        assertEq(opposeWeight, 0);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        (bool allowed, IGroupChat.PostRejectionReason reason) = _canPost(managerGroupId, otherGroupId);
        assertTrue(!allowed);
        assertEq(reason, IGroupChat.PostRejectionReason.BanRejected);

        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter2Id, false);

        (banned, supportWeight, opposeWeight) = banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(!banned);
        assertEq(supportWeight, 7);
        assertEq(opposeWeight, 5);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));
    }

    function testT130B_supportMustExceedTenTimesOppose() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 100);
        protocol.setGovPower(token, voter2Id, 10);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter2Id, false);

        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(!banned);
        assertEq(supportWeight, 100);
        assertEq(opposeWeight, 10);

        protocol.setGovPower(token, senderId, 101);
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));

        (banned, supportWeight, opposeWeight) = banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, 101);
        assertEq(opposeWeight, 10);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));
    }

    function testT130C_voteEventsCarryWeightsAndListedState() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);

        vm.recordLogs();
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(logs.length, 2);
        assertEq(logs[0].emitter, address(banSource));
        assertEq(logs[0].topics[0], SENDER_BAN_VOTE_CAST_SIG);
        assertEq(logs[0].topics[1], bytes32(managerGroupId));
        assertEq(logs[0].topics[2], bytes32(otherGroupId));
        assertEq(logs[0].topics[3], bytes32(senderId));
        (bool supportBan, uint256 settledWeight, uint256 supportWeight, uint256 opposeWeight) =
            abi.decode(logs[0].data, (bool, uint256, uint256, uint256));
        assertTrue(supportBan);
        assertEq(settledWeight, 7);
        assertEq(supportWeight, 7);
        assertEq(opposeWeight, 0);

        _assertGovSenderBanChanged(logs[1], managerGroupId, otherGroupId, true, 7, 7, 0);
    }

    function testT131_clearAndRefreshUpdateVoterWeightsAndRemoveVoteAtZero() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 1);

        protocol.setGovPower(token, senderId, 9);
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
        (, uint256 supportWeight,) = banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertEq(supportWeight, 9);

        protocol.setGovPower(token, senderId, 0);
        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 2);
        assertEq(logs[0].topics[0], SENDER_BAN_VOTE_CLEARED_SIG);
        assertEq(logs[1].topics[0], GOV_SENDER_BAN_CHANGED_SIG);
        _assertGovSenderBanChanged(logs[1], managerGroupId, otherGroupId, false, 0, 0, 0);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 0);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));
        assertEq(votedSenderIdsTotal(banSource, managerGroupId), 0);

        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(senderOwner);
        banSource.clearVoteByTargetSenderId(managerGroupId, otherGroupId, senderId);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 0);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));
    }

    function testT131C_identicalRecastRevertsEvenWhenListWouldFlip() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
        assertEq(vm.getRecordedLogs().length, 0);

        // Live total weight moved so a sync would unlist; the identical re-cast must still revert.
        protocol.setGovPower(token, voter2Id, 3000);
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(
                IGovVotedBanSourceErrors.VoteUnchanged.selector, managerGroupId, otherGroupId, senderId
            )
        );
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        _assertGovSenderBanChanged(logs[0], managerGroupId, otherGroupId, false, 3007, 7, 0);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));
    }

    function testT131D_belowThresholdEmitsVoteEventOnly() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 1);
        protocol.setGovPower(token, voter2Id, 1000);

        vm.recordLogs();
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        // Below the 0.3% threshold: the ban list does not flip, so only the vote event is emitted.
        assertEq(logs.length, 1);
        assertEq(logs[0].emitter, address(banSource));
        assertEq(logs[0].topics[0], SENDER_BAN_VOTE_CAST_SIG);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));
    }

    function testT131E_clearEmitsClearedWithPreviousStanceAndWeights() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        protocol.setGovPower(token, voter2Id, 5);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        // A second voter flips the list while both votes stay live: post totals span two voters.
        vm.recordLogs();
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter2Id, false);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertEq(logs.length, 2);
        assertEq(logs[0].emitter, address(banSource));
        assertEq(logs[0].topics[0], SENDER_BAN_VOTE_CAST_SIG);
        assertEq(logs[0].topics[3], bytes32(voter2Id));
        (bool castSupportBan, uint256 castSettledWeight, uint256 castSupportWeight, uint256 castOpposeWeight) =
            abi.decode(logs[0].data, (bool, uint256, uint256, uint256));
        assertTrue(!castSupportBan);
        assertEq(castSettledWeight, 5);
        assertEq(castSupportWeight, 7);
        assertEq(castOpposeWeight, 5);

        _assertGovSenderBanChanged(logs[1], managerGroupId, otherGroupId, false, 12, 7, 5);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));

        vm.recordLogs();
        vm.prank(senderOwner);
        banSource.clearVoteByTargetSenderId(managerGroupId, otherGroupId, senderId);
        logs = vm.getRecordedLogs();

        assertEq(logs.length, 1);
        assertEq(logs[0].emitter, address(banSource));
        assertEq(logs[0].topics[0], SENDER_BAN_VOTE_CLEARED_SIG);
        assertEq(logs[0].topics[1], bytes32(managerGroupId));
        assertEq(logs[0].topics[2], bytes32(otherGroupId));
        assertEq(logs[0].topics[3], bytes32(senderId));
        (bool prevSupportBan, uint256 prevSettledWeight, uint256 supportWeight, uint256 opposeWeight) =
            abi.decode(logs[0].data, (bool, uint256, uint256, uint256));
        assertTrue(prevSupportBan);
        assertEq(prevSettledWeight, 7);
        assertEq(supportWeight, 0);
        assertEq(opposeWeight, 5);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        protocol.setGovPower(token, voter2Id, 0);

        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(voter2Id));
        logs = vm.getRecordedLogs();

        assertEq(logs.length, 2);
        assertEq(logs[0].emitter, address(banSource));
        assertEq(logs[0].topics[0], SENDER_BAN_VOTE_CLEARED_SIG);
        assertEq(logs[0].topics[1], bytes32(managerGroupId));
        assertEq(logs[0].topics[2], bytes32(otherGroupId));
        assertEq(logs[0].topics[3], bytes32(voter2Id));
        (prevSupportBan, prevSettledWeight, supportWeight, opposeWeight) =
            abi.decode(logs[0].data, (bool, uint256, uint256, uint256));
        assertTrue(!prevSupportBan);
        assertEq(prevSettledWeight, 5);
        assertEq(supportWeight, 7);
        assertEq(opposeWeight, 0);

        _assertGovSenderBanChanged(logs[1], managerGroupId, otherGroupId, true, 7, 7, 0);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));
    }

    function testT131F_sameVoterFlipBetweenSupportAndOppose() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        vm.recordLogs();
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, false);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(!banned);
        assertEq(supportWeight, 0);
        assertEq(opposeWeight, 7);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 1);

        assertEq(logs.length, 2);
        assertEq(logs[0].emitter, address(banSource));
        assertEq(logs[0].topics[0], SENDER_BAN_VOTE_CAST_SIG);
        assertEq(logs[0].topics[1], bytes32(managerGroupId));
        assertEq(logs[0].topics[2], bytes32(otherGroupId));
        assertEq(logs[0].topics[3], bytes32(senderId));
        (bool castSupportBan, uint256 castSettledWeight, uint256 castSupportWeight, uint256 castOpposeWeight) =
            abi.decode(logs[0].data, (bool, uint256, uint256, uint256));
        assertTrue(!castSupportBan);
        assertEq(castSettledWeight, 7);
        assertEq(castSupportWeight, 0);
        assertEq(castOpposeWeight, 7);
        _assertGovSenderBanChanged(logs[1], managerGroupId, otherGroupId, false, 7, 0, 7);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        (banned, supportWeight, opposeWeight) = banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, 7);
        assertEq(opposeWeight, 0);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 1);
    }

    function testT131G_flipRemovesStoredWeightNotCurrentWeight() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        protocol.setGovPower(token, senderId, 9);

        vm.recordLogs();
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, false);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(!banned);
        assertEq(supportWeight, 0);
        assertEq(opposeWeight, 9);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 1);

        assertEq(logs.length, 2);
        (bool castSupportBan, uint256 castSettledWeight, uint256 castSupportWeight, uint256 castOpposeWeight) =
            abi.decode(logs[0].data, (bool, uint256, uint256, uint256));
        assertTrue(!castSupportBan);
        assertEq(castSettledWeight, 9);
        assertEq(castSupportWeight, 0);
        assertEq(castOpposeWeight, 9);
        _assertGovSenderBanChanged(logs[1], managerGroupId, otherGroupId, false, 9, 0, 9);
    }

    function testT132_zeroWeightAndMissingVoteRevert() public {
        uint256 managerGroupId = _activateTokenGovManager();

        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(IGovVotedBanSourceErrors.ZeroVoteWeight.selector, managerGroupId, senderId)
        );
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(
                IGovVotedBanSourceErrors.VoteNotFound.selector, managerGroupId, otherGroupId, senderId
            )
        );
        banSource.clearVoteByTargetSenderId(managerGroupId, otherGroupId, senderId);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(
                IGovVotedBanSourceErrors.VoteUnchanged.selector, managerGroupId, otherGroupId, senderId
            )
        );
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IERC721Errors.ERC721NonexistentToken.selector, uint256(999999)));
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, 999999, true);
    }

    function testT132B_voteOnMissingGroupReportsGroupNotExist() public {
        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(IGovVotedBanSourceErrors.GroupNotExist.selector, uint256(999_999))
        );
        banSource.voteByTargetSenderId(999_999, otherGroupId, senderId, true);
    }

    function testT132C_zeroTargetSenderIdRejected() public {
        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGovVotedBanSourceErrors.ZeroTargetSenderId.selector));
        banSource.voteByTargetSenderId(groupId, 0, senderId, true);
    }

    function testT133_readersReturnSettledStateWhenSourceUnavailable() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        groupNft.transferFrom(address(tokenGovManager), other, managerGroupId);

        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));
        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, 7);
        assertEq(opposeWeight, 0);

        uint256[] memory senderIds = new uint256[](1);
        senderIds[0] = otherGroupId;
        (bool[] memory bannedBatch, uint256[] memory supportWeightsBatch, uint256[] memory opposeWeightsBatch) =
            banSource.voteStatusBySenderIds(managerGroupId, senderIds);
        assertTrue(bannedBatch[0]);
        assertEq(supportWeightsBatch[0], 7);
        assertEq(opposeWeightsBatch[0], 0);
    }

    function testT133B_voteWithUnavailableSourceReverts() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        groupNft.transferFrom(address(tokenGovManager), other, managerGroupId);

        vm.prank(senderOwner);
        vm.expectRevert(
            abi.encodeWithSelector(
                IGovVotedBanSourceErrors.BanVoteWeightSourceUnavailable.selector, managerGroupId, other
            )
        );
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
    }

    function testT134_actionMainManagerUsesCurrentProposalVotesForBans() public {
        _assertActionBanWeight(actionMainManager);
    }

    function testT134C_actionGovManagerUsesCurrentProposalVotesForBans() public {
        _assertActionBanWeight(actionGovManager);
    }

    function _assertActionBanWeight(IGroupActionChatManager manager) internal {
        protocol.setActionsCount(token, 5);
        protocol.setProposalExecutor(token, 1, address(protocol), ExecutorMode.Callback);
        protocol.setJoinTokenAddress(token, 1, token);
        vm.roll(originBlocks + phaseBlocks);
        uint256 managerGroupId = manager.activate(token, 1);
        protocol.setCurrentJoinRound(9);
        protocol.setCurrentRound(2);
        protocol.setActionVotes(token, 1, senderId, 1, 9);
        protocol.setActionVotes(token, 2, senderId, 2, 50);
        protocol.setGovPower(token, senderId, 9);
        protocol.setGovPower(token, voter2Id, 1991);

        assertTrue(_canPostAllowed(managerGroupId, senderId));
        assertEq(manager.voteWeight(managerGroupId, senderId), 0);
        assertEq(manager.totalVoteWeight(managerGroupId), 2000);

        protocol.setActionVotes(token, 2, senderId, 1, 4);
        assertEq(manager.voteWeight(managerGroupId, senderId), 4);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        (bool banned, uint256 supportWeight,) = banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(!banned);
        assertEq(supportWeight, 4);

        protocol.setActionVotes(token, 2, senderId, 1, 101);
        protocol.setActionVotes(token, 2, otherGroupId, 1, 1);
        assertTrue(_canPostAllowed(managerGroupId, otherGroupId));
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));
        (bool allowed, IGroupChat.PostRejectionReason reason) = _canPost(managerGroupId, otherGroupId);
        assertTrue(!allowed);
        assertEq(reason, IGroupChat.PostRejectionReason.BanRejected);
    }

    function testT134B_thresholdRequiresMinimumSupport() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 1);
        protocol.setGovPower(token, voter2Id, 1000);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        (bool banned, uint256 supportWeight,) = banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(!banned);
        assertEq(supportWeight, 1);
    }

    function testT135_targetAndVoterPagination() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        protocol.setGovPower(token, voter2Id, 5);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, groupId, voter2Id, true);

        assertEq(votedSenderIdsTotal(banSource, managerGroupId), 2);
        (uint256[] memory targets,,, uint256[] memory voterCounts, uint256 targetTotal) =
            banSource.votedSenderIds(managerGroupId, 0, 10, false);
        assertEq(targetTotal, 2);
        assertEq(targets.length, 2);
        assertEq(voterCounts[0], 1);
        assertEq(voterCounts[1], 1);

        (uint256[] memory voters, uint256[] memory supportWeights,, uint256 voterTotal) =
            banSource.votersBySenderId(managerGroupId, otherGroupId, 0, 10, false);
        assertEq(voterTotal, 1);
        assertEq(voters.length, 1);
        assertEq(voters[0], senderId);
        assertEq(supportWeights[0], 7);
    }

    function testT135B_votedSenderIdsReverseWalksCurrentStorageOrder() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        protocol.setGovPower(token, voter2Id, 5);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, groupId, senderId, true);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, THIRD_TARGET_SENDER_ID, senderId, true);
        // The second voter only backs `groupId`, so `voterCounts` can tell the two orders apart.
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, groupId, voter2Id, true);
        assertEq(votedSenderIdsTotal(banSource, managerGroupId), 3);

        // Clearing the first target's only vote fills its slot with the last element, so storage
        // order becomes [THIRD_TARGET_SENDER_ID, groupId].
        vm.prank(senderOwner);
        banSource.clearVoteByTargetSenderId(managerGroupId, otherGroupId, senderId);

        (uint256[] memory forward,,, uint256[] memory forwardVoterCounts, uint256 forwardTotal) =
            banSource.votedSenderIds(managerGroupId, 0, 10, false);
        assertEq(forwardTotal, 2);
        assertEq(forward[0], THIRD_TARGET_SENDER_ID);
        assertEq(forward[1], groupId);
        assertEq(forwardVoterCounts[0], 1);
        assertEq(forwardVoterCounts[1], 2);

        (uint256[] memory reversed,,, uint256[] memory reversedVoterCounts, uint256 reversedTotal) =
            banSource.votedSenderIds(managerGroupId, 0, 10, true);
        assertEq(reversedTotal, 2);
        assertEq(reversed[0], groupId);
        assertEq(reversed[1], THIRD_TARGET_SENDER_ID);
        assertEq(reversedVoterCounts[0], 2);
        assertEq(reversedVoterCounts[1], 1);
    }

    function testT135C_votersBySenderIdReverseWalksCurrentStorageOrder() public {
        uint256 managerGroupId = _activateTokenGovManager();
        address voter3Owner = address(0xB0B3);
        uint256 voter3Id = groupNft.mint(voter3Owner);
        protocol.setGovPower(token, senderId, 7);
        protocol.setGovPower(token, voter2Id, 5);
        protocol.setGovPower(token, voter3Id, 3);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter2Id, true);
        vm.prank(voter3Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter3Id, true);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 3);

        // Clearing the first voter fills its slot with the last one, so storage order becomes
        // [voter3Id, voter2Id]; the weights pin the alignment of each page row.
        vm.prank(senderOwner);
        banSource.clearVoteByTargetSenderId(managerGroupId, otherGroupId, senderId);

        (uint256[] memory forward, uint256[] memory forwardWeights,, uint256 forwardTotal) =
            banSource.votersBySenderId(managerGroupId, otherGroupId, 0, 10, false);
        assertEq(forwardTotal, 2);
        assertEq(forward[0], voter3Id);
        assertEq(forward[1], voter2Id);
        assertEq(forwardWeights[0], 3);
        assertEq(forwardWeights[1], 5);

        (uint256[] memory reversed, uint256[] memory reversedWeights,, uint256 reversedTotal) =
            banSource.votersBySenderId(managerGroupId, otherGroupId, 0, 10, true);
        assertEq(reversedTotal, 2);
        assertEq(reversed[0], voter2Id);
        assertEq(reversed[1], voter3Id);
        assertEq(reversedWeights[0], 5);
        assertEq(reversedWeights[1], 3);
    }

    function testT136_voterSnapshotSurvivesNftTransfer() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        groupNft.transferFrom(senderOwner, other, senderId);

        (bool banned, uint256 supportWeight,) = banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, 7);

        vm.prank(senderOwner);
        vm.expectRevert(abi.encodeWithSelector(IGovVotedBanSourceErrors.NotMemberOwner.selector, senderId));
        banSource.clearVoteByTargetSenderId(managerGroupId, otherGroupId, senderId);

        vm.prank(other);
        banSource.clearVoteByTargetSenderId(managerGroupId, otherGroupId, senderId);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));
    }

    function testT138_batchListChecksReturnIndependentCacheSlices() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        (bool[] memory banned, uint256[] memory supportWeights, uint256[] memory opposeWeights) =
            banSource.voteStatusBySenderIds(managerGroupId, _uints(otherGroupId, groupId));
        assertTrue(banned[0]);
        assertTrue(!banned[1]);
        assertEq(supportWeights[0], 7);
        assertEq(supportWeights[1], 0);
        assertEq(opposeWeights[0], 0);
        assertEq(opposeWeights[1], 0);
    }

    function testT139_govVoteStatusReturnsSettledBannedAndTallies() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, 7);
        assertEq(opposeWeight, 0);

        (uint256[] memory supportWeights, uint256[] memory opposeWeights) =
            banSource.voteWeightsBySenderIdsByVoterId(managerGroupId, _uints(otherGroupId), senderId);
        assertEq(supportWeights[0], 7);
        assertEq(opposeWeights[0], 0);
    }

    function testT140_batchBannedMatchesSingleTargetReads() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);

        uint256[] memory targets = new uint256[](3);
        targets[0] = otherGroupId;
        targets[1] = groupId;
        targets[2] = THIRD_TARGET_SENDER_ID;

        bool[] memory banned = banSource.isSenderIdBannedBatch(managerGroupId, targets);
        assertEq(banned.length, targets.length);
        assertTrue(banned[0]);
        assertTrue(!banned[1]);
        assertTrue(!banned[2]);
        for (uint256 i = 0; i < targets.length; i++) {
            assertEq(banned[i], banSource.isBanned(managerGroupId, targets[i]));
        }
    }

    function testT142_refreshSettlesEveryVoteBeforeEvaluatingTheBanOnce() public {
        uint256 managerGroupId = _activateTokenGovManager();
        address voter3Owner = address(0xB0B3);
        uint256 voter3Id = groupNft.mint(voter3Owner);
        protocol.setGovPower(token, senderId, 100);
        protocol.setGovPower(token, voter2Id, 5);
        protocol.setGovPower(token, thirdMemberId, 4);
        protocol.setGovPower(token, voter3Id, 10);

        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter2Id, true);
        vm.prank(voter3Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter3Id, true);
        vm.prank(thirdMemberOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, thirdMemberId, false);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        protocol.setGovPower(token, senderId, 1);
        protocol.setGovPower(token, voter2Id, 50);
        protocol.setGovPower(token, voter3Id, 0);
        protocol.setGovPower(token, thirdMemberId, 30);
        uint256[] memory voterIds = _uints(senderId, voter2Id, voter3Id, thirdMemberId);

        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, voterIds);
        Vm.Log[] memory refreshLogs = vm.getRecordedLogs();
        (bool bannedAfterRefresh, uint256 supportAfterRefresh, uint256 opposeAfterRefresh) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);

        assertTrue(!bannedAfterRefresh);
        assertEq(supportAfterRefresh, 51);
        assertEq(opposeAfterRefresh, 30);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 3);

        assertEq(refreshLogs.length, 5);
        _assertSenderBanVoteCast(refreshLogs[0], managerGroupId, otherGroupId, senderId, true, 1, 16, 4);
        _assertSenderBanVoteCast(refreshLogs[1], managerGroupId, otherGroupId, voter2Id, true, 50, 61, 4);
        _assertSenderBanVoteCleared(refreshLogs[2], managerGroupId, otherGroupId, voter3Id, true, 10, 51, 4);
        _assertSenderBanVoteCast(refreshLogs[3], managerGroupId, otherGroupId, thirdMemberId, false, 30, 51, 30);
        _assertGovSenderBanChanged(refreshLogs[4], managerGroupId, otherGroupId, false, 81, 51, 30);
    }

    function testT143_refreshIsAtomicAndReportsMissingVoter() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        protocol.setGovPower(token, voter2Id, 5);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter2Id, true);

        protocol.setGovPower(token, senderId, 9);
        protocol.setGovPower(token, voter2Id, 0);
        vm.expectRevert(
            abi.encodeWithSelector(
                IGovVotedBanSourceErrors.VoteNotFound.selector, managerGroupId, otherGroupId, thirdMemberId
            )
        );
        banSource.refreshVotesByTargetSenderId(
            managerGroupId, otherGroupId, _uints(senderId, voter2Id, thirdMemberId)
        );

        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, 12);
        assertEq(opposeWeight, 0);
        assertEq(votersBySenderIdTotal(banSource, managerGroupId, otherGroupId), 2);
        (uint256[] memory senderVoteWeights,) =
            banSource.voteWeightsBySenderIdsByVoterId(managerGroupId, _uints(otherGroupId), senderId);
        assertEq(senderVoteWeights[0], 7);
        (uint256[] memory voter2VoteWeights,) =
            banSource.voteWeightsBySenderIdsByVoterId(managerGroupId, _uints(otherGroupId), voter2Id);
        assertEq(voter2VoteWeights[0], 5);

        vm.expectRevert(
            abi.encodeWithSelector(
                IGovVotedBanSourceErrors.VoteNotFound.selector, managerGroupId, otherGroupId, thirdMemberId
            )
        );
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(thirdMemberId, senderId));
    }

    function testT144_refreshValidatesParamsAndAcceptsEmptyList() public {
        uint256 managerGroupId = _activateTokenGovManager();

        vm.expectRevert(abi.encodeWithSelector(IGovVotedBanSourceErrors.ZeroTargetSenderId.selector));
        banSource.refreshVotesByTargetSenderId(managerGroupId, 0, _uints(senderId));

        vm.expectRevert(
            abi.encodeWithSelector(IGovVotedBanSourceErrors.DuplicateMemberId.selector, senderId)
        );
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId, senderId));

        vm.expectRevert(abi.encodeWithSelector(IGovVotedBanSourceErrors.GroupNotExist.selector, uint256(999_999)));
        banSource.refreshVotesByTargetSenderId(999_999, otherGroupId, _uints(senderId));

        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, new uint256[](0));
        assertEq(vm.getRecordedLogs().length, 0);
    }

    function testT145_refreshWithUnavailableSourceReverts() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        groupNft.transferFrom(address(tokenGovManager), other, managerGroupId);

        vm.expectRevert(
            abi.encodeWithSelector(
                IGovVotedBanSourceErrors.BanVoteWeightSourceUnavailable.selector, managerGroupId, other
            )
        );
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
    }

    function testT146_refreshHandlesLargeVoterList() public {
        uint256 managerGroupId = _activateTokenGovManager();
        uint256 voterCount = 101;
        uint256[] memory voterIds = new uint256[](voterCount);

        for (uint256 i = 0; i < voterCount; i++) {
            address owner = address(uint160(0xE000 + i));
            uint256 voterId = groupNft.mint(owner);
            voterIds[i] = voterId;
            protocol.setGovPower(token, voterId, 1);
            vm.prank(owner);
            banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voterId, true);
        }
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        for (uint256 i = 0; i < voterCount; i++) {
            protocol.setGovPower(token, voterIds[i], 2);
        }
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, voterIds);

        (bool banned, uint256 supportWeight, uint256 opposeWeight) =
            banSource.voteStatusBySenderId(managerGroupId, otherGroupId);
        assertTrue(banned);
        assertEq(supportWeight, voterCount * 2);
        assertEq(opposeWeight, 0);
    }

    function testT147_refreshUsesLessGasThanPerVoterRefreshes() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        protocol.setGovPower(token, voter2Id, 5);
        protocol.setGovPower(token, thirdMemberId, 4);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        vm.prank(voter2Owner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, voter2Id, true);
        vm.prank(thirdMemberOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, thirdMemberId, false);

        protocol.setGovPower(token, senderId, 11);
        protocol.setGovPower(token, voter2Id, 9);
        protocol.setGovPower(token, thirdMemberId, 13);
        uint256[] memory voterIds = _uints(senderId, voter2Id, thirdMemberId);

        uint256 snapshot = vm.snapshotState();
        uint256 oneByOneGasBefore = gasleft();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(voter2Id));
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(thirdMemberId));
        uint256 oneByOneGas = oneByOneGasBefore - gasleft();

        vm.revertToState(snapshot);
        uint256 refreshGasBefore = gasleft();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, voterIds);
        uint256 refreshGas = refreshGasBefore - gasleft();

        // 3 张票实测：逐票合计 210,721 gas，一次刷新 107,966 gas；还少两笔交易。
        assertTrue(refreshGas < oneByOneGas);
    }

    function testT148_emptyRefreshSkipsBanEvaluationAndNonEmptySyncs() public {
        uint256 managerGroupId = _activateTokenGovManager();
        protocol.setGovPower(token, senderId, 7);
        vm.prank(senderOwner);
        banSource.voteByTargetSenderId(managerGroupId, otherGroupId, senderId, true);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        protocol.setGovPower(token, voter2Id, 100_000);
        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, new uint256[](0));
        assertEq(vm.getRecordedLogs().length, 0);
        assertTrue(banSource.isBanned(managerGroupId, otherGroupId));

        vm.recordLogs();
        banSource.refreshVotesByTargetSenderId(managerGroupId, otherGroupId, _uints(senderId));
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        _assertGovSenderBanChanged(logs[0], managerGroupId, otherGroupId, false, 100_007, 7, 0);
        assertTrue(!banSource.isBanned(managerGroupId, otherGroupId));
    }

    function _assertGovSenderBanChanged(
        Vm.Log memory log,
        uint256 groupId_,
        uint256 targetSenderId,
        bool listed,
        uint256 totalVoteWeight,
        uint256 supportWeight,
        uint256 opposeWeight
    ) internal view {
        assertEq(log.emitter, address(banSource));
        assertEq(log.topics[0], GOV_SENDER_BAN_CHANGED_SIG);
        assertEq(log.topics[1], bytes32(groupId_));
        assertEq(log.topics[2], bytes32(targetSenderId));
        (bool actualListed, uint256 actualTotalVoteWeight, uint256 actualSupportWeight, uint256 actualOpposeWeight) =
            abi.decode(log.data, (bool, uint256, uint256, uint256));
        assertEq(actualListed, listed);
        assertEq(actualTotalVoteWeight, totalVoteWeight);
        assertEq(actualSupportWeight, supportWeight);
        assertEq(actualOpposeWeight, opposeWeight);
        assertEq(
            listed,
            totalVoteWeight != 0 && _ratioSatisfied(supportWeight, opposeWeight)
                && supportWeight * 1e18 >= totalVoteWeight * BAN_THRESHOLD_RATIO
        );
    }

    function _assertSenderBanVoteCast(
        Vm.Log memory log,
        uint256 groupId_,
        uint256 targetSenderId,
        uint256 voterId,
        bool supportBan,
        uint256 settledWeight,
        uint256 supportWeight,
        uint256 opposeWeight
    ) internal view {
        assertEq(log.emitter, address(banSource));
        assertEq(log.topics[0], SENDER_BAN_VOTE_CAST_SIG);
        assertEq(log.topics[1], bytes32(groupId_));
        assertEq(log.topics[2], bytes32(targetSenderId));
        assertEq(log.topics[3], bytes32(voterId));
        (bool actualSupportBan, uint256 actualSettledWeight, uint256 actualSupportWeight, uint256 actualOpposeWeight) =
            abi.decode(log.data, (bool, uint256, uint256, uint256));
        assertEq(actualSupportBan, supportBan);
        assertEq(actualSettledWeight, settledWeight);
        assertEq(actualSupportWeight, supportWeight);
        assertEq(actualOpposeWeight, opposeWeight);
    }

    function _assertSenderBanVoteCleared(
        Vm.Log memory log,
        uint256 groupId_,
        uint256 targetSenderId,
        uint256 voterId,
        bool prevSupportBan,
        uint256 prevSettledWeight,
        uint256 supportWeight,
        uint256 opposeWeight
    ) internal view {
        assertEq(log.emitter, address(banSource));
        assertEq(log.topics[0], SENDER_BAN_VOTE_CLEARED_SIG);
        assertEq(log.topics[1], bytes32(groupId_));
        assertEq(log.topics[2], bytes32(targetSenderId));
        assertEq(log.topics[3], bytes32(voterId));
        (
            bool actualPrevSupportBan,
            uint256 actualPrevSettledWeight,
            uint256 actualSupportWeight,
            uint256 actualOpposeWeight
        ) = abi.decode(log.data, (bool, uint256, uint256, uint256));
        assertEq(actualPrevSupportBan, prevSupportBan);
        assertEq(actualPrevSettledWeight, prevSettledWeight);
        assertEq(actualSupportWeight, supportWeight);
        assertEq(actualOpposeWeight, opposeWeight);
    }

    function _ratioSatisfied(uint256 supportWeight, uint256 opposeWeight) internal pure returns (bool) {
        if (opposeWeight == 0) {
            return supportWeight > 0;
        }
        uint256 quotient = supportWeight / opposeWeight;
        return quotient > MIN_SUPPORT_TO_OPPOSE_MULTIPLIER
            || (quotient == MIN_SUPPORT_TO_OPPOSE_MULTIPLIER && supportWeight % opposeWeight != 0);
    }

    function _activateTokenGovManager() internal returns (uint256 managerGroupId) {
        managerGroupId = tokenGovManager.activate(token);
    }

    function _uints(uint256 value) internal pure returns (uint256[] memory values) {
        values = new uint256[](1);
        values[0] = value;
    }

    function _uints(uint256 a, uint256 b) internal pure returns (uint256[] memory values) {
        values = new uint256[](2);
        values[0] = a;
        values[1] = b;
    }

    function _uints(uint256 a, uint256 b, uint256 c) internal pure returns (uint256[] memory values) {
        values = new uint256[](3);
        values[0] = a;
        values[1] = b;
        values[2] = c;
    }

    function _uints(uint256 a, uint256 b, uint256 c, uint256 d) internal pure returns (uint256[] memory values) {
        values = new uint256[](4);
        values[0] = a;
        values[1] = b;
        values[2] = c;
        values[3] = d;
    }
}
